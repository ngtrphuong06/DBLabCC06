-- ==========================================================
-- GROUP A (Khang): TEST SCRIPT
-- Covers: seed counts, Constraint 9 (Point expiration timeline), Reward rate range (0-100), Constraint 8 (Membership upgrade logic), UNIQUE next tier, default tier + U22 by age,
--         fn_calc_member_tier, trigger 2.2.2 (spending + promotion),
--         fn_calc_booking_points (2.4), sp_customer_spending_report (2.3),
--         sp_annual_membership_review (year-end demotion).
--
-- HOW TO RUN (from the repo root, stand-alone mode):
--   mysql -u root -p < test/stub_nhomA.sql
--   mysql -u root -p cgv_test_nhomA < sql/02_ddl_nhomA.sql
--   mysql -u root -p cgv_test_nhomA < sql/triggers/03_triggers_nhomA.sql
--   mysql -u root -p cgv_test_nhomA < sql/routines/02_sp_fn_nhomA.sql
--   mysql -u root -p cgv_test_nhomA < sql/seed/02_sample_nhomA.sql
--   mysql -u root -p --force cgv_test_nhomA < test/test_nhomA.sql
-- (--force keeps going after the errors that are EXPECTED below. In MySQL Workbench,
--  select and run one block at a time instead.)
-- If you get error 1418/1419 when creating routines/triggers:
--   SET GLOBAL log_bin_trust_function_creators = 1;   (or run as root)
--
-- Legend: "EXPECT ERROR ..." = the statement MUST fail with that error.
--         "EXPECT ..."       = compare the SELECT output with the comment.
-- The script is NOT re-runnable on the same database: re-run stub_nhomA.sql first.
-- ==========================================================

-- ----------------------------------------------------------
-- 0. Seed row counts (EXPECT every table >= 5 rows)
-- ----------------------------------------------------------
SELECT 'User_account' AS tbl, COUNT(*) AS n FROM User_account
UNION ALL SELECT 'Admin',           COUNT(*) FROM Admin
UNION ALL SELECT 'Membership_tier', COUNT(*) FROM Membership_tier
UNION ALL SELECT 'Customer',        COUNT(*) FROM Customer
UNION ALL SELECT 'Point_history',   COUNT(*) FROM Point_history
UNION ALL SELECT 'Wishlist',        COUNT(*) FROM Wishlist;
-- EXPECT: 13, 5, 5, 8, 10, 10

-- ----------------------------------------------------------
-- 1. Constraint 9 (Point expiration timeline): expire_date must be strictly after transaction_date
-- ----------------------------------------------------------
-- 1a. EXPECT ERROR 3819 (chk_point_expire): expire_date = transaction_date
INSERT INTO Point_history (account_id, transaction_number, transaction_date, points_earned, expire_date)
VALUES ('AC0006', 'PT9001', '2026-10-01 10:00:00', 10, '2026-10-01 10:00:00');

-- 1b. EXPECT ERROR 3819 (chk_point_expire): expire_date before transaction_date
INSERT INTO Point_history (account_id, transaction_number, transaction_date, points_earned, expire_date)
VALUES ('AC0006', 'PT9001', '2026-10-01 10:00:00', 10, '2026-09-01 10:00:00');

-- 1c. EXPECT ERROR 3819 (chk_points_positive): points_earned = 0
INSERT INTO Point_history (account_id, transaction_number, transaction_date, points_earned, expire_date)
VALUES ('AC0006', 'PT9001', '2026-10-01 10:00:00', 0, '2027-10-01 10:00:00');

-- 1d. EXPECT: success (valid row), then remove it
INSERT INTO Point_history (account_id, transaction_number, transaction_date, points_earned, expire_date)
VALUES ('AC0006', 'PT9001', '2026-10-01 10:00:00', 10, '2027-10-01 10:00:00');
DELETE FROM Point_history WHERE account_id = 'AC0006' AND transaction_number = 'PT9001';

-- ----------------------------------------------------------
-- 2. Reward rate range (0-100): reward rates must be within [0, 100]
-- ----------------------------------------------------------
-- (The tiers below are chosen so that the Constraint 8 (Membership upgrade logic) trigger passes and the CHECK is what fails.)
-- 2a. EXPECT ERROR 3819 (chk_tier_rates): box office rate above 100
UPDATE Membership_tier SET box_office_rate = 101 WHERE tier_name = 'CGV VVIP';
-- 2b. EXPECT ERROR 3819 (chk_tier_rates): negative concession rate
UPDATE Membership_tier SET concession_rate = -1 WHERE tier_name = 'General';

-- ----------------------------------------------------------
-- 3. Constraint 8 (Membership upgrade logic): next tier must have rates >= current tier (checked in both directions)
--    Seed rates: VVIP 10/5, VIP 7/4, Elite 5/3, U22 5/3, General 5/3
-- ----------------------------------------------------------
-- 3a. EXPECT ERROR 1644 (Constraint 8 (Membership upgrade logic)): lowering VVIP below its preceding tier VIP (7)
UPDATE Membership_tier SET box_office_rate = 6 WHERE tier_name = 'CGV VVIP';

-- 3b. EXPECT ERROR 1644 (Constraint 8 (Membership upgrade logic)): raising VIP above its next tier VVIP (10)
UPDATE Membership_tier SET box_office_rate = 11 WHERE tier_name = 'CGV VIP';

-- 3c. EXPECT: success (Elite 6 is between U22 5 and VIP 7), then restore
UPDATE Membership_tier SET box_office_rate = 6 WHERE tier_name = 'Elite';
UPDATE Membership_tier SET box_office_rate = 5 WHERE tier_name = 'Elite';

-- 3d. INSERT trigger: temporarily remove U22 (inside a transaction) and try to re-insert it
START TRANSACTION;
SET FOREIGN_KEY_CHECKS = 0;
DELETE FROM Membership_tier WHERE tier_name = 'U22';
SET FOREIGN_KEY_CHECKS = 1;
-- EXPECT ERROR 1644 (Constraint 8 (Membership upgrade logic)): U22 rates 9/9 are higher than its next tier Elite (5/3)
INSERT INTO Membership_tier (tier_name, box_office_rate, concession_rate, account_id, next_tier_name)
VALUES ('U22', 9.00, 9.00, 'AC0003', 'Elite');
-- EXPECT: success (rates 5/3 <= Elite 5/3)
INSERT INTO Membership_tier (tier_name, box_office_rate, concession_rate, account_id, next_tier_name)
VALUES ('U22', 5.00, 3.00, 'AC0003', 'Elite');
ROLLBACK;
SELECT tier_name, box_office_rate, concession_rate, next_tier_name FROM Membership_tier ORDER BY FIELD(tier_name,'General','U22','Elite','CGV VIP','CGV VVIP');
-- EXPECT: the 5 seed tiers unchanged (rollback restored U22)

-- ----------------------------------------------------------
-- 4. UNIQUE(next_tier_name): a tier can be the next tier of at most one tier
-- ----------------------------------------------------------
-- EXPECT ERROR 1062 (duplicate entry 'Elite'): Elite is already the next tier of U22
UPDATE Membership_tier SET next_tier_name = 'Elite' WHERE tier_name = 'General';

-- ----------------------------------------------------------
-- 5. Default tier and promotion to U22 when the date of birth is updated
--    (a new customer always starts in General, even if under 22)
-- ----------------------------------------------------------
INSERT INTO User_account (account_id, email, phone_number, password, full_name)
VALUES ('AC0099', 'tmp.user@example.com', '0987000099', 'demo', 'Temp User');
INSERT INTO Customer (account_id, date_of_birth, gender, region, favorite_cinema_name)
VALUES ('AC0099', DATE_SUB(CURDATE(), INTERVAL 18 YEAR), 'Female', 'Ho Chi Minh', 'CGV Su Van Hanh');
SELECT account_id, tier_name, current_year_spending, expected_points, current_points
FROM Customer WHERE account_id = 'AC0099';
-- EXPECT: General, 0.00, 0, 0

-- 5a. Profile update: now 19 years old -> promoted General -> U22
UPDATE Customer SET date_of_birth = DATE_SUB(CURDATE(), INTERVAL 19 YEAR) WHERE account_id = 'AC0099';
SELECT account_id, tier_name FROM Customer WHERE account_id = 'AC0099';
-- EXPECT: U22

-- 5b. Profile update: now 40 years old -> NOT lowered here (demotion only at year end)
UPDATE Customer SET date_of_birth = DATE_SUB(CURDATE(), INTERVAL 40 YEAR) WHERE account_id = 'AC0099';
SELECT account_id, tier_name FROM Customer WHERE account_id = 'AC0099';
-- EXPECT: U22

DELETE FROM User_account WHERE account_id = 'AC0099';   -- cascades to Customer

-- ----------------------------------------------------------
-- 6. fn_calc_member_tier (helper of the triggers)
-- ----------------------------------------------------------
SELECT fn_calc_member_tier(0,       DATE_SUB(CURDATE(), INTERVAL 30 YEAR)) AS t1,  -- General
       fn_calc_member_tier(0,       DATE_SUB(CURDATE(), INTERVAL 18 YEAR)) AS t2,  -- U22 (age < 22, no spending needed)
       fn_calc_member_tier(0,       DATE_SUB(CURDATE(), INTERVAL 21 YEAR)) AS t3,  -- U22
       fn_calc_member_tier(0,       DATE_SUB(CURDATE(), INTERVAL 22 YEAR)) AS t4,  -- General (age 22 is too old)
       fn_calc_member_tier(600000,  DATE_SUB(CURDATE(), INTERVAL 30 YEAR)) AS t5,  -- General
       fn_calc_member_tier(2500000, DATE_SUB(CURDATE(), INTERVAL 30 YEAR)) AS t6,  -- Elite (U22 skipped)
       fn_calc_member_tier(2500000, DATE_SUB(CURDATE(), INTERVAL 18 YEAR)) AS t7,  -- Elite
       fn_calc_member_tier(4000000, DATE_SUB(CURDATE(), INTERVAL 30 YEAR)) AS t8,  -- CGV VIP
       fn_calc_member_tier(8000000, DATE_SUB(CURDATE(), INTERVAL 30 YEAR)) AS t9;  -- CGV VVIP

-- ----------------------------------------------------------
-- 7. Trigger 2.2.2: Booking -> Customer.current_year_spending (+ tier promotion)
--    Stand-alone mode: Constraint 5 (Booking total) does not exist here, so total_amount is entered by hand.
--    AC0006 = age 18, U22 | AC0007 = age 27, General | AC0012 = age 18, U22
-- ----------------------------------------------------------
-- 7a. Adult customer, 600,000: spending updated, tier stays General (not under 22, below Elite)
INSERT INTO Booking (booking_datetime, total_amount, account_id) VALUES (NOW(), 600000, 'AC0007');
SET @b_adult = LAST_INSERT_ID();
SELECT account_id, current_year_spending, tier_name FROM Customer WHERE account_id = 'AC0007';
-- EXPECT: 600000.00, General

-- 7b. Young customer (already U22 in the seed), 600,000: spending updated, tier stays U22
INSERT INTO Booking (booking_datetime, total_amount, account_id) VALUES (NOW(), 600000, 'AC0006');
SELECT account_id, current_year_spending, tier_name FROM Customer WHERE account_id = 'AC0006';
-- EXPECT: 600000.00, U22 (unchanged)

-- 7c. Another 1,500,000 for AC0006: total 2,100,000 -> promoted U22 -> Elite
INSERT INTO Booking (booking_datetime, total_amount, account_id) VALUES (NOW(), 1500000, 'AC0006');
SET @b_young = LAST_INSERT_ID();
SELECT account_id, current_year_spending, tier_name FROM Customer WHERE account_id = 'AC0006';
-- EXPECT: 2100000.00, Elite

-- 7d. UPDATE total of that booking to 4,000,000: total 4,600,000 -> CGV VIP
UPDATE Booking SET total_amount = 4000000 WHERE booking_id = @b_young;
SELECT account_id, current_year_spending, tier_name FROM Customer WHERE account_id = 'AC0006';
-- EXPECT: 4600000.00, CGV VIP

-- 7e. DELETE that booking: spending drops, tier is NOT lowered automatically
DELETE FROM Booking WHERE booking_id = @b_young;
SELECT account_id, current_year_spending, tier_name FROM Customer WHERE account_id = 'AC0006';
-- EXPECT: 600000.00, CGV VIP

-- 7f. A booking from LAST year does not count as current-year spending
INSERT INTO Booking (booking_datetime, total_amount, account_id)
VALUES (DATE_SUB(NOW(), INTERVAL 1 YEAR), 9000000, 'AC0007');
SELECT account_id, current_year_spending, tier_name FROM Customer WHERE account_id = 'AC0007';
-- EXPECT: 600000.00, General (unchanged)

-- 7g. Move the 600,000 booking of AC0007 to AC0012: both customers are recalculated
UPDATE Booking SET account_id = 'AC0012' WHERE booking_id = @b_adult;
SELECT account_id, current_year_spending, tier_name FROM Customer WHERE account_id IN ('AC0007', 'AC0012') ORDER BY account_id;
-- EXPECT: AC0007 -> 0.00, General | AC0012 -> 600000.00, U22

-- ----------------------------------------------------------
-- 8. Section 2.4 - fn_calc_booking_points
--    AC0009 = Elite (5% box office / 3% concession), AC0011 = CGV VVIP (10% / 5%)
-- ----------------------------------------------------------
-- 8a. No voucher: 2 valid tickets (100,000) + 1 cancelled ticket + combo 150,000, total 350,000
INSERT INTO Booking (booking_datetime, total_amount, account_id) VALUES (NOW(), 350000, 'AC0009');
SET @bk1 = LAST_INSERT_ID();
INSERT INTO Ticket (price, status, booking_id) VALUES (100000, 'Valid', @bk1), (100000, 'Valid', @bk1), (100000, 'Cancelled', @bk1);
INSERT INTO Combo_item_line (booking_id, combo_id, quantity, unit_price, subtotal) VALUES (@bk1, 1, 1, 150000, 150000);
SELECT fn_calc_booking_points(@bk1) AS points;
-- EXPECT: 14   (200,000 * 5% + 150,000 * 3% = 14,500 VND)

-- 8b. Same lines but a 10% voucher: total 315,000
INSERT INTO Booking (booking_datetime, total_amount, account_id) VALUES (NOW(), 315000, 'AC0009');
SET @bk2 = LAST_INSERT_ID();
INSERT INTO Ticket (price, status, booking_id) VALUES (100000, 'Valid', @bk2), (100000, 'Valid', @bk2);
INSERT INTO Combo_item_line (booking_id, combo_id, quantity, unit_price, subtotal) VALUES (@bk2, 1, 1, 150000, 150000);
SELECT fn_calc_booking_points(@bk2) AS points;
-- EXPECT: 13   (180,000 * 5% + 135,000 * 3% = 13,050 VND)

-- 8c. Higher tier (VVIP 10% / 5%): 2 tickets + combo 100,000, total 300,000
INSERT INTO Booking (booking_datetime, total_amount, account_id) VALUES (NOW(), 300000, 'AC0011');
SET @bk3 = LAST_INSERT_ID();
INSERT INTO Ticket (price, status, booking_id) VALUES (100000, 'Valid', @bk3), (100000, 'Valid', @bk3);
INSERT INTO Combo_item_line (booking_id, combo_id, quantity, unit_price, subtotal) VALUES (@bk3, 2, 1, 100000, 100000);
SELECT fn_calc_booking_points(@bk3) AS points;
-- EXPECT: 25   (200,000 * 10% + 100,000 * 5% = 25,000 VND)

-- 8d. Booking without any ticket or combo line
INSERT INTO Booking (booking_datetime, total_amount, account_id) VALUES (NOW(), 0, 'AC0009');
SELECT fn_calc_booking_points(LAST_INSERT_ID()) AS points;
-- EXPECT: 0

-- 8e. Invalid inputs
SELECT fn_calc_booking_points(NULL);     -- EXPECT ERROR 1644: booking ID must be a positive integer
SELECT fn_calc_booking_points(-5);       -- EXPECT ERROR 1644: booking ID must be a positive integer
SELECT fn_calc_booking_points(999999);   -- EXPECT ERROR 1644: booking not found

-- ----------------------------------------------------------
-- 9. Section 2.3 - sp_customer_spending_report(year, tier, region, min_spending, sort_order)
-- ----------------------------------------------------------
-- 9a. No filters: all 8 customers, current year, highest spender first
CALL sp_customer_spending_report(NULL, NULL, NULL, NULL, NULL);
-- EXPECT 8 rows in this order:
--   AC0009 665,000 (3 bookings) | AC0012 600,000 | AC0006 600,000 | AC0011 300,000 |
--   then the customers with 0 (by name): AC0013, AC0010, AC0008, AC0007

-- 9b. Only the Elite tier, lowest spending first
CALL sp_customer_spending_report(NULL, 'Elite', NULL, NULL, 'ASC');
-- EXPECT: 1 row (AC0009); AC0006 is CGV VIP after section 7

-- 9c. Region filter + HAVING: customers of Ho Chi Minh who spent at least 500,000
CALL sp_customer_spending_report(NULL, NULL, 'Ho Chi Minh', 500000, 'DESC');
-- EXPECT 3 rows: AC0009 (665,000), AC0012 (600,000), AC0006 (600,000); AC0007 (0) is removed by HAVING

-- 9d. Last year: only the 9,000,000 booking of AC0007 (inserted in 7f)
CALL sp_customer_spending_report(YEAR(CURDATE()) - 1, NULL, NULL, 1, NULL);
-- EXPECT: 1 row: AC0007, booking_count 1, total_spent 9000000.00

-- 9e. Filter that matches nobody
CALL sp_customer_spending_report(NULL, 'CGV VVIP', 'Ha Noi', NULL, NULL);
-- EXPECT: empty result set

-- ----------------------------------------------------------
-- 10. Year-end review: the only place where a tier goes DOWN
--     (closes the current year for the test; in production run it on 1 January with last year)
-- ----------------------------------------------------------
SELECT account_id, tier_name, current_year_spending FROM Customer ORDER BY account_id;   -- state before

-- 10a. EXPECT ERROR 1644: year in the future / NULL
CALL sp_annual_membership_review(YEAR(CURDATE()) + 1);
CALL sp_annual_membership_review(NULL);

-- 10b. Review of the current year
CALL sp_annual_membership_review(YEAR(CURDATE()));
SELECT account_id, tier_name, current_year_spending FROM Customer ORDER BY account_id;
-- EXPECT (tier decided by the finished year's spending and today's age; spending restarts at 0):
--   AC0006 CGV VIP -> U22      (600,000, age 18)
--   AC0007 General -> General  (0, age 27)
--   AC0008 U22     -> U22      (0, age 21)
--   AC0009 Elite   -> General  (665,000, age 31)
--   AC0010 CGV VIP -> General  (0, age 36)
--   AC0011 CGV VVIP-> General  (300,000, age 38)
--   AC0012 U22     -> U22      (600,000, age 18)
--   AC0013 General -> General  (0, age 41)
--   current_year_spending = 0.00 for everybody (no booking exists for next year)