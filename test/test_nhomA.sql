-- ==========================================================
-- GROUP A (Khang): INTEGRATED TEST SCRIPT
-- Covers: seed counts, Constraint 9 (Point expiration timeline), Reward rate range (0-100),
--         Constraint 8 (Membership upgrade logic), UNIQUE next tier, default tier + U22 by age,
--         fn_calc_member_tier, trigger 2.2.2 (spending + promotion via Group C RB5 chain),
--         fn_calc_booking_points (2.4), sp_customer_spending_report (2.3),
--         sp_annual_membership_review (year-end demotion).
--
-- HOW TO RUN (from the repo root, on the integrated database after sql/run_all.sql):
--   mysql -u root -p --default-character-set=utf8mb4 --force --table cgv_booking_system < test/test_nhomA.sql
--
-- Non-destructive: wrapped in START TRANSACTION ... ROLLBACK so seed data is untouched.
-- Legend: "EXPECT ERROR ..." = the statement MUST fail with that error.
--         "EXPECT ..."       = compare the SELECT output with the comment.
-- ==========================================================

START TRANSACTION;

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
-- 1. Constraint 9 (Point expiration timeline): expire_date > transaction_date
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
-- 2a. EXPECT ERROR 3819 (chk_tier_rates): box office rate above 100
UPDATE Membership_tier SET box_office_rate = 101 WHERE tier_name = 'CGV VVIP';
-- 2b. EXPECT ERROR 3819 (chk_tier_rates): negative concession rate
UPDATE Membership_tier SET concession_rate = -1 WHERE tier_name = 'General';

-- ----------------------------------------------------------
-- 3. Constraint 8 (Membership upgrade logic): next tier must have rates >= current tier
--    Seed rates: VVIP 10/5, VIP 7/4, Elite 5/3, U22 5/3, General 5/3
-- ----------------------------------------------------------
-- 3a. EXPECT ERROR 1644: lowering VVIP below its preceding tier VIP (7)
UPDATE Membership_tier SET box_office_rate = 6 WHERE tier_name = 'CGV VVIP';

-- 3b. EXPECT ERROR 1644: raising VIP above its next tier VVIP (10)
UPDATE Membership_tier SET box_office_rate = 11 WHERE tier_name = 'CGV VIP';

-- 3c. EXPECT: success (Elite 6 is between U22 5 and VIP 7), then restore
UPDATE Membership_tier SET box_office_rate = 6 WHERE tier_name = 'Elite';
UPDATE Membership_tier SET box_office_rate = 5 WHERE tier_name = 'Elite';

-- 3d. INSERT trigger: temporarily remove U22 (using SAVEPOINT inside outer transaction)
SAVEPOINT sp_3d;
SET FOREIGN_KEY_CHECKS = 0;
DELETE FROM Membership_tier WHERE tier_name = 'U22';
SET FOREIGN_KEY_CHECKS = 1;
-- EXPECT ERROR 1644: U22 rates 9/9 are higher than its next tier Elite (5/3)
INSERT INTO Membership_tier (tier_name, box_office_rate, concession_rate, account_id, next_tier_name)
VALUES ('U22', 9.00, 9.00, 'AC0003', 'Elite');
-- EXPECT: success (rates 5/3 <= Elite 5/3)
INSERT INTO Membership_tier (tier_name, box_office_rate, concession_rate, account_id, next_tier_name)
VALUES ('U22', 5.00, 3.00, 'AC0003', 'Elite');
ROLLBACK TO SAVEPOINT sp_3d;

SELECT tier_name, box_office_rate, concession_rate, next_tier_name
FROM Membership_tier
ORDER BY FIELD(tier_name, 'General', 'U22', 'Elite', 'CGV VIP', 'CGV VVIP');
-- EXPECT: the 5 seed tiers unchanged

-- ----------------------------------------------------------
-- 4. UNIQUE(next_tier_name): a tier can be the next tier of at most one tier
-- ----------------------------------------------------------
-- EXPECT ERROR 1062 (duplicate entry 'Elite'): Elite is already the next tier of U22
UPDATE Membership_tier SET next_tier_name = 'Elite' WHERE tier_name = 'General';

-- ----------------------------------------------------------
-- 5. Default tier and promotion to U22 when date_of_birth is updated
-- ----------------------------------------------------------
INSERT INTO User_account (account_id, email, phone_number, password, full_name)
VALUES ('AC0099', 'tmp.user@example.com', '0987000099', 'demo', 'Temp User');
INSERT INTO Customer (account_id, date_of_birth, gender, region, favorite_cinema_name)
VALUES ('AC0099', DATE_SUB(CURDATE(), INTERVAL 18 YEAR), 'Female', 'Ho Chi Minh', 'CGV Landmark 81');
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
       fn_calc_member_tier(0,       DATE_SUB(CURDATE(), INTERVAL 18 YEAR)) AS t2,  -- U22
       fn_calc_member_tier(0,       DATE_SUB(CURDATE(), INTERVAL 21 YEAR)) AS t3,  -- U22
       fn_calc_member_tier(0,       DATE_SUB(CURDATE(), INTERVAL 22 YEAR)) AS t4,  -- General
       fn_calc_member_tier(600000,  DATE_SUB(CURDATE(), INTERVAL 30 YEAR)) AS t5,  -- General
       fn_calc_member_tier(2500000, DATE_SUB(CURDATE(), INTERVAL 30 YEAR)) AS t6,  -- Elite
       fn_calc_member_tier(2500000, DATE_SUB(CURDATE(), INTERVAL 18 YEAR)) AS t7,  -- Elite
       fn_calc_member_tier(4000000, DATE_SUB(CURDATE(), INTERVAL 30 YEAR)) AS t8,  -- CGV VIP
       fn_calc_member_tier(8000000, DATE_SUB(CURDATE(), INTERVAL 30 YEAR)) AS t9;  -- CGV VVIP

-- ----------------------------------------------------------
-- Setup for Sections 7 & 8: pick an unbooked upcoming showtime and 10 available seats
-- ----------------------------------------------------------
SAVEPOINT sp_before_bookings;

SELECT s.showtime_id, s.room_id
INTO @test_st_id, @test_room_id
FROM Showtime s
LEFT JOIN Booking b ON b.showtime_id = s.showtime_id
WHERE b.booking_id IS NULL AND s.start_time > NOW()
ORDER BY s.showtime_id ASC
LIMIT 1;

SELECT seat_row, seat_number INTO @r1,  @n1  FROM Seat WHERE room_id = @test_room_id AND status = 'Available' ORDER BY seat_row, seat_number LIMIT 0, 1;
SELECT seat_row, seat_number INTO @r2,  @n2  FROM Seat WHERE room_id = @test_room_id AND status = 'Available' ORDER BY seat_row, seat_number LIMIT 1, 1;
SELECT seat_row, seat_number INTO @r3,  @n3  FROM Seat WHERE room_id = @test_room_id AND status = 'Available' ORDER BY seat_row, seat_number LIMIT 2, 1;
SELECT seat_row, seat_number INTO @r4,  @n4  FROM Seat WHERE room_id = @test_room_id AND status = 'Available' ORDER BY seat_row, seat_number LIMIT 3, 1;
SELECT seat_row, seat_number INTO @r5,  @n5  FROM Seat WHERE room_id = @test_room_id AND status = 'Available' ORDER BY seat_row, seat_number LIMIT 4, 1;
SELECT seat_row, seat_number INTO @r6,  @n6  FROM Seat WHERE room_id = @test_room_id AND status = 'Available' ORDER BY seat_row, seat_number LIMIT 5, 1;
SELECT seat_row, seat_number INTO @r7,  @n7  FROM Seat WHERE room_id = @test_room_id AND status = 'Available' ORDER BY seat_row, seat_number LIMIT 6, 1;
SELECT seat_row, seat_number INTO @r8,  @n8  FROM Seat WHERE room_id = @test_room_id AND status = 'Available' ORDER BY seat_row, seat_number LIMIT 7, 1;
SELECT seat_row, seat_number INTO @r9,  @n9  FROM Seat WHERE room_id = @test_room_id AND status = 'Available' ORDER BY seat_row, seat_number LIMIT 8, 1;
SELECT seat_row, seat_number INTO @r10, @n10 FROM Seat WHERE room_id = @test_room_id AND status = 'Available' ORDER BY seat_row, seat_number LIMIT 9, 1;

-- ----------------------------------------------------------
-- 7. Trigger 2.2.2: Ticket -> Booking.total_amount (RB5) -> Customer.current_year_spending (+ promotion)
--    Integrated seed starting values:
--    AC0006 = 845,000 (U22) | AC0007 = 345,000 (General) | AC0012 = 415,000 (U22)
-- ----------------------------------------------------------
-- 7a. Adult customer AC0007 (+600,000): spending 345,000 -> 945,000, tier stays General
INSERT INTO Booking (booking_datetime, account_id, showtime_id) VALUES (NOW(), 'AC0007', @test_st_id);
SET @b_adult = LAST_INSERT_ID();
INSERT INTO Ticket (price, qr_code, status, booking_id, room_id, seat_row, seat_number)
VALUES (600000, 'QR_TESTA_7A', 'Valid', @b_adult, @test_room_id, @r1, @n1);
SELECT account_id, current_year_spending, tier_name FROM Customer WHERE account_id = 'AC0007';
-- EXPECT: 945000.00, General

-- 7b. Young customer AC0006 (+600,000): spending 845,000 -> 1,445,000, tier stays U22
INSERT INTO Booking (booking_datetime, account_id, showtime_id) VALUES (NOW(), 'AC0006', @test_st_id);
SET @b_young_1 = LAST_INSERT_ID();
INSERT INTO Ticket (price, qr_code, status, booking_id, room_id, seat_row, seat_number)
VALUES (600000, 'QR_TESTA_7B', 'Valid', @b_young_1, @test_room_id, @r2, @n2);
SELECT account_id, current_year_spending, tier_name FROM Customer WHERE account_id = 'AC0006';
-- EXPECT: 1445000.00, U22

-- 7c. Another 1,500,000 for AC0006: spending 2,945,000 -> promoted U22 -> Elite
INSERT INTO Booking (booking_datetime, account_id, showtime_id) VALUES (NOW(), 'AC0006', @test_st_id);
SET @b_young = LAST_INSERT_ID();
INSERT INTO Ticket (price, qr_code, status, booking_id, room_id, seat_row, seat_number)
VALUES (1500000, 'QR_TESTA_7C', 'Valid', @b_young, @test_room_id, @r3, @n3);
SELECT account_id, current_year_spending, tier_name FROM Customer WHERE account_id = 'AC0006';
-- EXPECT: 2945000.00, Elite

-- 7d. UPDATE ticket price to 4,000,000 -> RB5 updates Booking -> total 5,445,000 -> CGV VIP
UPDATE Ticket SET price = 4000000 WHERE qr_code = 'QR_TESTA_7C';
SELECT account_id, current_year_spending, tier_name FROM Customer WHERE account_id = 'AC0006';
-- EXPECT: 5445000.00, CGV VIP

-- 7e. DELETE that booking: spending drops to 1,445,000, tier is NOT lowered automatically
DELETE FROM Booking WHERE booking_id = @b_young;
SELECT account_id, current_year_spending, tier_name FROM Customer WHERE account_id = 'AC0006';
-- EXPECT: 1445000.00, CGV VIP

-- 7f. A booking from LAST year does not count as current-year spending
INSERT INTO Booking (booking_datetime, account_id, showtime_id)
VALUES (DATE_SUB(NOW(), INTERVAL 1 YEAR), 'AC0007', @test_st_id);
SET @b_lastyear = LAST_INSERT_ID();
INSERT INTO Ticket (price, qr_code, status, booking_id, room_id, seat_row, seat_number)
VALUES (9000000, 'QR_TESTA_7F', 'Valid', @b_lastyear, @test_room_id, @r4, @n4);
SELECT account_id, current_year_spending, tier_name FROM Customer WHERE account_id = 'AC0007';
-- EXPECT: 945000.00, General (unchanged)

-- 7g. Move the 600,000 booking of AC0007 to AC0012: both customers are recalculated
UPDATE Booking SET account_id = 'AC0012' WHERE booking_id = @b_adult;
SELECT account_id, current_year_spending, tier_name
FROM Customer WHERE account_id IN ('AC0007', 'AC0012') ORDER BY account_id;
-- EXPECT: AC0007 -> 345000.00, General | AC0012 -> 1015000.00, U22

-- ----------------------------------------------------------
-- 8. Section 2.4 - fn_calc_booking_points
--    AC0009 = Elite (5% box office / 3% concession), AC0011 = CGV VVIP (10% / 5%)
-- ----------------------------------------------------------
-- 8a. No voucher: 2 valid tickets (100,000) + 1 cancelled ticket + combo 150,000 -> total 350,000
INSERT INTO Booking (booking_datetime, account_id, showtime_id) VALUES (NOW(), 'AC0009', @test_st_id);
SET @bk1 = LAST_INSERT_ID();
INSERT INTO Ticket (price, qr_code, status, booking_id, room_id, seat_row, seat_number) VALUES
  (100000, 'QR_TESTA_8A1', 'Valid',     @bk1, @test_room_id, @r5, @n5),
  (100000, 'QR_TESTA_8A2', 'Valid',     @bk1, @test_room_id, @r6, @n6),
  (100000, 'QR_TESTA_8A3', 'Cancelled', @bk1, @test_room_id, @r7, @n7);
INSERT INTO Combo_item_line (booking_id, combo_id, quantity, unit_price) VALUES (@bk1, 1, 1, 150000);
SELECT fn_calc_booking_points(@bk1) AS points;
-- EXPECT: 14   (200,000 * 5% + 150,000 * 3% = 14,500 VND)

-- 8b. Same lines with a 10% voucher -> total 315,000 (also reuses cancelled seat @r7,@n7)
INSERT INTO Voucher (voucher_code, discount_amount, discount_percentage, min_order_value, valid_from, valid_to, account_id)
VALUES ('TESTA10PCT', NULL, 10.00, 0.00, DATE_SUB(NOW(), INTERVAL 1 DAY), DATE_ADD(NOW(), INTERVAL 1 DAY), NULL);
INSERT INTO Booking (booking_datetime, account_id, showtime_id) VALUES (NOW(), 'AC0009', @test_st_id);
SET @bk2 = LAST_INSERT_ID();
INSERT INTO Ticket (price, qr_code, status, booking_id, room_id, seat_row, seat_number) VALUES
  (100000, 'QR_TESTA_8B1', 'Valid', @bk2, @test_room_id, @r7, @n7),
  (100000, 'QR_TESTA_8B2', 'Valid', @bk2, @test_room_id, @r8, @n8);
INSERT INTO Combo_item_line (booking_id, combo_id, quantity, unit_price) VALUES (@bk2, 1, 1, 150000);
UPDATE Booking SET voucher_code = 'TESTA10PCT' WHERE booking_id = @bk2;
SELECT fn_calc_booking_points(@bk2) AS points;
-- EXPECT: 13   (180,000 * 5% + 135,000 * 3% = 13,050 VND)

-- 8c. Higher tier (VVIP 10% / 5%): 2 tickets + combo 100,000 -> total 300,000
INSERT INTO Booking (booking_datetime, account_id, showtime_id) VALUES (NOW(), 'AC0011', @test_st_id);
SET @bk3 = LAST_INSERT_ID();
INSERT INTO Ticket (price, qr_code, status, booking_id, room_id, seat_row, seat_number) VALUES
  (100000, 'QR_TESTA_8C1', 'Valid', @bk3, @test_room_id, @r9,  @n9),
  (100000, 'QR_TESTA_8C2', 'Valid', @bk3, @test_room_id, @r10, @n10);
INSERT INTO Combo_item_line (booking_id, combo_id, quantity, unit_price) VALUES (@bk3, 2, 1, 100000);
SELECT fn_calc_booking_points(@bk3) AS points;
-- EXPECT: 25   (200,000 * 10% + 100,000 * 5% = 25,000 VND)

-- 8d. Booking without any ticket or combo line
INSERT INTO Booking (booking_datetime, account_id, showtime_id) VALUES (NOW(), 'AC0009', @test_st_id);
SELECT fn_calc_booking_points(LAST_INSERT_ID()) AS points;
-- EXPECT: 0

-- 8e. Invalid inputs
SELECT fn_calc_booking_points(NULL);     -- EXPECT ERROR 1644: booking ID must be a positive integer
SELECT fn_calc_booking_points(-5);       -- EXPECT ERROR 1644: booking ID must be a positive integer
SELECT fn_calc_booking_points(999999);   -- EXPECT ERROR 1644: booking not found

-- Restore seeded bookings/customers before testing reports and annual review
ROLLBACK TO SAVEPOINT sp_before_bookings;

-- ----------------------------------------------------------
-- 9. Section 2.3 - sp_customer_spending_report (on clean integrated seed data)
-- ----------------------------------------------------------
-- 9a. No filters: all 8 customers, current year, highest spender first
CALL sp_customer_spending_report(NULL, NULL, NULL, NULL, NULL);
-- EXPECT: 8 rows (AC0010 highest, AC0013 = 0.00)

-- 9b. Only the Elite tier, lowest spending first
CALL sp_customer_spending_report(NULL, 'Elite', NULL, NULL, 'ASC');
-- EXPECT: 1 row (AC0009)

-- 9c. Region filter + HAVING: customers of Ho Chi Minh who spent at least 500,000
CALL sp_customer_spending_report(NULL, NULL, 'Ho Chi Minh', 500000, 'DESC');
-- EXPECT: 3 rows (AC0010, AC0006, AC0009)

-- 9d. Last year: only the customer of prior-year Booking 12
CALL sp_customer_spending_report(YEAR(CURDATE()) - 1, NULL, NULL, 1, NULL);
-- EXPECT: 1 row (Booking 12's customer)

-- 9e. Filter that matches nobody
CALL sp_customer_spending_report(NULL, 'CGV VVIP', 'Ha Noi', NULL, NULL);
-- EXPECT: empty result set

-- ----------------------------------------------------------
-- 10. Year-end review: the only place where a tier goes DOWN
-- ----------------------------------------------------------
SELECT account_id, tier_name, current_year_spending FROM Customer ORDER BY account_id;

-- 10a. EXPECT ERROR 1644: year in the future / NULL
CALL sp_annual_membership_review(YEAR(CURDATE()) + 1);
CALL sp_annual_membership_review(NULL);

-- 10b. Review of the current year
CALL sp_annual_membership_review(YEAR(CURDATE()));
SELECT account_id, tier_name, current_year_spending FROM Customer ORDER BY account_id;
-- EXPECT: tiers re-evaluated from spending & age; current_year_spending = 0.00 for all

-- Roll back everything so the database remains in its exact seeded state
ROLLBACK;