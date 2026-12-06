DELIMITER $$

-- =====================================================================
-- 1. VOUCHER: Thêm / Sửa / Xóa
-- =====================================================================
CREATE PROCEDURE sp_insert_voucher(
    IN p_voucher_code        VARCHAR(30),
    IN p_discount_amount     DECIMAL(12, 2),
    IN p_discount_percentage DECIMAL(5, 2),
    IN p_min_order_value     DECIMAL(12, 2),
    IN p_valid_from          DATETIME,
    IN p_valid_to            DATETIME,
    IN p_account_id          VARCHAR(20)
)
BEGIN
    IF p_voucher_code IS NULL OR TRIM(p_voucher_code) = '' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid input: voucher code cannot be empty.';
    END IF;

    IF p_valid_from > p_valid_to THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid input: voucher start date must be on or before end date.';
    END IF;

    INSERT INTO Voucher (
        voucher_code, discount_amount, discount_percentage,
        min_order_value, valid_from, valid_to, account_id
    )
    VALUES (
        UPPER(TRIM(p_voucher_code)), p_discount_amount, p_discount_percentage,
        COALESCE(p_min_order_value, 0), p_valid_from, p_valid_to,
        NULLIF(TRIM(p_account_id), '')
    );
END$$

CREATE PROCEDURE sp_update_voucher(
    IN p_voucher_code        VARCHAR(30),
    IN p_discount_amount     DECIMAL(12, 2),
    IN p_discount_percentage DECIMAL(5, 2),
    IN p_min_order_value     DECIMAL(12, 2),
    IN p_valid_from          DATETIME,
    IN p_valid_to            DATETIME,
    IN p_account_id          VARCHAR(20)
)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM Voucher WHERE voucher_code = p_voucher_code) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Voucher not found: no voucher has the given code.';
    END IF;

    IF EXISTS (SELECT 1 FROM Booking WHERE voucher_code = p_voucher_code) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Voucher violation: cannot edit a voucher already used in a booking.';
    END IF;

    UPDATE Voucher
    SET discount_amount     = p_discount_amount,
        discount_percentage = p_discount_percentage,
        min_order_value     = COALESCE(p_min_order_value, 0),
        valid_from          = p_valid_from,
        valid_to            = p_valid_to,
        account_id          = NULLIF(TRIM(p_account_id), '')
    WHERE voucher_code = p_voucher_code;
END$$

CREATE PROCEDURE sp_delete_voucher(IN p_voucher_code VARCHAR(30))
BEGIN
    IF NOT EXISTS (SELECT 1 FROM Voucher WHERE voucher_code = p_voucher_code) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Voucher not found: no voucher has the given code.';
    END IF;

    IF EXISTS (SELECT 1 FROM Booking WHERE voucher_code = p_voucher_code) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Voucher violation: cannot delete a voucher already applied to a booking.';
    END IF;

    DELETE FROM Voucher WHERE voucher_code = p_voucher_code;
END$$

-- =====================================================================
-- 2. COMBO_ITEM: Thêm / Sửa / Xóa
-- =====================================================================
CREATE PROCEDURE sp_insert_combo(
    IN p_name        VARCHAR(100),
    IN p_description TEXT,
    IN p_image_url   VARCHAR(255),
    IN p_status      VARCHAR(20),
    IN p_price       DECIMAL(12, 2)
)
BEGIN
    IF p_name IS NULL OR TRIM(p_name) = '' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid input: combo name cannot be empty.';
    END IF;

    IF p_price IS NULL OR p_price < 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid input: combo price must be greater than or equal to 0.';
    END IF;

    INSERT INTO Combo_item (name, description, image_url, status, price)
    VALUES (TRIM(p_name), p_description, NULLIF(TRIM(p_image_url), ''), COALESCE(p_status, 'Available'), p_price);
END$$

CREATE PROCEDURE sp_update_combo(
    IN p_combo_id    INT,
    IN p_name        VARCHAR(100),
    IN p_description TEXT,
    IN p_image_url   VARCHAR(255),
    IN p_status      VARCHAR(20),
    IN p_price       DECIMAL(12, 2)
)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM Combo_item WHERE combo_id = p_combo_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Combo not found: no combo has the given ID.';
    END IF;

    IF p_price IS NULL OR p_price < 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid input: combo price must be greater than or equal to 0.';
    END IF;

    UPDATE Combo_item
    SET name        = TRIM(p_name),
        description = p_description,
        image_url   = NULLIF(TRIM(p_image_url), ''),
        status      = p_status,
        price       = p_price
    WHERE combo_id = p_combo_id;
END$$

CREATE PROCEDURE sp_delete_combo(IN p_combo_id INT)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM Combo_item WHERE combo_id = p_combo_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Combo not found: no combo has the given ID.';
    END IF;

    IF EXISTS (SELECT 1 FROM Combo_item_line WHERE combo_id = p_combo_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Combo violation: combo is in existing orders; set status to Unavailable instead of deleting.';
    END IF;

    DELETE FROM Combo_item WHERE combo_id = p_combo_id;
END$$

-- =====================================================================
-- 3. BOOKING + TICKET + COMBO_ITEM_LINE: Tạo đơn, Thêm vé/combo, Áp voucher, Hủy vé
-- =====================================================================
CREATE PROCEDURE sp_create_booking(
    IN  p_account_id       VARCHAR(20),
    IN  p_showtime_id      INT,
    IN  p_booking_datetime DATETIME,
    OUT p_booking_id       INT
)
BEGIN
    DECLARE v_start_time DATETIME;
    DECLARE v_book_time  DATETIME;

    IF NOT EXISTS (SELECT 1 FROM Customer WHERE account_id = p_account_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Customer not found: no customer has the given ID.';
    END IF;

    SET v_start_time = (SELECT start_time FROM Showtime WHERE showtime_id = p_showtime_id LIMIT 1);

    IF v_start_time IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Showtime not found: no showtime has the given ID.';
    END IF;

    SET v_book_time = COALESCE(p_booking_datetime, NOW());

    IF v_start_time <= v_book_time THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Booking violation: cannot book a showtime that has already started.';
    END IF;

    INSERT INTO Booking (booking_datetime, total_amount, account_id, showtime_id, voucher_code)
    VALUES (v_book_time, 0.00, p_account_id, p_showtime_id, NULL);

    SET p_booking_id = LAST_INSERT_ID();
END$$

CREATE PROCEDURE sp_add_booking_ticket(
    IN p_booking_id  INT,
    IN p_room_id     INT,
    IN p_seat_row    VARCHAR(5),
    IN p_seat_number INT,
    IN p_price       DECIMAL(12, 2)
)
BEGIN
    DECLARE v_qr VARCHAR(100);
    SET v_qr = CONCAT('QR_', p_booking_id, '_', p_room_id, '_', p_seat_row, p_seat_number, '_', UNIX_TIMESTAMP());

    -- Trigger RB3 (đúng phòng, ghế Available), RB4 (không trùng ghế), RB5 (tính lại total_amount) sẽ chạy tự động
    INSERT INTO Ticket (price, qr_code, status, booking_id, room_id, seat_row, seat_number)
    VALUES (p_price, v_qr, 'Valid', p_booking_id, p_room_id, UPPER(TRIM(p_seat_row)), p_seat_number);
END$$

CREATE PROCEDURE sp_add_booking_combo(
    IN p_booking_id INT,
    IN p_combo_id   INT,
    IN p_quantity   INT
)
BEGIN
    DECLARE v_price  DECIMAL(12, 2);
    DECLARE v_status VARCHAR(20);

    SELECT price, status INTO v_price, v_status
    FROM Combo_item
    WHERE combo_id = p_combo_id;

    IF v_price IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Combo not found: no combo has the given ID.';
    END IF;

    IF v_status <> 'Available' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Combo violation: this combo is currently unavailable.';
    END IF;

    INSERT INTO Combo_item_line (booking_id, combo_id, quantity, unit_price)
    VALUES (p_booking_id, p_combo_id, p_quantity, v_price)
    ON DUPLICATE KEY UPDATE
        quantity   = quantity + p_quantity,
        unit_price = v_price;
END$$

CREATE PROCEDURE sp_apply_booking_voucher(
    IN p_booking_id   INT,
    IN p_voucher_code VARCHAR(30)
)
BEGIN
    -- Trigger RB7 (hạn dùng, chủ sở hữu, min_order_value) và RB5 (trừ giảm giá) tự kích hoạt
    UPDATE Booking
    SET voucher_code = NULLIF(UPPER(TRIM(p_voucher_code)), '')
    WHERE booking_id = p_booking_id;
END$$

CREATE PROCEDURE sp_cancel_ticket(IN p_ticket_id INT)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM Ticket WHERE ticket_id = p_ticket_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Ticket not found: no ticket has the given ID.';
    END IF;

    -- Đổi trạng thái sang Cancelled để nhả ghế (RB4) và tự trừ lại total_amount (RB5)
    UPDATE Ticket
    SET status = 'Cancelled'
    WHERE ticket_id = p_ticket_id;
END$$

-- =====================================================================
-- 4. PAYMENT + 3 SUBCLASS: Thêm thanh toán & Hoàn tiền (Refund)
-- =====================================================================
CREATE PROCEDURE sp_insert_payment(
    IN p_booking_id       INT,
    IN p_amount           DECIMAL(12, 2),
    IN p_payment_type     VARCHAR(20),
    IN p_transaction_code VARCHAR(100),
    -- Credit Card
    IN p_card_number      VARCHAR(25),
    IN p_card_holder_name VARCHAR(100),
    IN p_bank_name        VARCHAR(100),
    -- E-Wallet
    IN p_wallet_provider  VARCHAR(50),
    IN p_phone_number     VARCHAR(15),
    -- CGV Giftcard
    IN p_cgv_giftcard_id  VARCHAR(30)
)
BEGIN
    DECLARE v_payment_id INT;
    DECLARE v_tx_code    VARCHAR(100);

    IF p_amount IS NULL OR p_amount <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid input: payment amount must be greater than 0.';
    END IF;

    SET v_tx_code = COALESCE(NULLIF(TRIM(p_transaction_code), ''), CONCAT('TXN_', p_booking_id, '_', UNIX_TIMESTAMP(), '_', FLOOR(RAND() * 1000)));

    -- Trigger RB6 (trg_payment_check_not_exceed_ins) sẽ chặn nếu vượt quá Booking.total_amount
    INSERT INTO Payment (booking_id, amount, payment_time, transaction_code, payment_status, payment_type)
    VALUES (p_booking_id, p_amount, NOW(), v_tx_code, 'Success', p_payment_type);

    SET v_payment_id = LAST_INSERT_ID();

    IF p_payment_type = 'Credit_Card' THEN
        IF p_card_number IS NULL OR p_card_holder_name IS NULL OR p_bank_name IS NULL THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid input: card number, cardholder name, and bank are required.';
        END IF;
        INSERT INTO Credit_card_payment (payment_id, card_number, card_holder_name, bank_name)
        VALUES (v_payment_id, TRIM(p_card_number), TRIM(p_card_holder_name), TRIM(p_bank_name));

    ELSEIF p_payment_type = 'E_Wallet' THEN
        IF p_wallet_provider IS NULL OR p_phone_number IS NULL THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid input: e-wallet provider and phone number are required.';
        END IF;
        INSERT INTO E_wallet_payment (payment_id, wallet_provider, phone_number)
        VALUES (v_payment_id, TRIM(p_wallet_provider), TRIM(p_phone_number));

    ELSEIF p_payment_type = 'CGV_Giftcard' THEN
        IF p_cgv_giftcard_id IS NULL THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid input: CGV Giftcard code is required.';
        END IF;
        INSERT INTO CGV_giftcard_payment (payment_id, cgv_giftcard_id, balance_used)
        VALUES (v_payment_id, TRIM(p_cgv_giftcard_id), p_amount);
    ELSE
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid input: unsupported payment method.';
    END IF;
END$$

CREATE PROCEDURE sp_refund_payment(IN p_payment_id INT)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM Payment WHERE payment_id = p_payment_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Payment not found: no payment has the given ID.';
    END IF;

    -- Theo RB6: Hoàn tiền chỉ đổi payment_status = 'Refunded', giữ nguyên amount
    UPDATE Payment
    SET payment_status = 'Refunded'
    WHERE payment_id = p_payment_id;
END$$

DELIMITER ;
