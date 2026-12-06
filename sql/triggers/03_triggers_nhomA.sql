-- ==========================================================
-- GROUP A (Khang): TRIGGERS
--   Part 1: Constraint 8 (Membership_tier Upgrade Logic)                     [unchanged]
--   Part 2: Section 2.2.2 - derived attribute Customer.current_year_spending
--           (+ immediate tier promotion; demotion is done by sp_annual_membership_review)
--   Part 3: Promotion to U22 when the date of birth of a customer is updated
-- This file must run AFTER the Group C triggers (Constraint 5 (Booking total) computes Booking.total_amount first).
-- ==========================================================

DELIMITER $$

-- ==========================================================
-- PART 1: Constraint 8 (Membership upgrade logic)
-- ==========================================================
DROP TRIGGER IF EXISTS trg_membership_tier_bi_rates$$
CREATE TRIGGER trg_membership_tier_bi_rates
BEFORE INSERT ON Membership_tier
FOR EACH ROW
BEGIN
    DECLARE v_next_box_office_rate  DECIMAL(5,2);
    DECLARE v_next_concession_rate DECIMAL(5,2);

    IF NEW.next_tier_name IS NOT NULL THEN
        IF NEW.next_tier_name = NEW.tier_name THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Tier upgrade violation: A membership tier cannot promote to itself.';
        END IF;
        SELECT box_office_rate, concession_rate
        INTO v_next_box_office_rate, v_next_concession_rate
        FROM Membership_tier
        WHERE tier_name = NEW.next_tier_name;

        IF v_next_box_office_rate < NEW.box_office_rate OR v_next_concession_rate < NEW.concession_rate THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Tier upgrade violation: The next membership tier must have reward rates greater than or equal to the current tier.';        END IF;
    END IF;
END$$

DROP TRIGGER IF EXISTS trg_membership_tier_bu_rates$$
CREATE TRIGGER trg_membership_tier_bu_rates
BEFORE UPDATE ON Membership_tier
FOR EACH ROW
BEGIN
    DECLARE v_next_box_office_rate  DECIMAL(5,2);
    DECLARE v_next_concession_rate DECIMAL(5,2);
    DECLARE v_prev_box_office_rate  DECIMAL(5,2);
    DECLARE v_prev_concession_rate DECIMAL(5,2);

    -- 1. Validate against the next tier (if any)
    IF NEW.next_tier_name IS NOT NULL THEN
        SELECT box_office_rate, concession_rate
        INTO v_next_box_office_rate, v_next_concession_rate
        FROM Membership_tier
        WHERE tier_name = NEW.next_tier_name;

        IF v_next_box_office_rate < NEW.box_office_rate OR v_next_concession_rate < NEW.concession_rate THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Tier upgrade violation: The next membership tier must have reward rates greater than or equal to the current tier.';        END IF;
    END IF;

    -- 2. Validate against the preceding tier pointing to this tier (if any)
    SELECT box_office_rate, concession_rate
    INTO v_prev_box_office_rate, v_prev_concession_rate
    FROM Membership_tier
    WHERE next_tier_name = NEW.tier_name
    LIMIT 1;

    IF v_prev_box_office_rate IS NOT NULL THEN
        IF NEW.box_office_rate < v_prev_box_office_rate OR NEW.concession_rate < v_prev_concession_rate THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Tier upgrade violation: Reward rates of this tier cannot be lower than those of the preceding tier.';
        END IF;
    END IF;
END$$

-- ==========================================================
-- PART 2: Section 2.2.2 - derived attributes of Customer
--
-- Dependency chain (the lower one must be computed first):
--   Ticket / Combo_item_line --(Constraint 5 (Booking total), Group C)--> Booking.total_amount
--   Booking.total_amount     --(this part)-----> Customer.current_year_spending
--   current_year_spending + date_of_birth ------> Customer.tier_name (promotion only)
--
-- Because it is an AFTER trigger on Booking and is created after the Group C triggers,
-- it always sees the total_amount that Constraint 5 (Booking total) has already stored.
-- Spending is recalculated from scratch (SUM) instead of added up, so INSERT, UPDATE
-- and DELETE on Booking can never leave it out of sync.
-- Tiers are promoted immediately here; they are only lowered by the year-end review.
-- ==========================================================
DROP PROCEDURE IF EXISTS sp_recalc_customer_spending$$
CREATE PROCEDURE sp_recalc_customer_spending(IN p_account_id VARCHAR(20))
BEGIN
    DECLARE v_spending DECIMAL(12,2);
    DECLARE v_date_of_birth      DATE;
    DECLARE v_old_tier VARCHAR(20);
    DECLARE v_new_tier VARCHAR(20);

    -- Step 1: spending of the current year (all bookings are paid bookings)
    SELECT COALESCE(SUM(total_amount), 0)
    INTO v_spending
    FROM Booking
    WHERE account_id = p_account_id
      AND YEAR(booking_datetime) = YEAR(CURDATE());

    -- Step 2: tier the customer deserves now
    SELECT date_of_birth, tier_name
    INTO v_date_of_birth, v_old_tier
    FROM Customer
    WHERE account_id = p_account_id;

    SET v_new_tier = fn_calc_member_tier(v_spending, v_date_of_birth);

    -- Step 3: store spending; promote only when the new tier is higher in the chain
    UPDATE Customer
    SET current_year_spending = v_spending,
        tier_name = IF(FIELD(v_new_tier, 'General', 'U22', 'Elite', 'CGV VIP', 'CGV VVIP')
                       > FIELD(v_old_tier, 'General', 'U22', 'Elite', 'CGV VIP', 'CGV VVIP'),
                       v_new_tier, tier_name)
    WHERE account_id = p_account_id;
END$$

DROP TRIGGER IF EXISTS trg_booking_ai_spending$$
CREATE TRIGGER trg_booking_ai_spending
AFTER INSERT ON Booking
FOR EACH ROW
BEGIN
    CALL sp_recalc_customer_spending(NEW.account_id);
END$$

DROP TRIGGER IF EXISTS trg_booking_au_spending$$
CREATE TRIGGER trg_booking_au_spending
AFTER UPDATE ON Booking
FOR EACH ROW
BEGIN
    CALL sp_recalc_customer_spending(NEW.account_id);
    -- A booking moved to another customer also changes the old owner's spending
    IF OLD.account_id <> NEW.account_id THEN
        CALL sp_recalc_customer_spending(OLD.account_id);
    END IF;
END$$

DROP TRIGGER IF EXISTS trg_booking_ad_spending$$
CREATE TRIGGER trg_booking_ad_spending
AFTER DELETE ON Booking
FOR EACH ROW
BEGIN
    CALL sp_recalc_customer_spending(OLD.account_id);
END$$

-- ==========================================================
-- PART 3: profile update -> U22
-- A new customer starts in General (Assignment 1). When the date of birth is updated and the
-- customer is under 22, the customer is promoted (General -> U22). Promotion only:
-- a higher tier is never lowered here; the year-end review handles demotion.
-- ==========================================================
DROP TRIGGER IF EXISTS trg_customer_bu_age_tier$$
CREATE TRIGGER trg_customer_bu_age_tier
BEFORE UPDATE ON Customer
FOR EACH ROW
BEGIN
    DECLARE v_new_tier VARCHAR(20);

    IF NOT (OLD.date_of_birth <=> NEW.date_of_birth) THEN
        SET v_new_tier = fn_calc_member_tier(NEW.current_year_spending, NEW.date_of_birth);
        IF FIELD(v_new_tier, 'General', 'U22', 'Elite', 'CGV VIP', 'CGV VVIP')
           > FIELD(NEW.tier_name, 'General', 'U22', 'Elite', 'CGV VIP', 'CGV VVIP') THEN
            SET NEW.tier_name = v_new_tier;
        END IF;
    END IF;
END$$

DELIMITER ;