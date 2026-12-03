-- ==========================================================
-- GROUP A (Khang): ROUTINES
--   1) fn_calc_member_tier          helper used by trigger 2.2.2 (tier assignment rule)
--   2) sp_customer_spending_report  section 2.3, procedure 2 (SELECT only)
--   3) fn_calc_booking_points       section 2.4, function 1 (cursor + loop + validation)
--   4) sp_annual_membership_review  year-end review: the ONLY place where a tier is lowered
--
-- Tables used from other groups (names must match their DDL):
--   Booking(booking_id, booking_datetime, total_amount, account_id)
--   Ticket(price, status, booking_id)            -- status 'Cancelled' means not sold
--   Combo_item_line(booking_id, subtotal)
-- Run after the DDL of groups A, B and C.
-- ==========================================================

DELIMITER $$

-- ----------------------------------------------------------
-- 1) Helper: which tier does a customer deserve?
--    Business rule (the spending thresholds are project assumptions, change them here only):
--      CGV VVIP : spending >= 8,000,000
--      CGV VIP  : spending >= 4,000,000
--      Elite    : spending >= 2,000,000
--      U22      : age < 22 (no spending needed, same as General)
--      General  : otherwise
--    The upgrade path stays General -> U22 -> Elite -> CGV VIP -> CGV VVIP.
--    A customer who is not eligible for U22 simply jumps over it (General -> Elite).
-- ----------------------------------------------------------
DROP FUNCTION IF EXISTS fn_calc_member_tier$$
CREATE FUNCTION fn_calc_member_tier(p_spending DECIMAL(12,2), p_date_of_birth DATE)
RETURNS VARCHAR(20)
NOT DETERMINISTIC
NO SQL
BEGIN
    DECLARE v_age INT;
    SET v_age = TIMESTAMPDIFF(YEAR, p_date_of_birth, CURDATE());

    IF p_spending >= 8000000 THEN
        RETURN 'CGV VVIP';
    ELSEIF p_spending >= 4000000 THEN
        RETURN 'CGV VIP';
    ELSEIF p_spending >= 2000000 THEN
        RETURN 'Elite';
    ELSEIF v_age < 22 THEN
        RETURN 'U22';
    END IF;

    RETURN 'General';
END$$

-- ----------------------------------------------------------
-- 2) Section 2.3 - Procedure 2: customer spending report
--    Parameters (pass NULL to ignore a filter):
--      p_year          year of the bookings, NULL = current year
--      p_tier_name     only customers of this tier
--      p_region        only customers of this region
--      p_min_spending  HAVING threshold on the total spent
--      p_sort_order    'ASC' or anything else (= DESC) on total spent
--    Contains a single SELECT: 3 tables joined, COUNT/SUM/AVG/MAX, WHERE, GROUP BY, HAVING, ORDER BY.
-- ----------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_customer_spending_report$$
CREATE PROCEDURE sp_customer_spending_report(
    IN p_year          INT,
    IN p_tier_name     VARCHAR(20),
    IN p_region        VARCHAR(50),
    IN p_min_spending  DECIMAL(15,2),
    IN p_sort_order    VARCHAR(4)
)
READS SQL DATA
BEGIN
    SELECT  c.account_id,
            u.full_name,
            u.email,
            c.region,
            c.tier_name,
            COUNT(b.booking_id)                AS booking_count,
            COALESCE(SUM(b.total_amount), 0)   AS total_spent,
            COALESCE(AVG(b.total_amount), 0)   AS avg_booking_value,
            MAX(b.booking_datetime)            AS last_booking
    FROM Customer c
    JOIN User_account u ON u.account_id = c.account_id
    LEFT JOIN Booking b ON b.account_id = c.account_id
                       AND YEAR(b.booking_datetime) = COALESCE(p_year, YEAR(CURDATE()))
    WHERE (p_tier_name IS NULL OR c.tier_name = p_tier_name)
      AND (p_region    IS NULL OR c.region    = p_region)
    GROUP BY c.account_id, u.full_name, u.email, c.region, c.tier_name
    HAVING COALESCE(SUM(b.total_amount), 0) >= COALESCE(p_min_spending, 0)
    ORDER BY (CASE WHEN p_sort_order = 'ASC' THEN 1 ELSE -1 END) * COALESCE(SUM(b.total_amount), 0),
             u.full_name;
END$$

-- ----------------------------------------------------------
-- 3) Section 2.4 - Function 1: loyalty points earned by one booking
--    Rule (CGV loyalty table): 1 point = 1,000 VND of the amount PAID.
--      points = FLOOR( (paid_tickets * box_office_rate + paid_combos * concession_rate) / 100 / 1000 )
--    The rates come from the customer's CURRENT tier. If a voucher lowered the total,
--    the discount is shared between tickets and combos in proportion to their value.
--    Cancelled tickets earn nothing.
--    Example: Elite (5% / 3%), 2 valid tickets of 100,000 + one combo of 150,000, no voucher
--             -> 200,000 * 5% + 150,000 * 3% = 14,500 VND -> 14 points.
-- ----------------------------------------------------------
DROP FUNCTION IF EXISTS fn_calc_booking_points$$
CREATE FUNCTION fn_calc_booking_points(p_booking_id INT)
RETURNS INT
NOT DETERMINISTIC
READS SQL DATA
BEGIN
    DECLARE v_done         BOOLEAN        DEFAULT FALSE;
    DECLARE v_booking_count        INT            DEFAULT 0;
    DECLARE v_category     VARCHAR(12);
    DECLARE v_amount       DECIMAL(15,2);
    DECLARE v_ticket_total DECIMAL(15,2)  DEFAULT 0;
    DECLARE v_combo_total  DECIMAL(15,2)  DEFAULT 0;
    DECLARE v_base         DECIMAL(15,2)  DEFAULT 0;
    DECLARE v_total_amount DECIMAL(15,2);
    DECLARE v_box_office_rate      DECIMAL(5,2);
    DECLARE v_concession_rate     DECIMAL(5,2);
    DECLARE v_ticket_paid  DECIMAL(15,2);
    DECLARE v_combo_paid   DECIMAL(15,2);

    DECLARE cur_booking_lines CURSOR FOR
        SELECT 'BOX_OFFICE', t.price
        FROM Ticket t
        WHERE t.booking_id = p_booking_id AND t.status <> 'Cancelled'
        UNION ALL
        SELECT 'CONCESSION', cl.subtotal
        FROM Combo_item_line cl
        WHERE cl.booking_id = p_booking_id;

    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = TRUE;

    -- Validate input
    IF p_booking_id IS NULL OR p_booking_id <= 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Invalid input: booking ID must be a positive integer.';
    END IF;

    SELECT COUNT(*) INTO v_booking_count FROM Booking WHERE booking_id = p_booking_id;
    IF v_booking_count = 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Booking not found: no booking has the given ID.';
    END IF;

    -- Amount paid and reward rates of the booking owner's current tier
    SELECT b.total_amount, mt.box_office_rate, mt.concession_rate
    INTO v_total_amount, v_box_office_rate, v_concession_rate
    FROM Booking b
    JOIN Customer c         ON c.account_id = b.account_id
    JOIN Membership_tier mt ON mt.tier_name = c.tier_name
    WHERE b.booking_id = p_booking_id;

    -- Walk through every ticket line and combo line of the booking
    OPEN cur_booking_lines;
    read_loop: LOOP
        FETCH cur_booking_lines INTO v_category, v_amount;
        IF v_done THEN
            LEAVE read_loop;
        END IF;

        IF v_category = 'BOX_OFFICE' THEN
            SET v_ticket_total = v_ticket_total + v_amount;
        ELSE
            SET v_combo_total = v_combo_total + v_amount;
        END IF;
    END LOOP;
    CLOSE cur_booking_lines;

    -- Nothing to reward: no valid line, or nothing was paid (also avoids division by zero)
    SET v_base = v_ticket_total + v_combo_total;
    IF v_base <= 0 OR v_total_amount <= 0 THEN
        RETURN 0;
    END IF;

    -- Share of the amount actually paid (voucher discount spread proportionally)
    SET v_ticket_paid = v_total_amount * v_ticket_total / v_base;
    SET v_combo_paid  = v_total_amount * v_combo_total  / v_base;

    RETURN FLOOR((v_ticket_paid * v_box_office_rate + v_combo_paid * v_concession_rate) / 100000);
END$$

-- ----------------------------------------------------------
-- 4) Year-end membership review (the only place where a tier can go DOWN)
--    Promotions happen immediately (trigger 2.2.2 and the date_of_birth trigger).
--    At the end of the year this procedure re-evaluates every customer from the spending of
--    the year that just finished, so a customer who spent less (or became too old for U22)
--    is moved down. It then starts the new year: current_year_spending = spending of year + 1.
--    Run it on 1 January with p_year = the year that has just ended, e.g.
--      CALL sp_annual_membership_review(2026);
-- ----------------------------------------------------------
DROP PROCEDURE IF EXISTS sp_annual_membership_review$$
CREATE PROCEDURE sp_annual_membership_review(IN p_year INT)
BEGIN
    IF p_year IS NULL OR p_year < 2000 OR p_year > YEAR(CURDATE()) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Invalid input: year must be between 2000 and the current year.';
    END IF;

    UPDATE Customer c
    SET c.tier_name = fn_calc_member_tier(
            COALESCE((SELECT SUM(b.total_amount) FROM Booking b
                      WHERE b.account_id = c.account_id
                        AND YEAR(b.booking_datetime) = p_year), 0),
            c.date_of_birth),
        c.current_year_spending =
            COALESCE((SELECT SUM(b.total_amount) FROM Booking b
                      WHERE b.account_id = c.account_id
                        AND YEAR(b.booking_datetime) = p_year + 1), 0)
    WHERE c.account_id IS NOT NULL;
END$$

-- Optional: run it automatically every 1 January (needs event_scheduler = ON)
-- CREATE EVENT IF NOT EXISTS ev_annual_membership_review
--     ON SCHEDULE EVERY 1 YEAR STARTS '2027-01-01 00:00:05'
--     DO CALL sp_annual_membership_review(YEAR(CURDATE()) - 1);

DELIMITER ;
