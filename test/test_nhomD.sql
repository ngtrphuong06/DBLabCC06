-- =====================================================================
-- Part D (group D - Nguyen Truc Phuong): Integration & Routine Tests
-- Covers:
--   1. Row counts across all 23 tables (>= 5 rows/table)
--   2. Payment reconciliation (sp_verify_booking_payment for Bookings 1..12)
--   3. Derived-attribute consistency checks (capacity, total_amount, spending)
--   4. Section 2.3 Procedure 1: sp_list_showtimes (filters + sorting)
--   5. Section 2.4 Function 2: fn_room_occupancy_rate (valid + error cases)
--
-- Usage:
--   cmd /c "mysql -u root -p --default-character-set=utf8mb4 --force --table cgv_booking_system < test\test_nhomD.sql"
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Row count audit across ALL 23 tables (EXPECT every row_count >= 5)
-- ---------------------------------------------------------------------
SELECT '1. Row count audit (all 23 tables >= 5 rows)' AS test_section;
SELECT table_name, row_count,
       CASE WHEN row_count >= 5 THEN 'PASS' ELSE 'FAIL' END AS status
FROM (
    SELECT 'Cinema' AS table_name,               COUNT(*) AS row_count FROM Cinema
    UNION ALL SELECT 'Screening_room',         COUNT(*) FROM Screening_room
    UNION ALL SELECT 'Seat',                   COUNT(*) FROM Seat
    UNION ALL SELECT 'Movie',                  COUNT(*) FROM Movie
    UNION ALL SELECT 'Movie_director',         COUNT(*) FROM Movie_director
    UNION ALL SELECT 'Movie_cast_member',      COUNT(*) FROM Movie_cast_member
    UNION ALL SELECT 'Movie_genre',            COUNT(*) FROM Movie_genre
    UNION ALL SELECT 'Showtime',               COUNT(*) FROM Showtime
    UNION ALL SELECT 'User_account',           COUNT(*) FROM User_account
    UNION ALL SELECT 'Admin',                  COUNT(*) FROM Admin
    UNION ALL SELECT 'Membership_tier',        COUNT(*) FROM Membership_tier
    UNION ALL SELECT 'Customer',               COUNT(*) FROM Customer
    UNION ALL SELECT 'Point_history',          COUNT(*) FROM Point_history
    UNION ALL SELECT 'Wishlist',               COUNT(*) FROM Wishlist
    UNION ALL SELECT 'Voucher',                COUNT(*) FROM Voucher
    UNION ALL SELECT 'Booking',                COUNT(*) FROM Booking
    UNION ALL SELECT 'Ticket',                 COUNT(*) FROM Ticket
    UNION ALL SELECT 'Combo_item',             COUNT(*) FROM Combo_item
    UNION ALL SELECT 'Combo_item_line',        COUNT(*) FROM Combo_item_line
    UNION ALL SELECT 'Payment',                COUNT(*) FROM Payment
    UNION ALL SELECT 'Credit_card_payment',    COUNT(*) FROM Credit_card_payment
    UNION ALL SELECT 'E_wallet_payment',       COUNT(*) FROM E_wallet_payment
    UNION ALL SELECT 'CGV_giftcard_payment',   COUNT(*) FROM CGV_giftcard_payment
) AS counts;

-- ---------------------------------------------------------------------
-- 2. Verify RB6 (Payment totals match Booking.total_amount for 1..12)
-- ---------------------------------------------------------------------
SELECT '2. RB6 payment verification on all 12 seeded bookings (EXPECT all OK)' AS test_section;
CALL sp_verify_booking_payment(1);
CALL sp_verify_booking_payment(2);
CALL sp_verify_booking_payment(3);
CALL sp_verify_booking_payment(4);
CALL sp_verify_booking_payment(5);
CALL sp_verify_booking_payment(6);
CALL sp_verify_booking_payment(7);
CALL sp_verify_booking_payment(8);
CALL sp_verify_booking_payment(9);
CALL sp_verify_booking_payment(10);
CALL sp_verify_booking_payment(11);
CALL sp_verify_booking_payment(12);

-- ---------------------------------------------------------------------
-- 3. Derived attributes sanity check
-- ---------------------------------------------------------------------
SELECT '3. Derived attributes check (capacity, total_amount, current_year_spending)' AS test_section;
SELECT b.booking_id, b.account_id, b.showtime_id, b.voucher_code, b.total_amount
FROM Booking b
ORDER BY b.booking_id;

SELECT c.account_id, u.full_name, c.tier_name, c.current_year_spending
FROM Customer c
JOIN User_account u ON u.account_id = c.account_id
ORDER BY c.account_id;

-- ---------------------------------------------------------------------
-- 4. Section 2.3 Procedure 1: sp_list_showtimes
-- ---------------------------------------------------------------------
SELECT '4a. sp_list_showtimes: all showtimes sorted by occupancy_rate DESC' AS test_section;
CALL sp_list_showtimes(NULL, NULL, NULL, 'all', NULL, NULL, 'occupancy_rate', 'DESC');

SELECT '4b. sp_list_showtimes: upcoming at CGV Landmark 81' AS test_section;
CALL sp_list_showtimes('CGV Landmark 81', NULL, NULL, 'upcoming', NULL, NULL, 'start_time', 'ASC');

SELECT '4c. sp_list_showtimes: search Dune + format IMAX 2D' AS test_section;
CALL sp_list_showtimes(NULL, NULL, NULL, 'all', 'Dune', 'IMAX 2D', 'start_time', 'ASC');

SELECT '4d. sp_list_showtimes: past showtimes sorted by slot_minutes DESC' AS test_section;
CALL sp_list_showtimes(NULL, NULL, NULL, 'past', NULL, NULL, 'slot_minutes', 'DESC');

SELECT '4e. sp_list_showtimes: movie 4 sorted by title ASC' AS test_section;
CALL sp_list_showtimes(NULL, 4, NULL, 'all', NULL, NULL, 'title', 'ASC');

-- ---------------------------------------------------------------------
-- 5. Section 2.4 Function 2: fn_room_occupancy_rate
-- ---------------------------------------------------------------------
SELECT '5a. fn_room_occupancy_rate: valid showtimes (1=2.88, 6=3.60, 7=2.13, 10=33.33, 12=0.00)' AS test_section;
SELECT s.showtime_id,
       r.cinema_name,
       r.room_name,
       r.capacity,
       fn_room_occupancy_rate(s.showtime_id) AS occupancy_rate
FROM Showtime s
JOIN Screening_room r ON r.room_id = s.room_id
WHERE s.showtime_id IN (1, 6, 7, 10, 12)
ORDER BY s.showtime_id;

SELECT '5b. EXPECT ERROR 1644: NULL showtime_id' AS test_section;
SELECT fn_room_occupancy_rate(NULL) AS occupancy_rate;

SELECT '5c. EXPECT ERROR 1644: zero showtime_id' AS test_section;
SELECT fn_room_occupancy_rate(0) AS occupancy_rate;

SELECT '5d. EXPECT ERROR 1644: negative showtime_id' AS test_section;
SELECT fn_room_occupancy_rate(-5) AS occupancy_rate;

SELECT '5e. EXPECT ERROR 1644: non-existent showtime_id' AS test_section;
SELECT fn_room_occupancy_rate(99999) AS occupancy_rate;

-- ---------------------------------------------------------------------
-- 6. Cross-check Group A routines on integrated seed data
-- ---------------------------------------------------------------------
SELECT '6. Cross-check Group A: sp_customer_spending_report & fn_calc_booking_points' AS test_section;
CALL sp_customer_spending_report(NULL, NULL, NULL, 1, 'DESC');
CALL sp_customer_spending_report(YEAR(CURDATE()) - 1, NULL, NULL, 1, 'DESC');
SELECT b.booking_id, b.account_id, b.total_amount, fn_calc_booking_points(b.booking_id) AS earned_points
FROM Booking b
WHERE b.booking_id IN (1, 2, 6, 9)
ORDER BY b.booking_id;
