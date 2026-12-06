DELIMITER $$

-- =====================================================================
-- 1. TRIGGER RB3 (Mục 2.2.1): Ghế của vé phải thuộc đúng phòng của suất chiếu
--    DML tác động: INSERT, UPDATE trên bảng Ticket
-- =====================================================================
CREATE TRIGGER trg_ticket_check_room_ins
BEFORE INSERT ON Ticket
FOR EACH ROW
BEGIN
    DECLARE v_showtime_room_id INT;
    DECLARE v_seat_status VARCHAR(20);

    SELECT s.room_id INTO v_showtime_room_id
    FROM Booking b
    JOIN Showtime s ON b.showtime_id = s.showtime_id
    WHERE b.booking_id = NEW.booking_id;

    IF v_showtime_room_id IS NULL THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Booking violation: No showtime found for the given booking_id.';
    END IF;

    IF NEW.room_id <> v_showtime_room_id THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Seat violation: The selected seat does not belong to this showtime room.';
    END IF;

    -- Kiểm tra ghế vật lý có đang khả dụng hay không
    SELECT status INTO v_seat_status
    FROM Seat
    WHERE room_id = NEW.room_id
      AND seat_row = NEW.seat_row
      AND seat_number = NEW.seat_number;

    IF v_seat_status = 'Unavailable' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Seat violation: The selected seat is currently unavailable.';
    END IF;
END$$

CREATE TRIGGER trg_ticket_check_room_upd
BEFORE UPDATE ON Ticket
FOR EACH ROW
BEGIN
    DECLARE v_showtime_room_id INT;
    DECLARE v_seat_status VARCHAR(20);

    IF NEW.booking_id <> OLD.booking_id OR NEW.room_id <> OLD.room_id THEN
        SELECT s.room_id INTO v_showtime_room_id
        FROM Booking b
        JOIN Showtime s ON b.showtime_id = s.showtime_id
        WHERE b.booking_id = NEW.booking_id;

        IF NEW.room_id <> v_showtime_room_id THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Seat violation: The updated seat does not belong to this showtime room.';
        END IF;
    END IF;

    IF NEW.room_id <> OLD.room_id
       OR NEW.seat_row <> OLD.seat_row
       OR NEW.seat_number <> OLD.seat_number THEN
        SELECT status INTO v_seat_status
        FROM Seat
        WHERE room_id = NEW.room_id
          AND seat_row = NEW.seat_row
          AND seat_number = NEW.seat_number;

        IF v_seat_status = 'Unavailable' THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Seat violation: The updated seat is currently unavailable.';
        END IF;
    END IF;
END$$


-- =====================================================================
-- 2. TRIGGER RB4 (Mục 2.2.1): Một ghế trong 1 suất chiếu tối đa 1 vé chưa hủy
--    DML tác động: INSERT, UPDATE trên bảng Ticket
-- =====================================================================
CREATE TRIGGER trg_ticket_no_double_sale_ins
BEFORE INSERT ON Ticket
FOR EACH ROW
BEGIN
    DECLARE v_showtime_id INT;
    DECLARE v_conflict_count INT DEFAULT 0;

    IF NEW.status <> 'Cancelled' THEN
        SELECT showtime_id INTO v_showtime_id
        FROM Booking
        WHERE booking_id = NEW.booking_id;

        SELECT COUNT(*) INTO v_conflict_count
        FROM Ticket t
        JOIN Booking b ON t.booking_id = b.booking_id
        WHERE b.showtime_id = v_showtime_id
          AND t.room_id = NEW.room_id
          AND t.seat_row = NEW.seat_row
          AND t.seat_number = NEW.seat_number
          AND t.status <> 'Cancelled';

        IF v_conflict_count > 0 THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Seat violation: This seat is already booked by another active ticket in this showtime.';
        END IF;
    END IF;
END$$

CREATE TRIGGER trg_ticket_no_double_sale_upd
BEFORE UPDATE ON Ticket
FOR EACH ROW
BEGIN
    DECLARE v_showtime_id INT;
    DECLARE v_conflict_count INT DEFAULT 0;

    IF NEW.status <> 'Cancelled' THEN
        SELECT showtime_id INTO v_showtime_id
        FROM Booking
        WHERE booking_id = NEW.booking_id;

        SELECT COUNT(*) INTO v_conflict_count
        FROM Ticket t
        JOIN Booking b ON t.booking_id = b.booking_id
        WHERE b.showtime_id = v_showtime_id
          AND t.room_id = NEW.room_id
          AND t.seat_row = NEW.seat_row
          AND t.seat_number = NEW.seat_number
          AND t.status <> 'Cancelled'
          AND t.ticket_id <> OLD.ticket_id;

        IF v_conflict_count > 0 THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Seat violation: Cannot update because this seat already has an active ticket in this showtime.';
        END IF;
    END IF;
END$$

CREATE TRIGGER trg_booking_check_showtime_upd
BEFORE UPDATE ON Booking
FOR EACH ROW
BEGIN
    DECLARE v_ticket_count INT DEFAULT 0;

    IF NEW.showtime_id <> OLD.showtime_id THEN
        SELECT COUNT(*) INTO v_ticket_count
        FROM Ticket
        WHERE booking_id = OLD.booking_id;

        IF v_ticket_count > 0 THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Booking violation: Cannot change showtime_id of a booking that already has tickets.';
        END IF;
    END IF;
END$$
-- =====================================================================
-- 3. TRIGGER RB7 (Mục 2.2.1): Điều kiện áp dụng Voucher trên Booking
--    (Voucher trong hạn sử dụng, thuộc đúng khách hàng nếu đã gán chủ,
--     và giá trị đơn trước giảm >= min_order_value)
--    DML tác động: INSERT, UPDATE trên bảng Booking
-- =====================================================================
CREATE TRIGGER trg_booking_check_voucher_ins
BEFORE INSERT ON Booking
FOR EACH ROW
BEGIN
    DECLARE v_valid_from DATETIME;
    DECLARE v_valid_to DATETIME;
    DECLARE v_owner_id VARCHAR(20);

    IF NEW.voucher_code IS NOT NULL THEN
        SELECT valid_from, valid_to, account_id
        INTO v_valid_from, v_valid_to, v_owner_id
        FROM Voucher
        WHERE voucher_code = NEW.voucher_code;

        IF v_owner_id IS NOT NULL AND v_owner_id <> NEW.account_id THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Voucher violation: This voucher belongs to another customer account.';
        END IF;

        IF NEW.booking_datetime < v_valid_from OR NEW.booking_datetime > v_valid_to THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Voucher violation: This voucher is not yet active or has expired.';
        END IF;
    END IF;
END$$

CREATE TRIGGER trg_booking_check_voucher_upd
BEFORE UPDATE ON Booking
FOR EACH ROW
BEGIN
    DECLARE v_valid_from DATETIME;
    DECLARE v_valid_to DATETIME;
    DECLARE v_min_order DECIMAL(12, 2);
    DECLARE v_owner_id VARCHAR(20);
    DECLARE v_base_amount DECIMAL(12, 2);

    IF NEW.voucher_code IS NOT NULL AND (OLD.voucher_code IS NULL OR NEW.voucher_code <> OLD.voucher_code) THEN
        SELECT valid_from, valid_to, min_order_value, account_id
        INTO v_valid_from, v_valid_to, v_min_order, v_owner_id
        FROM Voucher
        WHERE voucher_code = NEW.voucher_code;

        IF v_owner_id IS NOT NULL AND v_owner_id <> NEW.account_id THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Voucher violation: This voucher belongs to another customer account.';
        END IF;

        IF NEW.booking_datetime < v_valid_from OR NEW.booking_datetime > v_valid_to THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Voucher violation: This voucher is outside its valid date range.';
        END IF;

        -- Tính giá trị gốc trước giảm giá (vé chưa hủy + combo)
        SELECT COALESCE(SUM(price), 0) INTO v_base_amount
        FROM Ticket
        WHERE booking_id = NEW.booking_id AND status <> 'Cancelled';

        SELECT v_base_amount + COALESCE(SUM(subtotal), 0) INTO v_base_amount
        FROM Combo_item_line
        WHERE booking_id = NEW.booking_id;

        IF v_base_amount < v_min_order THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Voucher violation: Booking total does not meet the voucher minimum requirement.';
        END IF;
    END IF;
END$$


-- =====================================================================
-- 4. TRIGGER DẪN XUẤT RB5 (Mục 2.2.2): Tự động tính Booking.total_amount
--    total_amount = Tổng giá vé (chưa hủy) + Tổng subtotal combo - Giảm giá voucher
--    DML tác động: INSERT/UPDATE/DELETE trên Ticket & Combo_item_line,
--                  và BEFORE UPDATE voucher_code trên Booking
-- =====================================================================

-- Hàm phụ nội bộ tính lại total_amount cho 1 booking_id
CREATE PROCEDURE sp_recalc_booking_total(IN p_booking_id INT)
BEGIN
    DECLARE v_ticket_total DECIMAL(12, 2) DEFAULT 0.00;
    DECLARE v_combo_total DECIMAL(12, 2) DEFAULT 0.00;
    DECLARE v_base_total DECIMAL(12, 2) DEFAULT 0.00;
    DECLARE v_voucher_code VARCHAR(30);
    DECLARE v_disc_amt DECIMAL(12, 2);
    DECLARE v_disc_pct DECIMAL(5, 2);
    DECLARE v_min_order DECIMAL(12, 2) DEFAULT 0.00;
    DECLARE v_discount DECIMAL(12, 2) DEFAULT 0.00;
    DECLARE v_final_total DECIMAL(12, 2) DEFAULT 0.00;

    SELECT COALESCE(SUM(price), 0.00) INTO v_ticket_total
    FROM Ticket
    WHERE booking_id = p_booking_id AND status <> 'Cancelled';

    SELECT COALESCE(SUM(subtotal), 0.00) INTO v_combo_total
    FROM Combo_item_line
    WHERE booking_id = p_booking_id;

    SET v_base_total = v_ticket_total + v_combo_total;

    SELECT voucher_code INTO v_voucher_code
    FROM Booking
    WHERE booking_id = p_booking_id;

    IF v_voucher_code IS NOT NULL THEN
        SELECT discount_amount, discount_percentage, min_order_value
        INTO v_disc_amt, v_disc_pct, v_min_order
        FROM Voucher
        WHERE voucher_code = v_voucher_code;

        IF v_base_total < v_min_order THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Voucher violation: Updated booking total no longer meets the voucher minimum requirement.';
        END IF;

        IF v_disc_amt IS NOT NULL THEN
            SET v_discount = v_disc_amt;
        ELSEIF v_disc_pct IS NOT NULL THEN
            SET v_discount = ROUND(v_base_total * v_disc_pct / 100.0, 2);
        END IF;
    END IF;

    SET v_final_total = GREATEST(v_base_total - v_discount, 0.00);

    UPDATE Booking
    SET total_amount = v_final_total
    WHERE booking_id = p_booking_id;
END$$

-- Các trigger trên Ticket gọi tính lại total_amount
CREATE TRIGGER trg_ticket_after_ins
AFTER INSERT ON Ticket
FOR EACH ROW
BEGIN
    CALL sp_recalc_booking_total(NEW.booking_id);
END$$

CREATE TRIGGER trg_ticket_after_upd
AFTER UPDATE ON Ticket
FOR EACH ROW
BEGIN
    CALL sp_recalc_booking_total(NEW.booking_id);
    IF OLD.booking_id <> NEW.booking_id THEN
        CALL sp_recalc_booking_total(OLD.booking_id);
    END IF;
END$$

CREATE TRIGGER trg_ticket_after_del
AFTER DELETE ON Ticket
FOR EACH ROW
BEGIN
    CALL sp_recalc_booking_total(OLD.booking_id);
END$$

-- Các trigger trên Combo_item_line gọi tính lại total_amount
CREATE TRIGGER trg_comboline_after_ins
AFTER INSERT ON Combo_item_line
FOR EACH ROW
BEGIN
    CALL sp_recalc_booking_total(NEW.booking_id);
END$$

CREATE TRIGGER trg_comboline_after_upd
AFTER UPDATE ON Combo_item_line
FOR EACH ROW
BEGIN
    CALL sp_recalc_booking_total(NEW.booking_id);
END$$

CREATE TRIGGER trg_comboline_after_del
AFTER DELETE ON Combo_item_line
FOR EACH ROW
BEGIN
    CALL sp_recalc_booking_total(OLD.booking_id);
END$$

-- Khi đổi hoặc gỡ voucher trực tiếp trên Booking -> cập nhật lại total_amount ngay trong BEFORE UPDATE
CREATE TRIGGER trg_booking_recalc_on_voucher_upd
BEFORE UPDATE ON Booking
FOR EACH ROW
BEGIN
    DECLARE v_ticket_total DECIMAL(12, 2) DEFAULT 0.00;
    DECLARE v_combo_total DECIMAL(12, 2) DEFAULT 0.00;
    DECLARE v_base_total DECIMAL(12, 2) DEFAULT 0.00;
    DECLARE v_disc_amt DECIMAL(12, 2);
    DECLARE v_disc_pct DECIMAL(5, 2);
    DECLARE v_discount DECIMAL(12, 2) DEFAULT 0.00;

    IF NOT (OLD.voucher_code <=> NEW.voucher_code) THEN
        SELECT COALESCE(SUM(price), 0.00) INTO v_ticket_total
        FROM Ticket
        WHERE booking_id = NEW.booking_id AND status <> 'Cancelled';

        SELECT COALESCE(SUM(subtotal), 0.00) INTO v_combo_total
        FROM Combo_item_line
        WHERE booking_id = NEW.booking_id;

        SET v_base_total = v_ticket_total + v_combo_total;

        IF NEW.voucher_code IS NOT NULL THEN
            SELECT discount_amount, discount_percentage
            INTO v_disc_amt, v_disc_pct
            FROM Voucher
            WHERE voucher_code = NEW.voucher_code;

            IF v_disc_amt IS NOT NULL THEN
                SET v_discount = v_disc_amt;
            ELSEIF v_disc_pct IS NOT NULL THEN
                SET v_discount = ROUND(v_base_total * v_disc_pct / 100.0, 2);
            END IF;
        END IF;

        SET NEW.total_amount = GREATEST(v_base_total - v_discount, 0.00);
    END IF;
END$$


-- =====================================================================
-- 5. TRIGGER & THỦ TỤC KIỂM TRA RB6: Tổng payment khớp Booking.total_amount
--    - Phân biệt khoản thanh toán (Success) và khoản hoàn tiền (Refunded)
--    - Cho phép ghi nhận giao dịch Refunded khi hủy vé/combo miễn không hoàn
--      vượt quá số tiền đã thanh toán thành công
-- =====================================================================
CREATE TRIGGER trg_payment_check_not_exceed_ins
BEFORE INSERT ON Payment
FOR EACH ROW
BEGIN
    DECLARE v_booking_total DECIMAL(12, 2);
    DECLARE v_net_paid DECIMAL(12, 2);
    DECLARE v_success_paid DECIMAL(12, 2);
    DECLARE v_delta DECIMAL(12, 2);

    SELECT total_amount INTO v_booking_total
    FROM Booking
    WHERE booking_id = NEW.booking_id;

    SELECT
        COALESCE(SUM(CASE WHEN payment_status = 'Refunded' THEN -amount ELSE amount END), 0.00),
        COALESCE(SUM(CASE WHEN payment_status = 'Success' THEN amount ELSE 0.00 END), 0.00)
    INTO v_net_paid, v_success_paid
    FROM Payment
    WHERE booking_id = NEW.booking_id;

    IF NEW.payment_status = 'Refunded' THEN
        IF NEW.amount <= 0 OR NEW.amount > v_success_paid OR (v_net_paid - NEW.amount) < 0 THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Payment violation: Refund amount exceeds total successful payments or remaining net paid.';
        END IF;
        SET v_delta = -NEW.amount;
    ELSE
        SET v_delta = NEW.amount;
    END IF;

    IF (v_net_paid + v_delta) > v_booking_total THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Payment violation: Total payment amount exceeds the booking total.';
    END IF;
END$$

CREATE TRIGGER trg_payment_check_not_exceed_upd
BEFORE UPDATE ON Payment
FOR EACH ROW
BEGIN
    DECLARE v_booking_total DECIMAL(12, 2);
    DECLARE v_net_paid_other DECIMAL(12, 2);
    DECLARE v_success_paid_other DECIMAL(12, 2);
    DECLARE v_delta DECIMAL(12, 2);

    IF OLD.payment_status = 'Success' AND NEW.payment_status = 'Refunded' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Payment violation: Refunds must be recorded as a new Refunded row rather than updating a Success payment.';
    END IF;

    SELECT total_amount INTO v_booking_total
    FROM Booking
    WHERE booking_id = NEW.booking_id;

    SELECT
        COALESCE(SUM(CASE WHEN payment_status = 'Refunded' THEN -amount ELSE amount END), 0.00),
        COALESCE(SUM(CASE WHEN payment_status = 'Success' THEN amount ELSE 0.00 END), 0.00)
    INTO v_net_paid_other, v_success_paid_other
    FROM Payment
    WHERE booking_id = NEW.booking_id
      AND payment_id <> OLD.payment_id;

    IF NEW.payment_status = 'Refunded' THEN
        IF NEW.amount <= 0 OR NEW.amount > v_success_paid_other OR (v_net_paid_other - NEW.amount) < 0 THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Payment violation: Refund amount exceeds total successful payments or remaining net paid.';
        END IF;
        SET v_delta = -NEW.amount;
    ELSE
        SET v_delta = NEW.amount;
    END IF;

    IF (v_net_paid_other + v_delta) > v_booking_total THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Payment violation: Updated total payment amount exceeds the booking total.';
    END IF;
END$$

CREATE PROCEDURE sp_verify_booking_payment(IN p_booking_id INT)
BEGIN
    DECLARE v_booking_total DECIMAL(12, 2);
    DECLARE v_paid_total DECIMAL(12, 2);

    SELECT total_amount INTO v_booking_total
    FROM Booking
    WHERE booking_id = p_booking_id;

    SELECT COALESCE(SUM(CASE WHEN payment_status = 'Refunded' THEN -amount ELSE amount END), 0.00)
    INTO v_paid_total
    FROM Payment
    WHERE booking_id = p_booking_id;

    IF v_paid_total <> v_booking_total THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Payment violation: Total payments do not match the booking total.';
    END IF;
END$$

DELIMITER ;
