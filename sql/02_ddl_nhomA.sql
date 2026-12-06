-- ==========================================================
-- GROUP A (Khang): DDL - USER, MEMBERSHIP, POINT HISTORY, WISHLIST
-- Dependencies: Cinema(cinema_name) and Movie(movie_id) from Group B
-- ==========================================================

CREATE TABLE User_account (
    account_id   VARCHAR(20)  PRIMARY KEY,
    email        VARCHAR(100) NOT NULL UNIQUE,
    phone_number VARCHAR(15)  NOT NULL UNIQUE,
    password     VARCHAR(255) NOT NULL,
    full_name    VARCHAR(100) NOT NULL
);

CREATE TABLE Admin (
    account_id VARCHAR(20) PRIMARY KEY,
    admin_id   VARCHAR(20) NOT NULL UNIQUE,
    CONSTRAINT fk_admin_user FOREIGN KEY (account_id)
        REFERENCES User_account(account_id)
        ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE TABLE Membership_tier (
    tier_name       ENUM('General', 'U22', 'Elite', 'CGV VIP', 'CGV VVIP') PRIMARY KEY,
    box_office_rate DECIMAL(5,2) NOT NULL,
    concession_rate DECIMAL(5,2) NOT NULL,
    account_id      VARCHAR(20)  NOT NULL,
    next_tier_name  ENUM('General', 'U22', 'Elite', 'CGV VIP', 'CGV VVIP') UNIQUE,
    -- Reward rates must be between 0 and 100
    CONSTRAINT chk_tier_rates CHECK (
        box_office_rate >= 0 AND box_office_rate <= 100 AND
        concession_rate >= 0 AND concession_rate <= 100
    ),
    CONSTRAINT fk_tier_admin FOREIGN KEY (account_id)
        REFERENCES Admin(account_id)
        ON UPDATE CASCADE,
    CONSTRAINT fk_tier_next FOREIGN KEY (next_tier_name)
        REFERENCES Membership_tier(tier_name)
        ON DELETE SET NULL ON UPDATE CASCADE
);

CREATE TABLE Customer (
    account_id            VARCHAR(20)  PRIMARY KEY,
    date_of_birth         DATE         NOT NULL,
    gender                ENUM('Male', 'Female') NOT NULL,
    region                VARCHAR(50)  NOT NULL,
    current_year_spending DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    expected_points       INT          NOT NULL DEFAULT 0,
    current_points        INT          NOT NULL DEFAULT 0,
    tier_name             ENUM('General', 'U22', 'Elite', 'CGV VIP', 'CGV VVIP') NOT NULL DEFAULT 'General',
    favorite_cinema_name  VARCHAR(100) NOT NULL,
    CONSTRAINT chk_customer_balances CHECK (
        current_year_spending >= 0 AND
        expected_points >= 0 AND
        current_points >= 0
    ),
    CONSTRAINT fk_customer_user FOREIGN KEY (account_id)
        REFERENCES User_account(account_id)
        ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT fk_customer_tier FOREIGN KEY (tier_name)
        REFERENCES Membership_tier(tier_name)
        ON UPDATE CASCADE,
    CONSTRAINT fk_customer_cinema FOREIGN KEY (favorite_cinema_name)
        REFERENCES Cinema(cinema_name)
        ON UPDATE CASCADE
);

CREATE TABLE Point_history (
    account_id         VARCHAR(20) NOT NULL,
    transaction_number VARCHAR(30) NOT NULL,
    transaction_date   DATETIME    NOT NULL,
    points_earned      INT         NOT NULL,
    expire_date        DATETIME    NOT NULL,
    PRIMARY KEY (account_id, transaction_number),
    CONSTRAINT chk_points_positive CHECK (points_earned > 0),
    -- Constraint 9 (Point expiration timeline): Expiration date must be strictly after the transaction date
    CONSTRAINT chk_point_expire CHECK (expire_date > transaction_date),
    CONSTRAINT fk_point_customer FOREIGN KEY (account_id)
        REFERENCES Customer(account_id)
        ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE TABLE Wishlist (
    account_id VARCHAR(20) NOT NULL,
    movie_id   INT         NOT NULL,
    PRIMARY KEY (account_id, movie_id),
    CONSTRAINT fk_wishlist_customer FOREIGN KEY (account_id)
        REFERENCES Customer(account_id)
        ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT fk_wishlist_movie FOREIGN KEY (movie_id)
        REFERENCES Movie(movie_id)
        ON DELETE CASCADE ON UPDATE CASCADE
);