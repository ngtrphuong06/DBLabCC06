-- =============================================================
-- Part B (group B): test and demo script for triggers B7-B10 and procedures B12-B14
-- Prerequisites: all DDL (incl. group C Booking table), triggers, routines and seeds loaded.
-- The cases marked NEEDS BOOKING rely on group C having a booking for showtime 6.
--
-- Run it so it continues after the EXPECTED errors (mysql --force reading stdin):
--   cmd /c "mysql --login-path=local cgv_booking_system --force --table < test\test_nhomB.sql"
-- Each case prints a label first: OK = must succeed, EXPECT = must fail with that message.
-- Everything runs in one transaction and is rolled back, so the sample data is unchanged.
-- =============================================================

START TRANSACTION;

SET @day8  = CURDATE() + INTERVAL 8 DAY;
SET @day20 = CURDATE() + INTERVAL 20 DAY;

-- =============================================================
-- B7: capacity follows the seats
-- =============================================================
SELECT 'B7 capacity before (room 1 = 96, room 10 = 70)' AS test_case;
SELECT room_id, capacity FROM Screening_room WHERE room_id IN (1, 10);

SELECT 'B7 OK: add seat K1 to room 10, capacity becomes 71' AS test_case;
INSERT INTO Seat (room_id, seat_row, seat_number, type) VALUES (10, 'K', 1, 'Standard');
SELECT room_id, capacity FROM Screening_room WHERE room_id = 10;

SELECT 'B7 OK: move seat K1 from room 10 to room 1, capacities become 70 and 97' AS test_case;
UPDATE Seat SET room_id = 1 WHERE room_id = 10 AND seat_row = 'K' AND seat_number = 1;
SELECT room_id, capacity FROM Screening_room WHERE room_id IN (1, 10);

SELECT 'B7 OK: delete that seat, room 1 back to 96' AS test_case;
DELETE FROM Seat WHERE room_id = 1 AND seat_row = 'K' AND seat_number = 1;
SELECT room_id, capacity FROM Screening_room WHERE room_id = 1;

SELECT 'B7 OK: typing capacity 999 by hand is corrected back to the real 96' AS test_case;
UPDATE Screening_room SET capacity = 999 WHERE room_id = 1;
SELECT room_id, capacity FROM Screening_room WHERE room_id = 1;

-- =============================================================
-- B8: movie prequel rules
-- =============================================================
SELECT 'B8 EXPECT MOVIE_PREQUEL: a movie cannot be its own prequel' AS test_case;
UPDATE Movie SET prequel_id = 3 WHERE movie_id = 3;

SELECT 'B8 EXPECT MOVIE_PREQUEL: prequel 4 released after this movie' AS test_case;
INSERT INTO Movie (title, duration, release_date, age_rating, language, prequel_id)
VALUES ('Inside Out 0', 90, '2020-01-01', 'P', 'English', 4);

SELECT 'B8 EXPECT MOVIE_PREQUEL: movie 1 cannot be released after its sequel 2' AS test_case;
UPDATE Movie SET release_date = '2025-01-01' WHERE movie_id = 1;

SELECT 'B8 setup: two test movies, Y is the sequel of X (same release day)' AS test_case;
INSERT INTO Movie (title, duration, release_date, age_rating, language)
VALUES ('Test Saga X', 100, '2025-01-01', 'P', 'English');
SET @x = LAST_INSERT_ID();
INSERT INTO Movie (title, duration, release_date, age_rating, language, prequel_id)
VALUES ('Test Saga Y', 100, '2025-01-01', 'P', 'English', @x);
SET @y = LAST_INSERT_ID();

SELECT 'B8 EXPECT MOVIE_PREQUEL: loop of sequels (X -> Y -> X)' AS test_case;
UPDATE Movie SET prequel_id = @y WHERE movie_id = @x;

SELECT 'B8 OK: Dune Part Three as the sequel of movie 2' AS test_case;
INSERT INTO Movie (title, duration, release_date, age_rating, language, prequel_id)
VALUES ('Dune: Part Three', 160, '2026-12-18', 'T16', 'English', 2);
SELECT movie_id, title, prequel_id FROM Movie WHERE prequel_id IS NOT NULL;

-- =============================================================
-- B9 / RB1: no overlapping showtimes in one room
-- (room 1 on day 8 has showtime 7 from 09:00 to 10:50 and 8 from 10:50 to 13:20)
-- =============================================================
SELECT 'B9 EXPECT RB1: overlaps showtime 8 in room 1' AS test_case;
INSERT INTO Showtime (movie_id, room_id, start_time, end_time, presentation_format)
VALUES (4, 1, TIMESTAMP(@day8, '12:00:00'), TIMESTAMP(@day8, '13:50:00'), '2D');

SELECT 'B9 EXPECT RB1: fully covers showtimes 7 and 8' AS test_case;
INSERT INTO Showtime (movie_id, room_id, start_time, end_time, presentation_format)
VALUES (2, 1, TIMESTAMP(@day8, '08:00:00'), TIMESTAMP(@day8, '14:00:00'), '2D');

SELECT 'B9 OK: back-to-back right after showtime 8 (starts 13:20)' AS test_case;
INSERT INTO Showtime (movie_id, room_id, start_time, end_time, presentation_format)
VALUES (4, 1, TIMESTAMP(@day8, '13:20:00'), TIMESTAMP(@day8, '15:10:00'), '2D');

SELECT 'B9 OK: same time as showtime 8 but in another room (room 4)' AS test_case;
INSERT INTO Showtime (movie_id, room_id, start_time, end_time, presentation_format)
VALUES (3, 4, TIMESTAMP(@day8, '10:50:00'), TIMESTAMP(@day8, '13:20:00'), '2D');

SELECT 'B9 EXPECT RB1: moving showtime 13 into room 1 at 10:00 (UPDATE path)' AS test_case;
UPDATE Showtime SET room_id = 1, start_time = TIMESTAMP(@day8, '10:00:00'),
                    end_time = TIMESTAMP(@day8, '11:50:00')
WHERE showtime_id = 13;

-- =============================================================
-- B10 / RB2: showtime at least as long as the movie (and RB11)
-- =============================================================
SELECT 'B10 EXPECT RB2: 120 min slot for Dune Part Two (166 min)' AS test_case;
INSERT INTO Showtime (movie_id, room_id, start_time, end_time, presentation_format)
VALUES (2, 4, TIMESTAMP(@day20, '18:00:00'), TIMESTAMP(@day20, '20:00:00'), '2D');

SELECT 'B10 EXPECT RB2: making Dune Part Two 200 min long, showtime 1 is only 185' AS test_case;
UPDATE Movie SET duration = 200 WHERE movie_id = 2;

SELECT 'B10 OK: making Inside Out 2 one minute longer (97 min still fits 110 min slots)' AS test_case;
UPDATE Movie SET duration = 97 WHERE movie_id = 4;

SELECT 'RB11 EXPECT chk_showtime_end_after_start' AS test_case;
INSERT INTO Showtime (movie_id, room_id, start_time, end_time, presentation_format)
VALUES (4, 4, TIMESTAMP(@day20, '18:00:00'), TIMESTAMP(@day20, '17:00:00'), '2D');

-- =============================================================
-- B12: sp_insert_showtime (one call per validation, then a success)
-- =============================================================
SELECT 'B12 EXPECT SHOWTIME: a movie must be chosen' AS test_case;
CALL sp_insert_showtime(NULL, 4, TIMESTAMP(@day20, '09:00:00'), TIMESTAMP(@day20, '10:50:00'), '2D', NULL, @id);

SELECT 'B12 EXPECT SHOWTIME: presentation format is required' AS test_case;
CALL sp_insert_showtime(4, 4, TIMESTAMP(@day20, '09:00:00'), TIMESTAMP(@day20, '10:50:00'), '   ', NULL, @id);

SELECT 'B12 EXPECT SHOWTIME: movie 99 does not exist' AS test_case;
CALL sp_insert_showtime(99, 4, TIMESTAMP(@day20, '09:00:00'), TIMESTAMP(@day20, '10:50:00'), '2D', NULL, @id);

SELECT 'B12 EXPECT SHOWTIME: screening room 99 does not exist' AS test_case;
CALL sp_insert_showtime(4, 99, TIMESTAMP(@day20, '09:00:00'), TIMESTAMP(@day20, '10:50:00'), '2D', NULL, @id);

SELECT 'B12 EXPECT SHOWTIME: end time must be after start time' AS test_case;
CALL sp_insert_showtime(4, 4, TIMESTAMP(@day20, '11:00:00'), TIMESTAMP(@day20, '10:00:00'), '2D', NULL, @id);

SELECT 'B12 EXPECT SHOWTIME: start time is in the past' AS test_case;
CALL sp_insert_showtime(4, 4, NOW() - INTERVAL 2 DAY, NOW() - INTERVAL 2 DAY + INTERVAL 110 MINUTE, '2D', NULL, @id);

SELECT 'B12 EXPECT SHOWTIME: Avengers Secret Wars is released on 2027-12-17' AS test_case;
CALL sp_insert_showtime(6, 4, TIMESTAMP(@day20, '09:00:00'), TIMESTAMP(@day20, '11:45:00'), '2D', NULL, @id);

SELECT 'B12 setup: new room 11 without seats' AS test_case;
INSERT INTO Screening_room (room_id, cinema_name, room_name, room_type) VALUES (11, 'CGV Vincom Đà Nẵng', 'Cinema 2', '2D');

SELECT 'B12 EXPECT SHOWTIME: room 11 has no seats yet' AS test_case;
CALL sp_insert_showtime(4, 11, TIMESTAMP(@day20, '09:00:00'), TIMESTAMP(@day20, '10:50:00'), '2D', NULL, @id);

SELECT 'B12 EXPECT SHOWTIME: format IMAX 2D needs room type IMAX, room 4 is 2D' AS test_case;
CALL sp_insert_showtime(4, 4, TIMESTAMP(@day20, '09:00:00'), TIMESTAMP(@day20, '10:50:00'), 'IMAX 2D', NULL, @id);

SELECT 'B12 EXPECT RB2: slot too short for the movie' AS test_case;
CALL sp_insert_showtime(2, 4, TIMESTAMP(@day20, '09:00:00'), TIMESTAMP(@day20, '11:00:00'), '2D', NULL, @id);

SELECT 'B12 EXPECT SHOWTIME: slot more than 60 min longer than the movie' AS test_case;
CALL sp_insert_showtime(4, 4, TIMESTAMP(@day20, '09:00:00'), TIMESTAMP(@day20, '12:00:00'), '2D', NULL, @id);

SELECT 'B12 EXPECT RB1: room 1 already has showtime 7' AS test_case;
CALL sp_insert_showtime(4, 1, TIMESTAMP(@day8, '09:30:00'), TIMESTAMP(@day8, '11:20:00'), '2D', NULL, @id);

SELECT 'B12 OK: valid showtime, prints the new id' AS test_case;
CALL sp_insert_showtime(4, 4, TIMESTAMP(@day20, '09:00:00'), TIMESTAMP(@day20, '10:50:00'), '2D', 'Vietnamese dubbing', @id);
SELECT @id AS new_showtime_id;
SELECT * FROM Showtime WHERE showtime_id = @id;

-- =============================================================
-- B13: sp_update_showtime
-- =============================================================
SELECT 'B13 EXPECT SHOWTIME_UPDATE: showtime 999 does not exist' AS test_case;
CALL sp_update_showtime(999, 4, 4, TIMESTAMP(@day20, '09:00:00'), TIMESTAMP(@day20, '10:50:00'), '2D', NULL);

SELECT 'B13 EXPECT SHOWTIME_UPDATE: showtime 1 has already started or finished' AS test_case;
CALL sp_update_showtime(1, 2, 2, TIMESTAMP(@day20, '19:00:00'), TIMESTAMP(@day20, '22:05:00'), 'IMAX 2D', NULL);

SELECT 'B13 EXPECT RB1: moving showtime 13 onto showtime 7 in room 1' AS test_case;
CALL sp_update_showtime(13, 4, 1, TIMESTAMP(@day8, '09:00:00'), TIMESTAMP(@day8, '10:50:00'), '2D', NULL);

SELECT 'B13 OK: move showtime 13 one hour later (no bookings)' AS test_case;
CALL sp_update_showtime(13, 4, 10, TIMESTAMP(CURDATE() + INTERVAL 11 DAY, '11:00:00'),
                        TIMESTAMP(CURDATE() + INTERVAL 11 DAY, '12:50:00'), '2D', 'Vietnamese dubbing');
SELECT showtime_id, start_time, end_time FROM Showtime WHERE showtime_id = 13;

SELECT 'B13 NEEDS BOOKING: bookings on showtime 6 (expect at least 1)' AS test_case;
SELECT COUNT(*) AS bookings_of_showtime_6 FROM Booking WHERE showtime_id = 6;

SELECT 'B13 EXPECT SHOWTIME_UPDATE: showtime 6 has bookings, only subtitle can change' AS test_case;
CALL sp_update_showtime(6, 2, 2, TIMESTAMP(@day8, '20:00:00'), TIMESTAMP(@day8, '23:05:00'), 'IMAX 2D', 'Vietnamese subtitles');

SELECT 'B13 OK: showtime 6 has bookings but the subtitle can change' AS test_case;
CALL sp_update_showtime(6, 2, 2, TIMESTAMP(@day8, '19:00:00'), TIMESTAMP(@day8, '22:05:00'), 'IMAX 2D', 'English subtitles');
SELECT showtime_id, start_time, subtitle_option FROM Showtime WHERE showtime_id = 6;

-- =============================================================
-- B14: sp_delete_showtime
-- =============================================================
SELECT 'B14 EXPECT SHOWTIME_DELETE: showtime 999 does not exist' AS test_case;
CALL sp_delete_showtime(999);

SELECT 'B14 EXPECT SHOWTIME_DELETE: showtime 2 has already started or finished' AS test_case;
CALL sp_delete_showtime(2);

SELECT 'B14 EXPECT SHOWTIME_DELETE: showtime 6 has bookings (NEEDS BOOKING)' AS test_case;
CALL sp_delete_showtime(6);

SELECT 'B14 OK: delete future showtime 12 (no bookings)' AS test_case;
CALL sp_delete_showtime(12);
SELECT COUNT(*) AS showtime_12_left FROM Showtime WHERE showtime_id = 12;

ROLLBACK;

SELECT 'Done. Rolled back: sample data unchanged' AS test_case;
SELECT COUNT(*) AS showtimes FROM Showtime;
