-- =====================================================================
-- PHẦN 3: SCRIPT TEST & DEMO CÁC TRIGGER NHÓM C (RB3, RB4, RB5, RB6, RB7)
-- Lưu ý: Chạy sau khi đã nạp dữ liệu mẫu của Nhóm A (Customer) và Nhóm B (Showtime, Seat)
-- =====================================================================

-- 1. Chuẩn bị Voucher và Combo mẫu
INSERT INTO Voucher (voucher_code, discount_amount, discount_percentage, min_order_value, valid_from, valid_to, account_id)
VALUES
('CGV50K', 50000.00, NULL, 200000.00, '2026-01-01 00:00:00', '2026-12-31 23:59:59', 'CUST001'),
('CGV10PCT', NULL, 10.00, 150000.00, '2026-01-01 00:00:00', '2026-12-31 23:59:59', NULL),
('EXPIRED20', 20000.00, NULL, 100000.00, '2025-01-01 00:00:00', '2025-12-31 23:59:59', 'CUST001');

INSERT INTO Combo_item (combo_id, name, description, status, price)
VALUES
(1, 'My Combo', '1 Bắp lớn + 1 Nước siêu lớn', 'Available', 95000.00),
(2, 'CGV Couple Combo', '1 Bắp lớn + 2 Nước siêu lớn', 'Available', 125000.00);

-- ---------------------------------------------------------------------
-- TEST CASE 1 (HỢP LỆ - RB3, RB4, RB5, RB6, RB7):
-- Đặt 2 vé (200k) + 1 My Combo (95k) = 295k -> Áp mã CGV50K -> Còn 245k
-- Thanh toán tách 2 nguồn: 100k Giftcard + 145k E-Wallet = 245k
-- ---------------------------------------------------------------------
INSERT INTO Booking (booking_id, booking_datetime, account_id, showtime_id, voucher_code)
VALUES (1001, '2026-11-22 10:00:00', 'CUST001', 1, NULL);

-- Thêm 2 vé cùng phòng với Showtime 1 (giả sử Showtime 1 chiếu ở room_id = 1)
INSERT INTO Ticket (ticket_id, price, qr_code, status, booking_id, room_id, seat_row, seat_number)
VALUES
(5001, 100000.00, 'QR_5001', 'Valid', 1001, 1, 'A', 1),
(5002, 100000.00, 'QR_5002', 'Valid', 1001, 1, 'A', 2);

-- Thêm 1 Combo (subtotal tự động = 95,000)
INSERT INTO Combo_item_line (booking_id, combo_id, quantity, unit_price)
VALUES (1001, 1, 1, 95000.00);

-- Áp voucher CGV50K (tổng gốc 295,000 >= 200,000 -> hợp lệ)
UPDATE Booking SET voucher_code = 'CGV50K' WHERE booking_id = 1001;

-- Kiểm tra RB5: total_amount phải tự động bằng 245,000.00
SELECT booking_id, total_amount, voucher_code FROM Booking WHERE booking_id = 1001;

-- Thanh toán tách 2 phần (100,000 + 145,000 = 245,000)
INSERT INTO Payment (payment_id, booking_id, amount, transaction_code, payment_status, payment_type)
VALUES
(9001, 1001, 100000.00, 'TXN_GC_9001', 'Success', 'CGV_Giftcard'),
(9002, 1001, 145000.00, 'TXN_EW_9002', 'Success', 'E_Wallet');

INSERT INTO CGV_giftcard_payment VALUES (9001, 'GC_888999', 100000.00);
INSERT INTO E_wallet_payment VALUES (9002, 'MoMo', '0909123456');

-- Kiểm tra RB6 khớp hoàn toàn:
CALL sp_verify_booking_payment(1001);

-- ---------------------------------------------------------------------
-- TEST CASE 2 (VI PHẠM RB3): Chọn ghế ở room_id = 2 cho suất chiếu ở room_id = 1
-- Kỳ vọng: Bị chặn với thông báo "Lỗi RB3: Ghế được chọn không thuộc phòng chiếu..."
-- ---------------------------------------------------------------------
INSERT INTO Ticket (price, qr_code, status, booking_id, room_id, seat_row, seat_number)
VALUES (100000.00, 'QR_ERR_RB3', 'Valid', 1001, 2, 'A', 1);

-- ---------------------------------------------------------------------
-- TEST CASE 3 (VI PHẠM RB4): Đặt trùng ghế A1 ở suất chiếu 1 khi vé 5001 chưa hủy
-- Kỳ vọng: Bị chặn với thông báo "Lỗi RB4: Ghế này đã được đặt bởi một vé hợp lệ khác..."
-- ---------------------------------------------------------------------
INSERT INTO Booking (booking_id, booking_datetime, account_id, showtime_id, voucher_code)
VALUES (1002, '2026-11-22 10:05:00', 'CUST002', 1, NULL);

INSERT INTO Ticket (price, qr_code, status, booking_id, room_id, seat_row, seat_number)
VALUES (100000.00, 'QR_ERR_RB4', 'Valid', 1002, 1, 'A', 1);

-- ---------------------------------------------------------------------
-- TEST CASE 4 (VI PHẠM RB7): Áp voucher đã hết hạn EXPIRED20
-- Kỳ vọng: Bị chặn với thông báo "Lỗi RB7: Voucher chưa đến hạn sử dụng hoặc đã hết hạn."
-- ---------------------------------------------------------------------
INSERT INTO Booking (booking_id, booking_datetime, account_id, showtime_id, voucher_code)
VALUES (1003, '2026-11-22 10:10:00', 'CUST001', 1, 'EXPIRED20');

-- ---------------------------------------------------------------------
-- TEST CASE 5 (VI PHẠM RB6): Thanh toán vượt quá total_amount của Booking
-- Kỳ vọng: Bị chặn với thông báo "Lỗi RB6: Tổng số tiền thanh toán vượt quá tổng tiền của Booking."
-- ---------------------------------------------------------------------
INSERT INTO Payment (booking_id, amount, transaction_code, payment_status, payment_type)
VALUES (1001, 10000.00, 'TXN_ERR_RB6', 'Success', 'E_Wallet');
