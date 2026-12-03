-- ==========================================================
-- GROUP A (Khang): SAMPLE DATA
-- Run order: DDL (B, A, C) -> triggers -> routines -> seed B -> seed A (this file) -> seed C
--
-- CONTRACT with the Group B seed (these rows must already exist):
--   Cinema.cinema_name : 'CGV Su Van Hanh', 'CGV Aeon Tan Phu', 'CGV Crescent Mall',
--                        'CGV Thao Dien Pearl', 'CGV Vincom Thu Duc'
--   Movie.movie_id     : 1 .. 8
--
-- Notes:
--  * Customers under 22 (AC0006, AC0008, AC0012) are already in U22: they completed their
--    profile after registering as General. Everybody else is in the tier shown below.
--  * Customers start with current_year_spending = 0.00. Trigger 2.2.2 recalculates it
--    (and promotes the tier) when bookings are inserted by the Group C seed.
--  * Membership tiers are inserted from the HIGHEST to the LOWEST so that the
--    self-referencing FK (next_tier_name) and trigger constraint 8 are satisfied.
--  * Password values are demo placeholders, not real hashes.
--  * Admin AC0005 configures no tier (an admin may configure none).
-- ==========================================================

-- ----------------------------------------------------------
-- 1. USER_ACCOUNT (5 admins + 8 customers)
-- ----------------------------------------------------------
INSERT INTO User_account (account_id, email, phone_number, password, full_name) VALUES
('AC0001', 'long.nguyen@cgv-admin.example.com', '0901000001', '$2b$10$demoHashAdmin01', 'Nguyen Hoang Long'),
('AC0002', 'quan.tran@cgv-admin.example.com',   '0901000002', '$2b$10$demoHashAdmin02', 'Tran Minh Quan'),
('AC0003', 'thu.le@cgv-admin.example.com',      '0901000003', '$2b$10$demoHashAdmin03', 'Le Thi Thu'),
('AC0004', 'anh.pham@cgv-admin.example.com',    '0901000004', '$2b$10$demoHashAdmin04', 'Pham Duc Anh'),
('AC0005', 'tung.vu@cgv-admin.example.com',     '0901000005', '$2b$10$demoHashAdmin05', 'Vu Thanh Tung'),
('AC0006', 'an.nguyen@example.com',    '0987000006', '$2b$10$demoHashCust06', 'Nguyen Van An'),
('AC0007', 'binh.tran@example.com',    '0987000007', '$2b$10$demoHashCust07', 'Tran Thi Binh'),
('AC0008', 'chau.le@example.com',      '0987000008', '$2b$10$demoHashCust08', 'Le Minh Chau'),
('AC0009', 'dung.pham@example.com',    '0987000009', '$2b$10$demoHashCust09', 'Pham Quoc Dung'),
('AC0010', 'em.hoang@example.com',     '0987000010', '$2b$10$demoHashCust10', 'Hoang Thi Em'),
('AC0011', 'phong.vo@example.com',     '0987000011', '$2b$10$demoHashCust11', 'Vo Thanh Phong'),
('AC0012', 'ha.bui@example.com',       '0987000012', '$2b$10$demoHashCust12', 'Bui Thu Ha'),
('AC0013', 'huy.dang@example.com',     '0987000013', '$2b$10$demoHashCust13', 'Dang Gia Huy');

-- ----------------------------------------------------------
-- 2. ADMIN
-- ----------------------------------------------------------
INSERT INTO Admin (account_id, admin_id) VALUES
('AC0001', 'AD001'),
('AC0002', 'AD002'),
('AC0003', 'AD003'),
('AC0004', 'AD004'),
('AC0005', 'AD005');

-- ----------------------------------------------------------
-- 3. MEMBERSHIP_TIER  (chain: General -> U22 -> Elite -> CGV VIP -> CGV VVIP)
--    Rates follow the CGV loyalty table: 1 point = 1,000 VND
--    (box office: 5% / 7% / 10%, concession: 3% / 4% / 5%)
-- ----------------------------------------------------------
INSERT INTO Membership_tier (tier_name, box_office_rate, concession_rate, account_id, next_tier_name)
VALUES ('CGV VVIP', 10.00, 5.00, 'AC0001', NULL);
INSERT INTO Membership_tier (tier_name, box_office_rate, concession_rate, account_id, next_tier_name)
VALUES ('CGV VIP',   7.00, 4.00, 'AC0001', 'CGV VVIP');
INSERT INTO Membership_tier (tier_name, box_office_rate, concession_rate, account_id, next_tier_name)
VALUES ('Elite',     5.00, 3.00, 'AC0002', 'CGV VIP');
INSERT INTO Membership_tier (tier_name, box_office_rate, concession_rate, account_id, next_tier_name)
VALUES ('U22',       5.00, 3.00, 'AC0003', 'Elite');
INSERT INTO Membership_tier (tier_name, box_office_rate, concession_rate, account_id, next_tier_name)
VALUES ('General',   5.00, 3.00, 'AC0004', 'U22');

-- ----------------------------------------------------------
-- 4. CUSTOMER
--    current_points = sum of the customer's Point_history rows (see section 5)
-- ----------------------------------------------------------
INSERT INTO Customer
    (account_id, date_of_birth, gender, region, current_year_spending, expected_points, current_points, tier_name, favorite_cinema_name)
VALUES
('AC0006', '2008-05-14', 'Male',   'Ho Chi Minh', 0.00,  0,   0, 'U22',      'CGV Su Van Hanh'),
('AC0007', '1999-03-22', 'Female', 'Ho Chi Minh', 0.00,  5,  20, 'General',  'CGV Aeon Tan Phu'),
('AC0008', '2005-11-02', 'Female', 'Binh Duong',  0.00,  0,  37, 'U22',      'CGV Vincom Thu Duc'),
('AC0009', '1995-07-30', 'Male',   'Ho Chi Minh', 0.00,  0,  93, 'Elite',    'CGV Crescent Mall'),
('AC0010', '1990-01-18', 'Female', 'Ho Chi Minh', 0.00, 14, 135, 'CGV VIP',  'CGV Thao Dien Pearl'),
('AC0011', '1988-09-09', 'Male',   'Dong Nai',    0.00,  0, 120, 'CGV VVIP', 'CGV Su Van Hanh'),
('AC0012', '2007-12-25', 'Female', 'Ho Chi Minh', 0.00,  0,   0, 'U22',      'CGV Aeon Tan Phu'),
('AC0013', '1985-04-04', 'Male',   'Long An',     0.00,  0,   0, 'General',  'CGV Crescent Mall');

-- ----------------------------------------------------------
-- 5. POINT_HISTORY (points expire one year after the transaction)
-- ----------------------------------------------------------
INSERT INTO Point_history (account_id, transaction_number, transaction_date, points_earned, expire_date) VALUES
('AC0007', 'PT0001', '2026-02-14 20:15:00',  12, '2027-02-14 20:15:00'),
('AC0007', 'PT0002', '2026-06-03 19:40:00',   8, '2027-06-03 19:40:00'),
('AC0008', 'PT0001', '2026-03-08 18:30:00',  15, '2027-03-08 18:30:00'),
('AC0008', 'PT0002', '2026-09-20 21:05:00',  22, '2027-09-20 21:05:00'),
('AC0009', 'PT0001', '2026-01-25 17:50:00',  30, '2027-01-25 17:50:00'),
('AC0009', 'PT0002', '2026-05-17 20:00:00',  18, '2027-05-17 20:00:00'),
('AC0009', 'PT0003', '2026-10-08 22:10:00',  45, '2027-10-08 22:10:00'),
('AC0010', 'PT0001', '2026-04-12 19:20:00',  60, '2027-04-12 19:20:00'),
('AC0010', 'PT0002', '2026-08-30 20:45:00',  75, '2027-08-30 20:45:00'),
('AC0011', 'PT0001', '2026-07-04 18:00:00', 120, '2027-07-04 18:00:00');

-- ----------------------------------------------------------
-- 6. WISHLIST
-- ----------------------------------------------------------
INSERT INTO Wishlist (account_id, movie_id) VALUES
('AC0006', 1),
('AC0006', 3),
('AC0007', 2),
('AC0008', 4),
('AC0008', 5),
('AC0009', 1),
('AC0010', 6),
('AC0011', 7),
('AC0012', 8),
('AC0013', 2);
