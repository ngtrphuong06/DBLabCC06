-- =============================================================
-- Part B (group B): sample data for cinemas, rooms, seats, movies, showtimes
-- Runs after sql/01_ddl_nhomB.sql and sql/triggers/01_triggers_nhomB.sql
-- (the triggers fill Screening_room.capacity), and before group A / C seeds.
--
-- IDs are given explicitly so teammates can reference them:
--   rooms 1-10, movies 1-6, showtimes 1-13 (1-5 in the past, 6-13 in the future).
-- Showtime dates are RELATIVE to the day the script runs (CURDATE()),
-- so the future showtimes are still in the future on presentation day.
-- Suggested for group C bookings: past showtimes 1-5 and future showtime 6
-- (a future show WITH bookings is needed to demo the refused update / delete).
-- =============================================================

-- Re-run support (only works before group A / C data references these rows)
DELETE FROM Showtime;
DELETE FROM Movie_genre;
DELETE FROM Movie_cast_member;
DELETE FROM Movie_director;
DELETE FROM Movie;
DELETE FROM Seat;
DELETE FROM Screening_room;
DELETE FROM Cinema;

-- -------------------------------------------------------------
-- Cinemas: 5 cinemas in 3 cities
-- -------------------------------------------------------------
INSERT INTO Cinema (cinema_name, hotline, fax_number, level, building,
                    street_number_and_street, ward, district, city) VALUES
('CGV Landmark 81',     '19006017', '02836365555', 'Tầng B1', 'Vincom Center Landmark 81',
 '772 Điện Biên Phủ',    'Phường 22',      'Bình Thạnh',  'TP. Hồ Chí Minh'),
('CGV Crescent Mall',   '19006017', '02854136789', 'Tầng 5',  'Crescent Mall',
 '101 Tôn Dật Tiên',     'Tân Phú',        'Quận 7',      'TP. Hồ Chí Minh'),
('CGV Aeon Tân Phú',    '19006017', NULL,          'Tầng 3',  'Aeon Mall Tân Phú Celadon',
 '30 Bờ Bao Tân Thắng',  'Sơn Kỳ',         'Tân Phú',     'TP. Hồ Chí Minh'),
('CGV Vincom Bà Triệu', '19006017', '02439745566', 'Tầng 6',  'Vincom Center Bà Triệu',
 '191 Bà Triệu',         'Lê Đại Hành',    'Hai Bà Trưng','Hà Nội'),
('CGV Vincom Đà Nẵng',  '19006017', NULL,          'Tầng 4',  'Vincom Plaza Ngô Quyền',
 '910A Ngô Quyền',       'An Hải Bắc',     'Sơn Trà',     'Đà Nẵng');

-- -------------------------------------------------------------
-- Screening rooms: every cinema has at least one room (total participation).
-- capacity is not given: the trigger starts it at 0 and the seats fill it in.
-- -------------------------------------------------------------
INSERT INTO Screening_room (room_id, cinema_name, room_name, room_type) VALUES
(1,  'CGV Landmark 81',     'Cinema 1', '2D'),
(2,  'CGV Landmark 81',     'Cinema 2', 'IMAX'),
(3,  'CGV Landmark 81',     'Cinema 3', 'GOLD CLASS'),
(4,  'CGV Crescent Mall',   'Cinema 1', '2D'),
(5,  'CGV Crescent Mall',   'Cinema 2', '4DX'),
(6,  'CGV Aeon Tân Phú',    'Cinema 1', '2D'),
(7,  'CGV Aeon Tân Phú',    'Cinema 2', 'ScreenX'),
(8,  'CGV Vincom Bà Triệu', 'Cinema 1', '2D'),
(9,  'CGV Vincom Bà Triệu', 'Cinema 2', 'LAMOUR'),
(10, 'CGV Vincom Đà Nẵng',  'Cinema 1', '2D');

-- -------------------------------------------------------------
-- Seats: every room gets a full grid (total participation).
-- Layout rules, like the CGV seat map:
--   GOLD CLASS rooms: all VIP recliners
--   LAMOUR rooms:     all Sweetbox (double beds / sofas)
--   other rooms:      last row Sweetbox, the 3 rows before it VIP, rest Standard
-- Row letters come from the row number (1 = A, 2 = B, ...).
-- -------------------------------------------------------------
INSERT INTO Seat (room_id, seat_row, seat_number, type)
WITH RECURSIVE n (i) AS (
    SELECT 1
    UNION ALL
    SELECT i + 1 FROM n WHERE i < 14
),
layout (room_id, n_rows, n_cols, kind) AS (
              SELECT 1,  8, 12, 'NORMAL'
    UNION ALL SELECT 2, 10, 14, 'NORMAL'
    UNION ALL SELECT 3,  3,  6, 'GOLD'
    UNION ALL SELECT 4,  8, 12, 'NORMAL'
    UNION ALL SELECT 5,  6, 10, 'NORMAL'
    UNION ALL SELECT 6,  8, 12, 'NORMAL'
    UNION ALL SELECT 7,  9, 12, 'NORMAL'
    UNION ALL SELECT 8,  8, 12, 'NORMAL'
    UNION ALL SELECT 9,  4,  6, 'LAMOUR'
    UNION ALL SELECT 10, 7, 10, 'NORMAL'
)
SELECT l.room_id,
       CHAR(64 + r.i USING utf8mb4),
       c.i,
       CASE
           WHEN l.kind = 'GOLD'        THEN 'VIP'
           WHEN l.kind = 'LAMOUR'      THEN 'Sweetbox'
           WHEN r.i = l.n_rows         THEN 'Sweetbox'
           WHEN r.i >= l.n_rows - 3    THEN 'VIP'
           ELSE 'Standard'
       END
FROM layout l
JOIN n r ON r.i <= l.n_rows
JOIN n c ON c.i <= l.n_cols;

-- A few broken seats that customers cannot choose
UPDATE Seat SET status = 'Unavailable'
WHERE (room_id, seat_row, seat_number) IN ((1, 'A', 1), (1, 'A', 2), (2, 'C', 7), (5, 'F', 10));

-- -------------------------------------------------------------
-- Movies: a prequel / sequel pair (1 -> 2), Vietnamese and foreign films,
-- all age ratings except T18 used twice, and one movie not released yet (6)
-- -------------------------------------------------------------
INSERT INTO Movie (movie_id, title, duration, release_date, age_rating, language,
                   summary, poster_url, trailer_url, prequel_id) VALUES
(1, 'Dune: Part One', 155, '2021-10-22', 'T13', 'English',
 'Paul Atreides travels to the desert planet Arrakis, the only source of the most valuable substance in the universe.',
 'https://cdn.example.com/posters/dune-part-one.jpg', 'https://www.youtube.com/watch?v=8g18jFHCLXk', NULL),
(2, 'Dune: Part Two', 166, '2024-03-01', 'T16', 'English',
 'Paul unites with Chani and the Fremen to take revenge on the conspirators who destroyed his family.',
 'https://cdn.example.com/posters/dune-part-two.jpg', 'https://www.youtube.com/watch?v=Way9Dexny3w', 1),
(3, 'Lật Mặt 7: Một Điều Ước', 138, '2024-04-26', 'K', 'Vietnamese',
 'An elderly mother and the five grown children who have each built a life far away from home.',
 'https://cdn.example.com/posters/lat-mat-7.jpg', NULL, NULL),
(4, 'Inside Out 2', 96, '2024-06-14', 'P', 'English',
 'Riley enters her teenage years and new emotions arrive at Headquarters.',
 'https://cdn.example.com/posters/inside-out-2.jpg', 'https://www.youtube.com/watch?v=LEjhY15eCx0', NULL),
(5, 'Mai', 131, '2024-02-10', 'T18', 'Vietnamese',
 'A masseuse with a painful past meets a young man who refuses to give up on her.',
 'https://cdn.example.com/posters/mai.jpg', NULL, NULL),
(6, 'Avengers: Secret Wars', 150, '2027-12-17', 'T13', 'English',
 'Upcoming. The multiverse collides and the Avengers face their greatest threat.',
 'https://cdn.example.com/posters/secret-wars.jpg', NULL, NULL);

INSERT INTO Movie_director (movie_id, director_name) VALUES
(1, 'Denis Villeneuve'),
(2, 'Denis Villeneuve'),
(3, 'Lý Hải'),
(4, 'Kelsey Mann'),
(5, 'Trấn Thành'),
(6, 'Anthony Russo'),
(6, 'Joe Russo');

INSERT INTO Movie_cast_member (movie_id, cast_member_name) VALUES
(1, 'Timothée Chalamet'),
(1, 'Rebecca Ferguson'),
(1, 'Zendaya'),
(2, 'Timothée Chalamet'),
(2, 'Zendaya'),
(2, 'Austin Butler'),
(3, 'Thanh Hiền'),
(4, 'Amy Poehler'),
(4, 'Maya Hawke'),
(5, 'Phương Anh Đào'),
(5, 'Tuấn Trần'),
(6, 'Robert Downey Jr.');

INSERT INTO Movie_genre (movie_id, genre) VALUES
(1, 'Sci-Fi'),
(1, 'Adventure'),
(2, 'Sci-Fi'),
(2, 'Action'),
(3, 'Family'),
(3, 'Drama'),
(4, 'Animation'),
(4, 'Comedy'),
(5, 'Romance'),
(5, 'Drama'),
(6, 'Action'),
(6, 'Superhero');

-- -------------------------------------------------------------
-- Showtimes. day_offset is relative to today: negative = past, positive = future.
-- Each slot = movie duration + 10 to 25 minutes (adverts, cleaning), so RB2 holds.
-- Interesting cases on purpose:
--   7 and 8: back-to-back in room 1 (8 starts exactly when 7 ends), allowed by RB1
--   9:       starts at 23:00 and ends the next day, stored correctly as DATETIMEs
-- -------------------------------------------------------------
INSERT INTO Showtime (showtime_id, movie_id, room_id, start_time, end_time,
                      presentation_format, subtitle_option)
SELECT s.id,
       s.movie_id,
       s.room_id,
       TIMESTAMP(CURDATE() + INTERVAL s.day_offset DAY, s.start_at),
       TIMESTAMP(CURDATE() + INTERVAL s.day_offset DAY, s.start_at) + INTERVAL s.minutes MINUTE,
       s.fmt,
       s.sub
FROM (
              SELECT 1 AS id, 2 AS movie_id, 2 AS room_id, -14 AS day_offset, '19:00:00' AS start_at,
                     185 AS minutes, 'IMAX 2D' AS fmt, 'Vietnamese subtitles' AS sub
    UNION ALL SELECT 2,  3, 1, -13, '18:00:00', 150, '2D',         NULL
    UNION ALL SELECT 3,  5, 4, -12, '20:00:00', 150, '2D',         'English subtitles'
    UNION ALL SELECT 4,  4, 6, -11, '09:30:00', 110, '2D',         'Vietnamese dubbing'
    UNION ALL SELECT 5,  1, 5, -10, '21:00:00', 170, '4DX 2D',     'Vietnamese subtitles'
    UNION ALL SELECT 6,  2, 2,   8, '19:00:00', 185, 'IMAX 2D',    'Vietnamese subtitles'
    UNION ALL SELECT 7,  4, 1,   8, '09:00:00', 110, '2D',         'Vietnamese dubbing'
    UNION ALL SELECT 8,  3, 1,   8, '10:50:00', 150, '2D',         NULL
    UNION ALL SELECT 9,  5, 8,   8, '23:00:00', 150, '2D',         'English subtitles'
    UNION ALL SELECT 10, 4, 3,   9, '14:00:00', 110, '2D',         'Vietnamese subtitles'
    UNION ALL SELECT 11, 1, 7,   9, '20:00:00', 170, 'ScreenX 2D', 'Vietnamese subtitles'
    UNION ALL SELECT 12, 3, 9,  10, '19:30:00', 150, '2D',         NULL
    UNION ALL SELECT 13, 4, 10, 11, '10:00:00', 110, '2D',         'Vietnamese dubbing'
) AS s;
