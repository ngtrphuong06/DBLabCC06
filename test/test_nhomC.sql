-- =====================================================================
-- PHẦN 3: SCRIPT TEST & DEMO CÁC TRIGGER NHÓM C (RB3, RB4, RB5, RB6, RB7)
-- Lưu ý: Chạy sau khi đã nạp đầy đủ run_all.sql (dữ liệu Nhóm A, B, C).
-- Script chạy trong transaction và ROLLBACK ở cuối để giữ nguyên dữ liệu mẫu.
-- Chạy với --force để đi qua các ca EXPECT ERROR:
--   cmd /c "mysql -u root -p --default-character-set=utf8mb4 --force --table cgv_booking_system < test\test_nhomC.sql"
-- =====================================================================

START TRANSACTION;

SET @yr_start = TIMESTAMP(MAKEDATE(YEAR(CURDATE()), 1), '00:00:00');
SET @yr_end   = TIMESTAMP(MAKEDATE(YEAR(CURDATE()) + 1, 1) - INTERVAL 1 DAY, '23:59:59');
SET @exp_from = TIMESTAMP(MAKEDATE(YEAR(CURDATE()) - 2, 1), '00:00:00');
SET @exp_to   = TIMESTAMP(MAKEDATE(YEAR(CURDATE()) - 2, 180), '23:59:59');
SET @bk_time  = TIMESTAMP(MAKEDATE(YEAR(CURDATE()), 1) + INTERVAL 20 DAY, '10:00:00');

-- 1. Chuẩn bị Voucher và Combo test (không trùng mã/ID với seed)
INSERT INTO Voucher (voucher_code, discount_amount, discount_percentage, min_order_value, valid_from, valid_to, account_id)
VALUES
('TEST_50K',   50000.00, NULL,  200000.00, @yr_start, @yr_end, 'AC0006'),
('TEST_10PCT', NULL,     10.00, 150000.00, @yr_start, @yr_end, NULL),
('TEST_EXP20', 20000.00, NULL,  100000.00, @exp_from, @exp_to, 'AC0006');

INSERT INTO Combo_item (combo_id, name, description, status, price)
VALUES
(101, 'Test My Combo',     '1 Bắp lớn + 1 Nước siêu lớn', 'Available',  95000.00),
(102, 'Test Couple Combo', '1 Bắp lớn + 2 Nước siêu lớn', 'Available', 125000.00);

-- ---------------------------------------------------------------------
-- TEST CASE 1 (HỢP LỆ - RB3, RB4, RB5, RB6, RB7):
-- Showtime 1 thuộc room_id = 2 (IMAX). Chọn ghế A1, A2 (chưa đặt, Available).
-- Đặt 2 vé (200k) + 1 Combo 101 (95k) = 295k -> Áp mã TEST_50K -> Còn 245k.
-- Thanh toán tách 2 nguồn: 100k Giftcard + 145k E-Wallet = 245k.
-- ---------------------------------------------------------------------
INSERT INTO Booking (booking_id, booking_datetime, account_id, showtime_id, voucher_code)
VALUES (1001, @bk_time, 'AC0006', 1, NULL);

INSERT INTO Ticket (ticket_id, price, qr_code, status, booking_id, room_id, seat_row, seat_number)
VALUES
(5001, 100000.00, 'QR_TEST_5001', 'Valid', 1001, 2, 'A', 1),
(5002, 100000.00, 'QR_TEST_5002', 'Valid', 1001, 2, 'A', 2);

INSERT INTO Combo_item_line (booking_id, combo_id, quantity, unit_price)
VALUES (1001, 101, 1, 95000.00);

UPDATE Booking SET voucher_code = 'TEST_50K' WHERE booking_id = 1001;

SELECT 'TC1 OK: Booking 1001 total_amount must be 245000.00' AS test_case;
SELECT booking_id, total_amount, voucher_code FROM Booking WHERE booking_id = 1001;

INSERT INTO Payment (payment_id, booking_id, amount, transaction_code, payment_status, payment_type)
VALUES
(9001, 1001, 100000.00, 'TXN_TEST_GC_9001', 'Success', 'CGV_Giftcard'),
(9002, 1001, 145000.00, 'TXN_TEST_EW_9002', 'Success', 'E_Wallet');

INSERT INTO CGV_giftcard_payment VALUES (9001, 'GC_888999', 100000.00);
INSERT INTO E_wallet_payment VALUES (9002, 'MoMo', '0909123456');

CALL sp_verify_booking_payment(1001);

-- ---------------------------------------------------------------------
-- TEST CASE 2 (VI PHẠM RB3): Chọn ghế ở room_id = 1 cho suất chiếu 1 ở room_id = 2
-- Kỳ vọng: Lỗi RB3
-- ---------------------------------------------------------------------
SELECT 'TC2 EXPECT ERROR 1644 (RB3): wrong room seat' AS test_case;
INSERT INTO Ticket (price, qr_code, status, booking_id, room_id, seat_row, seat_number)
VALUES (100000.00, 'QR_ERR_RB3', 'Valid', 1001, 1, 'B', 1);

-- ---------------------------------------------------------------------
-- TEST CASE 3 (VI PHẠM RB4): Đặt trùng ghế (2, 'A', 1) ở suất chiếu 1 khi vé 5001 chưa hủy
-- Kỳ vọng: Lỗi RB4
-- ---------------------------------------------------------------------
INSERT INTO Booking (booking_id, booking_datetime, account_id, showtime_id, voucher_code)
VALUES (1002, @bk_time + INTERVAL 5 MINUTE, 'AC0007', 1, NULL);

SELECT 'TC3 EXPECT ERROR 1644 (RB4): double sale of seat (2, A, 1)' AS test_case;
INSERT INTO Ticket (price, qr_code, status, booking_id, room_id, seat_row, seat_number)
VALUES (100000.00, 'QR_ERR_RB4', 'Valid', 1002, 2, 'A', 1);

-- ---------------------------------------------------------------------
-- TEST CASE 4 (VI PHẠM RB7): Áp voucher đã hết hạn TEST_EXP20
-- Kỳ vọng: Lỗi RB7
-- ---------------------------------------------------------------------
SELECT 'TC4 EXPECT ERROR 1644 (RB7): expired voucher' AS test_case;
INSERT INTO Booking (booking_id, booking_datetime, account_id, showtime_id, voucher_code)
VALUES (1003, @bk_time + INTERVAL 10 MINUTE, 'AC0006', 1, 'TEST_EXP20');

-- ---------------------------------------------------------------------
-- TEST CASE 5 (VI PHẠM RB6): Thanh toán vượt quá total_amount của Booking
-- Kỳ vọng: Lỗi RB6
-- ---------------------------------------------------------------------
SELECT 'TC5 EXPECT ERROR 1644 (RB6): payment exceeds total_amount' AS test_case;
INSERT INTO Payment (booking_id, amount, transaction_code, payment_status, payment_type)
VALUES (1001, 10000.00, 'TXN_ERR_RB6', 'Success', 'E_Wallet');

ROLLBACK;

SELECT 'test_nhomC done (rolled back cleanly).' AS test_case;
