-- =====================================================================
-- PHẦN 1: DDL CÁC BẢNG NHÓM C (ĐẶT VÉ, THANH TOÁN & COMBO) - MYSQL 8
-- =====================================================================

-- 1. Bảng Voucher (RB10: giảm theo tiền XOR phần trăm, valid_from <= valid_to)
CREATE TABLE Voucher (
    voucher_code        VARCHAR(30)     PRIMARY KEY,
    discount_amount     DECIMAL(12, 2)  NULL,
    discount_percentage DECIMAL(5, 2)   NULL,
    min_order_value     DECIMAL(12, 2)  NOT NULL DEFAULT 0.00,
    valid_from          DATETIME        NOT NULL,
    valid_to            DATETIME        NOT NULL,
    account_id          VARCHAR(20)     NULL,
    CONSTRAINT fk_voucher_customer
        FOREIGN KEY (account_id) REFERENCES Customer(account_id)
        ON UPDATE CASCADE ON DELETE SET NULL,
    CONSTRAINT chk_voucher_discount_xor
        CHECK (
            (discount_amount IS NOT NULL AND discount_amount > 0 AND discount_percentage IS NULL)
            OR
            (discount_percentage IS NOT NULL AND discount_percentage > 0 AND discount_percentage <= 100 AND discount_amount IS NULL)
        ),
    CONSTRAINT chk_voucher_min_order
        CHECK (min_order_value >= 0),
    CONSTRAINT chk_voucher_valid_dates
        CHECK (valid_from <= valid_to)
);

-- 2. Bảng Booking (RB13: mỗi voucher dùng tối đa 1 booking -> UNIQUE voucher_code)
CREATE TABLE Booking (
    booking_id          INT             AUTO_INCREMENT PRIMARY KEY,
    booking_datetime    DATETIME        NOT NULL DEFAULT CURRENT_TIMESTAMP,
    total_amount        DECIMAL(12, 2)  NOT NULL DEFAULT 0.00,
    account_id          VARCHAR(20)     NOT NULL,
    showtime_id         INT             NOT NULL,
    voucher_code        VARCHAR(30)     NULL UNIQUE,
    CONSTRAINT fk_booking_customer
        FOREIGN KEY (account_id) REFERENCES Customer(account_id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_booking_showtime
        FOREIGN KEY (showtime_id) REFERENCES Showtime(showtime_id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_booking_voucher
        FOREIGN KEY (voucher_code) REFERENCES Voucher(voucher_code)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_booking_total_amount
        CHECK (total_amount >= 0)
);

-- 3. Bảng Ticket (RB15: giá vé >= 0, trạng thái hợp lệ)
CREATE TABLE Ticket (
    ticket_id           INT             AUTO_INCREMENT PRIMARY KEY,
    price               DECIMAL(12, 2)  NOT NULL,
    qr_code             VARCHAR(100)    NOT NULL UNIQUE,
    status              ENUM('Valid', 'Used', 'Cancelled') NOT NULL DEFAULT 'Valid',
    booking_id          INT             NOT NULL,
    room_id             INT             NOT NULL,
    seat_row            VARCHAR(5)      NOT NULL,
    seat_number         INT             NOT NULL,
    CONSTRAINT fk_ticket_booking
        FOREIGN KEY (booking_id) REFERENCES Booking(booking_id)
        ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT fk_ticket_seat
        FOREIGN KEY (room_id, seat_row, seat_number)
        REFERENCES Seat(room_id, seat_row, seat_number)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_ticket_price
        CHECK (price >= 0)
);

-- 4. Bảng Combo_item (RB15: giá combo >= 0)
CREATE TABLE Combo_item (
    combo_id            INT             AUTO_INCREMENT PRIMARY KEY,
    name                VARCHAR(100)    NOT NULL,
    description         TEXT            NULL,
    image_url           VARCHAR(255)    NULL,
    status              ENUM('Available', 'Unavailable') NOT NULL DEFAULT 'Available',
    price               DECIMAL(12, 2)  NOT NULL,
    CONSTRAINT chk_combo_price
        CHECK (price >= 0)
);

-- 5. Bảng Combo_item_line (RB12: subtotal = quantity * unit_price; RB15: quantity > 0, unit_price >= 0)
CREATE TABLE Combo_item_line (
    booking_id          INT             NOT NULL,
    combo_id            INT             NOT NULL,
    quantity            INT             NOT NULL,
    unit_price          DECIMAL(12, 2)  NOT NULL,
    subtotal            DECIMAL(12, 2)  GENERATED ALWAYS AS (quantity * unit_price) STORED,
    PRIMARY KEY (booking_id, combo_id),
    CONSTRAINT fk_comboline_booking
        FOREIGN KEY (booking_id) REFERENCES Booking(booking_id)
        ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT fk_comboline_combo
        FOREIGN KEY (combo_id) REFERENCES Combo_item(combo_id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_comboline_quantity
        CHECK (quantity > 0),
    CONSTRAINT chk_comboline_unit_price
        CHECK (unit_price >= 0)
);

-- 6. Bảng Payment (Superclass - RB15: amount >= 0)
CREATE TABLE Payment (
    payment_id          INT             AUTO_INCREMENT PRIMARY KEY,
    booking_id          INT             NOT NULL,
    amount              DECIMAL(12, 2)  NOT NULL,
    payment_time        DATETIME        NOT NULL DEFAULT CURRENT_TIMESTAMP,
    transaction_code    VARCHAR(100)    NOT NULL UNIQUE,
    payment_status      ENUM('Success', 'Refunded') NOT NULL DEFAULT 'Success',
    payment_type        ENUM('Credit_Card', 'E_Wallet', 'CGV_Giftcard') NOT NULL,
    CONSTRAINT fk_payment_booking
        FOREIGN KEY (booking_id) REFERENCES Booking(booking_id)
        ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_payment_amount
        CHECK (amount >= 0)
);

-- 7. Các bảng Subclass chuyên biệt hóa cho Payment
CREATE TABLE Credit_card_payment (
    payment_id          INT             PRIMARY KEY,
    card_number         VARCHAR(25)     NOT NULL,
    card_holder_name    VARCHAR(100)    NOT NULL,
    bank_name           VARCHAR(100)    NOT NULL,
    CONSTRAINT fk_cc_payment
        FOREIGN KEY (payment_id) REFERENCES Payment(payment_id)
        ON UPDATE CASCADE ON DELETE CASCADE
);

CREATE TABLE E_wallet_payment (
    payment_id          INT             PRIMARY KEY,
    wallet_provider     VARCHAR(50)     NOT NULL,
    phone_number        VARCHAR(15)     NOT NULL,
    CONSTRAINT fk_ewallet_payment
        FOREIGN KEY (payment_id) REFERENCES Payment(payment_id)
        ON UPDATE CASCADE ON DELETE CASCADE
);

CREATE TABLE CGV_giftcard_payment (
    payment_id          INT             PRIMARY KEY,
    cgv_giftcard_id     VARCHAR(30)     NOT NULL,
    balance_used        DECIMAL(12, 2)  NOT NULL,
    CONSTRAINT fk_giftcard_payment
        FOREIGN KEY (payment_id) REFERENCES Payment(payment_id)
        ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT chk_giftcard_balance
        CHECK (balance_used >= 0)
);
