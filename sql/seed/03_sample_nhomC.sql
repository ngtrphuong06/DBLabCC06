-- =====================================================================
-- Part C / D: Sample Data for Group C (Booking, Ticket, Voucher, Combo, Payment)
-- Authors: Nguyen Truc Phuong (Group D) & Quoc Thinh (Group C)
--
-- Run order:
--   DDL (B -> A -> C) -> Triggers (B -> C -> A) -> Routines (B -> A -> C -> D)
--   -> Seed B -> Seed A -> Seed C (this file)
--
-- Contracts respected:
--   * Group A Customers: AC0006 .. AC0013 (AC0013 left with 0 bookings)
--   * Group B Showtimes:
--       - Showtime 1 (room 2 IMAX, avoid C7), Showtime 2 (room 1 2D, avoid A1, A2),
--         Showtime 3 (room 4 2D), Showtime 4 (room 6 2D), Showtime 5 (room 5 4DX, avoid F10)
--       - Showtime 6 (future, room 2 IMAX, avoid C7) MUST have >= 1 booking for test_nhomB.sql
--       - Showtime 7 (future, room 1 2D, avoid A1, A2), Showtime 10 (future, room 3 GOLD CLASS, 18 seats)
--       - Showtimes 8, 9, 11, 12, 13 kept at 0 bookings (required by test_nhomB.sql)
--   * Every Group C table has >= 5 rows; Bookings start with voucher_code = NULL,
--     then Tickets & Combos are added, then Vouchers are applied (triggers RB5/RB7
--     and Group A trigger 2.2.2 automatically compute total_amount & spending).
-- =====================================================================

SET @yr_date  = MAKEDATE(YEAR(CURDATE()), 1);
SET @yr_start = TIMESTAMP(@yr_date, '00:00:00');
SET @yr_end   = TIMESTAMP(MAKEDATE(YEAR(CURDATE()) + 1, 1) - INTERVAL 1 DAY, '23:59:59');
SET @last_yr_booking = TIMESTAMP(MAKEDATE(YEAR(CURDATE()) - 1, 300), '19:00:00');
SET @exp_start = TIMESTAMP(MAKEDATE(YEAR(CURDATE()) - 2, 1), '00:00:00');
SET @exp_end   = TIMESTAMP(MAKEDATE(YEAR(CURDATE()) - 2, 180), '23:59:59');

-- ---------------------------------------------------------------------
-- 1. Combo_item (6 rows: 5 Available, 1 Unavailable)
-- ---------------------------------------------------------------------
INSERT INTO Combo_item (combo_id, name, description, image_url, status, price) VALUES
(1, 'My Combo',             '1 Bắp lớn + 1 Nước siêu lớn',                   'https://cdn.example.com/combos/my-combo.jpg',        'Available',    95000.00),
(2, 'CGV Couple Combo',     '1 Bắp lớn + 2 Nước siêu lớn',                   'https://cdn.example.com/combos/couple-combo.jpg',    'Available',   125000.00),
(3, 'Family Combo',         '2 Bắp lớn + 4 Nước lớn + 2 Snack',              'https://cdn.example.com/combos/family-combo.jpg',    'Available',   210000.00),
(4, 'Popcorn Cheese Large', '1 Bắp rang vị phô mai cỡ lớn',                  'https://cdn.example.com/combos/popcorn-cheese.jpg',  'Available',    65000.00),
(5, 'Coca-Cola Zero Large', '1 Ly nước ngọt Coca-Cola Zero cỡ lớn',          'https://cdn.example.com/combos/coke-zero.jpg',       'Available',    40000.00),
(6, 'Dune Limited Tumbler', 'Ly giữ nhiệt phiên bản giới hạn (ngừng bán)',   'https://cdn.example.com/combos/dune-tumbler.jpg',    'Unavailable', 189000.00);

-- ---------------------------------------------------------------------
-- 2. Voucher (9 rows: 5 to be applied, 2 active unused, 1 expired, 1 upcoming)
-- ---------------------------------------------------------------------
INSERT INTO Voucher (voucher_code, discount_amount, discount_percentage, min_order_value, valid_from, valid_to, account_id) VALUES
('CGV50K',    50000.00, NULL,  250000.00, @yr_start,                       @yr_end,                         'AC0006'),
('CGV10PCT',  NULL,     10.00, 200000.00, @yr_start,                       @yr_end,                         NULL),
('CGV30K',    30000.00, NULL,  180000.00, @yr_start,                       @yr_end,                         'AC0009'),
('IMAX15PCT', NULL,     15.00, 300000.00, @yr_start,                       @yr_end,                         'AC0010'),
('GOLD40K',   40000.00, NULL,  250000.00, @yr_start,                       @yr_end,                         NULL),
('DEMO25K',   25000.00, NULL,  150000.00, @yr_start,                       @yr_end,                         NULL),
('VIP20PCT',  NULL,     20.00, 200000.00, @yr_start,                       @yr_end,                         'AC0007'),
('EXPIRED20', 20000.00, NULL,  100000.00, @exp_start,                      @exp_end,                        'AC0006'),
('FUTURE50K', 50000.00, NULL,  200000.00, NOW() + INTERVAL 30 DAY,         NOW() + INTERVAL 60 DAY,         NULL);

-- ---------------------------------------------------------------------
-- 3. Booking (12 rows; inserted with voucher_code = NULL first)
--    Bookings 1..11 are in YEAR(CURDATE()); Booking 12 is in YEAR(CURDATE()) - 1.
-- ---------------------------------------------------------------------
INSERT INTO Booking (booking_id, booking_datetime, total_amount, account_id, showtime_id, voucher_code) VALUES
(1,  TIMESTAMP(@yr_date + INTERVAL 15 DAY,  '18:30:00'), 0.00, 'AC0006',  1, NULL),
(2,  TIMESTAMP(@yr_date + INTERVAL 22 DAY,  '19:15:00'), 0.00, 'AC0007',  1, NULL),
(3,  TIMESTAMP(@yr_date + INTERVAL 35 DAY,  '17:45:00'), 0.00, 'AC0008',  2, NULL),
(4,  TIMESTAMP(@yr_date + INTERVAL 48 DAY,  '19:50:00'), 0.00, 'AC0009',  3, NULL),
(5,  TIMESTAMP(@yr_date + INTERVAL 62 DAY,  '09:15:00'), 0.00, 'AC0009',  4, NULL),
(6,  TIMESTAMP(@yr_date + INTERVAL 75 DAY,  '12:00:00'), 0.00, 'AC0010',  6, NULL),
(7,  TIMESTAMP(@yr_date + INTERVAL 88 DAY,  '15:20:00'), 0.00, 'AC0011',  6, NULL),
(8,  TIMESTAMP(@yr_date + INTERVAL 100 DAY, '20:10:00'), 0.00, 'AC0012',  5, NULL),
(9,  TIMESTAMP(@yr_date + INTERVAL 115 DAY, '11:30:00'), 0.00, 'AC0010', 10, NULL),
(10, TIMESTAMP(@yr_date + INTERVAL 130 DAY, '13:00:00'), 0.00, 'AC0006', 10, NULL),
(11, TIMESTAMP(@yr_date + INTERVAL 145 DAY, '16:40:00'), 0.00, 'AC0011',  7, NULL),
(12, @last_yr_booking,                                   0.00, 'AC0007',  2, NULL);

-- ---------------------------------------------------------------------
-- 4. Ticket (29 rows across Bookings 1..12; includes 1 Cancelled ticket)
--    Triggers RB3, RB4, RB5 (total_amount) and Group A 2.2.2 run automatically.
-- ---------------------------------------------------------------------
INSERT INTO Ticket (ticket_id, price, qr_code, status, booking_id, room_id, seat_row, seat_number) VALUES
-- Booking 1 -> Showtime 1 (room 2 IMAX)
(1,  140000.00, 'QR_CGV_0001', 'Valid',     1, 2, 'E',  7),
(2,  140000.00, 'QR_CGV_0002', 'Valid',     1, 2, 'E',  8),
-- Booking 2 -> Showtime 1 (room 2 IMAX; Ticket 5 is Cancelled so excluded from RB5 & occupancy)
(3,  140000.00, 'QR_CGV_0003', 'Valid',     2, 2, 'F',  5),
(4,  140000.00, 'QR_CGV_0004', 'Valid',     2, 2, 'F',  6),
(5,  140000.00, 'QR_CGV_0005', 'Cancelled', 2, 2, 'F',  7),
-- Booking 3 -> Showtime 2 (room 1 2D)
(6,  100000.00, 'QR_CGV_0006', 'Used',      3, 1, 'D',  5),
(7,  100000.00, 'QR_CGV_0007', 'Used',      3, 1, 'D',  6),
-- Booking 4 -> Showtime 3 (room 4 2D)
(8,  105000.00, 'QR_CGV_0008', 'Used',      4, 4, 'C',  4),
(9,  105000.00, 'QR_CGV_0009', 'Used',      4, 4, 'C',  5),
-- Booking 5 -> Showtime 4 (room 6 2D)
(10,  95000.00, 'QR_CGV_0010', 'Used',      5, 6, 'E',  3),
(11,  95000.00, 'QR_CGV_0011', 'Used',      5, 6, 'E',  4),
(12,  95000.00, 'QR_CGV_0012', 'Used',      5, 6, 'E',  5),
-- Booking 6 -> Showtime 6 (room 2 IMAX, future)
(13, 150000.00, 'QR_CGV_0013', 'Valid',     6, 2, 'G',  6),
(14, 150000.00, 'QR_CGV_0014', 'Valid',     6, 2, 'G',  7),
(15, 150000.00, 'QR_CGV_0015', 'Valid',     6, 2, 'G',  8),
-- Booking 7 -> Showtime 6 (room 2 IMAX, future)
(16, 150000.00, 'QR_CGV_0016', 'Valid',     7, 2, 'H', 10),
(17, 150000.00, 'QR_CGV_0017', 'Valid',     7, 2, 'H', 11),
-- Booking 8 -> Showtime 5 (room 5 4DX, past)
(18, 160000.00, 'QR_CGV_0018', 'Used',      8, 5, 'D',  5),
(19, 160000.00, 'QR_CGV_0019', 'Used',      8, 5, 'D',  6),
-- Booking 9 -> Showtime 10 (room 3 GOLD CLASS, 18 seats, future)
(20, 220000.00, 'QR_CGV_0020', 'Valid',     9, 3, 'B',  1),
(21, 220000.00, 'QR_CGV_0021', 'Valid',     9, 3, 'B',  2),
(22, 220000.00, 'QR_CGV_0022', 'Valid',     9, 3, 'B',  3),
(23, 220000.00, 'QR_CGV_0023', 'Valid',     9, 3, 'B',  4),
-- Booking 10 -> Showtime 10 (room 3 GOLD CLASS, 18 seats, future -> 6/18 = 33.33%)
(24, 220000.00, 'QR_CGV_0024', 'Valid',    10, 3, 'C',  5),
(25, 220000.00, 'QR_CGV_0025', 'Valid',    10, 3, 'C',  6),
-- Booking 11 -> Showtime 7 (room 1 2D, future)
(26, 100000.00, 'QR_CGV_0026', 'Valid',    11, 1, 'E',  5),
(27, 100000.00, 'QR_CGV_0027', 'Valid',    11, 1, 'E',  6),
-- Booking 12 -> Showtime 2 (room 1 2D, previous year)
(28, 100000.00, 'QR_CGV_0028', 'Used',     12, 1, 'C',  3),
(29, 100000.00, 'QR_CGV_0029', 'Used',     12, 1, 'C',  4);

-- ---------------------------------------------------------------------
-- 5. Combo_item_line (10 rows; subtotal is GENERATED ALWAYS STORED)
-- ---------------------------------------------------------------------
INSERT INTO Combo_item_line (booking_id, combo_id, quantity, unit_price) VALUES
( 1, 1, 1,  95000.00),
( 2, 4, 1,  65000.00),
( 3, 2, 1, 125000.00),
( 4, 5, 2,  40000.00),
( 5, 3, 1, 210000.00),
( 6, 2, 1, 125000.00),
( 8, 1, 1,  95000.00),
( 9, 4, 2,  65000.00),
(10, 5, 2,  40000.00),
(11, 1, 1,  95000.00);

-- ---------------------------------------------------------------------
-- 6. Apply Vouchers to Bookings (triggers RB7 + RB5 + Group A 2.2.2)
--    Resulting Booking.total_amount:
--      B1:  375,000 - 50,000 = 325,000.00
--      B2:  345,000          = 345,000.00
--      B3:  325,000 - 10%    = 292,500.00
--      B4:  290,000          = 290,000.00
--      B5:  495,000 - 30,000 = 465,000.00
--      B6:  575,000 - 15%    = 488,750.00
--      B7:  300,000          = 300,000.00
--      B8:  415,000          = 415,000.00
--      B9: 1010,000 - 40,000 = 970,000.00
--      B10: 520,000          = 520,000.00
--      B11: 295,000          = 295,000.00
--      B12: 200,000          = 200,000.00
-- ---------------------------------------------------------------------
UPDATE Booking SET voucher_code = 'CGV50K'    WHERE booking_id = 1;
UPDATE Booking SET voucher_code = 'CGV10PCT'  WHERE booking_id = 3;
UPDATE Booking SET voucher_code = 'CGV30K'    WHERE booking_id = 5;
UPDATE Booking SET voucher_code = 'IMAX15PCT' WHERE booking_id = 6;
UPDATE Booking SET voucher_code = 'GOLD40K'   WHERE booking_id = 9;

-- ---------------------------------------------------------------------
-- 7. Payment (16 rows: 6 Credit_Card, 5 E_Wallet, 5 CGV_Giftcard)
--    Sum of payments for every booking equals Booking.total_amount (RB6).
-- ---------------------------------------------------------------------
INSERT INTO Payment (payment_id, booking_id, amount, payment_time, transaction_code, payment_status, payment_type) VALUES
( 1,  1, 125000.00, TIMESTAMP(@yr_date + INTERVAL 15 DAY,  '18:32:00'), 'TXN_SEED_0001', 'Success', 'CGV_Giftcard'),
( 2,  1, 200000.00, TIMESTAMP(@yr_date + INTERVAL 15 DAY,  '18:33:00'), 'TXN_SEED_0002', 'Success', 'Credit_Card'),
( 3,  2, 345000.00, TIMESTAMP(@yr_date + INTERVAL 22 DAY,  '19:17:00'), 'TXN_SEED_0003', 'Success', 'E_Wallet'),
( 4,  3, 292500.00, TIMESTAMP(@yr_date + INTERVAL 35 DAY,  '17:47:00'), 'TXN_SEED_0004', 'Success', 'Credit_Card'),
( 5,  4,  90000.00, TIMESTAMP(@yr_date + INTERVAL 48 DAY,  '19:52:00'), 'TXN_SEED_0005', 'Success', 'CGV_Giftcard'),
( 6,  4, 200000.00, TIMESTAMP(@yr_date + INTERVAL 48 DAY,  '19:53:00'), 'TXN_SEED_0006', 'Success', 'E_Wallet'),
( 7,  5, 465000.00, TIMESTAMP(@yr_date + INTERVAL 62 DAY,  '09:17:00'), 'TXN_SEED_0007', 'Success', 'Credit_Card'),
( 8,  6, 150000.00, TIMESTAMP(@yr_date + INTERVAL 75 DAY,  '12:02:00'), 'TXN_SEED_0008', 'Success', 'CGV_Giftcard'),
( 9,  6, 338750.00, TIMESTAMP(@yr_date + INTERVAL 75 DAY,  '12:03:00'), 'TXN_SEED_0009', 'Success', 'Credit_Card'),
(10,  7, 300000.00, TIMESTAMP(@yr_date + INTERVAL 88 DAY,  '15:22:00'), 'TXN_SEED_0010', 'Success', 'E_Wallet'),
(11,  8, 415000.00, TIMESTAMP(@yr_date + INTERVAL 100 DAY, '20:12:00'), 'TXN_SEED_0011', 'Success', 'CGV_Giftcard'),
(12,  9, 270000.00, TIMESTAMP(@yr_date + INTERVAL 115 DAY, '11:32:00'), 'TXN_SEED_0012', 'Success', 'CGV_Giftcard'),
(13,  9, 700000.00, TIMESTAMP(@yr_date + INTERVAL 115 DAY, '11:33:00'), 'TXN_SEED_0013', 'Success', 'Credit_Card'),
(14, 10, 520000.00, TIMESTAMP(@yr_date + INTERVAL 130 DAY, '13:02:00'), 'TXN_SEED_0014', 'Success', 'E_Wallet'),
(15, 11, 295000.00, TIMESTAMP(@yr_date + INTERVAL 145 DAY, '16:42:00'), 'TXN_SEED_0015', 'Success', 'Credit_Card'),
(16, 12, 200000.00, @last_yr_booking + INTERVAL 2 MINUTE,                'TXN_SEED_0016', 'Success', 'E_Wallet');

-- ---------------------------------------------------------------------
-- 8. Payment Subclasses (6 Credit_card_payment, 5 E_wallet_payment, 5 CGV_giftcard_payment)
-- ---------------------------------------------------------------------
INSERT INTO Credit_card_payment (payment_id, card_number, card_holder_name, bank_name) VALUES
( 2, '4532-XXXX-XXXX-1002', 'NGUYEN VAN AN',  'Vietcombank'),
( 4, '4532-XXXX-XXXX-1004', 'LE MINH CHAU',   'Techcombank'),
( 7, '5412-XXXX-XXXX-1007', 'PHAM QUOC DUNG', 'ACB'),
( 9, '4111-XXXX-XXXX-1009', 'HOANG THI EM',   'BIDV'),
(13, '4111-XXXX-XXXX-1013', 'HOANG THI EM',   'VPBank'),
(15, '5245-XXXX-XXXX-1015', 'VO THANH PHONG', 'Sacombank');

INSERT INTO E_wallet_payment (payment_id, wallet_provider, phone_number) VALUES
( 3, 'MoMo',      '0987000007'),
( 6, 'ZaloPay',   '0987000009'),
(10, 'VNPay',     '0987000011'),
(14, 'MoMo',      '0987000006'),
(16, 'ShopeePay', '0987000007');

INSERT INTO CGV_giftcard_payment (payment_id, cgv_giftcard_id, balance_used) VALUES
( 1, 'CGV-GC-10001', 125000.00),
( 5, 'CGV-GC-10002',  90000.00),
( 8, 'CGV-GC-10003', 150000.00),
(11, 'CGV-GC-10004', 415000.00),
(12, 'CGV-GC-10005', 270000.00);
