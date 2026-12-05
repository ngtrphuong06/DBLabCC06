-- =============================================================
-- Part B (group B), spec 2.1: insert / update / delete procedures for Showtime
--   sp_insert_showtime, sp_update_showtime, sp_delete_showtime
--   sp_validate_showtime: the checks shared by insert and update
-- The app (spec 3.1) must call these procedures for every write to Showtime.
--
-- Depends on: sql/01_ddl_nhomB.sql, sql/triggers/01_triggers_nhomB.sql
--   (reuses sp_check_showtime_duration for RB2 and sp_check_showtime_overlap
--   for RB1, so each rule has one implementation),
--   and group C's Booking table (a booking = a sold showtime).
-- Uses DELIMITER: run with the mysql command line, not the VS Code extension.
-- Every error is SQLSTATE 45000 with a message naming the rule and the values.
-- =============================================================

DROP PROCEDURE IF EXISTS sp_validate_showtime;
DROP PROCEDURE IF EXISTS sp_insert_showtime;
DROP PROCEDURE IF EXISTS sp_update_showtime;
DROP PROCEDURE IF EXISTS sp_delete_showtime;

DELIMITER $$

-- =============================================================
-- sp_validate_showtime
-- All checks for a new or changed showtime, in this order:
--   1. required values are present
--   2. the movie and the room exist
--   3. end after start (RB11)
--   4. starts in the future (cannot schedule in the past)
--   5. not before the movie's release date
--   6. the room has seats (a room with capacity 0 cannot sell tickets)
--   7. the format fits the room (IMAX / 4DX / ScreenX need that room type)
--   8. long enough for the movie (RB2), and at most 60 min longer
--   9. no overlap with another showtime in the room (RB1)
-- p_showtime_id is NULL for an insert, the edited id for an update.
-- =============================================================
CREATE PROCEDURE sp_validate_showtime(
    IN p_showtime_id INT,
    IN p_movie_id    INT,
    IN p_room_id     INT,
    IN p_start       DATETIME,
    IN p_end         DATETIME,
    IN p_format      VARCHAR(30)
)
BEGIN
    DECLARE v_release   DATE;
    DECLARE v_duration  INT;
    DECLARE v_title     VARCHAR(200);
    DECLARE v_room_type VARCHAR(50);
    DECLARE v_capacity  INT;
    DECLARE v_needed    VARCHAR(50);
    DECLARE v_length    INT;
    DECLARE v_msg       VARCHAR(128);

    -- 1. required values
    IF p_movie_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'SHOWTIME: a movie must be chosen';
    END IF;
    IF p_room_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'SHOWTIME: a screening room must be chosen';
    END IF;
    IF p_start IS NULL OR p_end IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'SHOWTIME: start time and end time are required';
    END IF;
    IF p_format IS NULL OR TRIM(p_format) = '' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'SHOWTIME: presentation format is required (e.g. 2D, IMAX 2D)';
    END IF;

    -- 2. the movie and the room exist
    SELECT release_date, duration, title
    INTO   v_release, v_duration, v_title
    FROM   Movie WHERE movie_id = p_movie_id;
    IF v_release IS NULL THEN
        SET v_msg = CONCAT('SHOWTIME: movie ', p_movie_id, ' does not exist');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    SELECT room_type, capacity
    INTO   v_room_type, v_capacity
    FROM   Screening_room WHERE room_id = p_room_id;
    IF v_room_type IS NULL THEN
        SET v_msg = CONCAT('SHOWTIME: screening room ', p_room_id, ' does not exist');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    -- 3. RB11
    IF p_end <= p_start THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'SHOWTIME: end time must be after start time';
    END IF;

    -- 4. future only
    IF p_start <= NOW() THEN
        SET v_msg = CONCAT('SHOWTIME: start time ', DATE_FORMAT(p_start, '%Y-%m-%d %H:%i'),
                           ' is in the past, showtimes must be scheduled ahead');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    -- 5. release date
    IF DATE(p_start) < v_release THEN
        SET v_msg = LEFT(CONCAT('SHOWTIME: ', v_title, ' is released on ', v_release,
                                ', it cannot be screened before that'), 128);
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    -- 6. the room has seats
    IF v_capacity = 0 THEN
        SET v_msg = CONCAT('SHOWTIME: room ', p_room_id, ' has no seats yet, add seats before scheduling');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    -- 7. premium formats need the matching room technology
    SET v_needed = CASE
                       WHEN p_format LIKE 'IMAX%'    THEN 'IMAX'
                       WHEN p_format LIKE '4DX%'     THEN '4DX'
                       WHEN p_format LIKE 'ScreenX%' THEN 'ScreenX'
                       ELSE NULL
                   END;
    IF v_needed IS NOT NULL AND v_room_type <> v_needed THEN
        SET v_msg = CONCAT('SHOWTIME: format ', p_format, ' needs room type ', v_needed,
                           ', room ', p_room_id, ' is ', v_room_type);
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    -- 8. RB2 (shared with the triggers), plus an upper bound against typos
    CALL sp_check_showtime_duration(p_movie_id, p_start, p_end);
    SET v_length = TIMESTAMPDIFF(MINUTE, p_start, p_end);
    IF v_length > v_duration + 60 THEN
        SET v_msg = CONCAT('SHOWTIME: slot of ', v_length, ' min is more than 60 min longer than the movie (',
                           v_duration, ' min)');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    -- 9. RB1 (shared with the triggers)
    CALL sp_check_showtime_overlap(p_showtime_id, p_room_id, p_start, p_end);
END$$

-- =============================================================
-- sp_insert_showtime: schedule a movie in a room.
-- Returns the new showtime_id in p_new_id.
-- =============================================================
CREATE PROCEDURE sp_insert_showtime(
    IN  p_movie_id INT,
    IN  p_room_id  INT,
    IN  p_start    DATETIME,
    IN  p_end      DATETIME,
    IN  p_format   VARCHAR(30),
    IN  p_subtitle VARCHAR(50),
    OUT p_new_id   INT
)
BEGIN
    CALL sp_validate_showtime(NULL, p_movie_id, p_room_id, p_start, p_end, p_format);

    INSERT INTO Showtime (movie_id, room_id, start_time, end_time, presentation_format, subtitle_option)
    VALUES (p_movie_id, p_room_id, p_start, p_end, TRIM(p_format), NULLIF(TRIM(p_subtitle), ''));

    SET p_new_id = LAST_INSERT_ID();
END$$

-- =============================================================
-- sp_update_showtime: change a scheduled showtime (send all values).
-- Business rules:
--   - the showtime must exist and must not have started yet
--     (a running or finished show is history)
--   - if tickets are already sold (bookings exist), only subtitle_option may
--     change: a new movie, room, time or format would invalidate the paid
--     tickets (their seats belong to the old room, rule RB3 of group C)
--   - otherwise every check of sp_validate_showtime applies
-- =============================================================
CREATE PROCEDURE sp_update_showtime(
    IN p_showtime_id INT,
    IN p_movie_id    INT,
    IN p_room_id     INT,
    IN p_start       DATETIME,
    IN p_end         DATETIME,
    IN p_format      VARCHAR(30),
    IN p_subtitle    VARCHAR(50)
)
BEGIN
    DECLARE v_old_movie  INT;
    DECLARE v_old_room   INT;
    DECLARE v_old_start  DATETIME;
    DECLARE v_old_end    DATETIME;
    DECLARE v_old_format VARCHAR(30);
    DECLARE v_bookings   INT;
    DECLARE v_msg        VARCHAR(128);

    IF p_showtime_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'SHOWTIME_UPDATE: showtime id is required';
    END IF;

    SELECT movie_id, room_id, start_time, end_time, presentation_format
    INTO   v_old_movie, v_old_room, v_old_start, v_old_end, v_old_format
    FROM   Showtime WHERE showtime_id = p_showtime_id;
    IF v_old_movie IS NULL THEN
        SET v_msg = CONCAT('SHOWTIME_UPDATE: showtime ', p_showtime_id, ' does not exist');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    IF v_old_start <= NOW() THEN
        SET v_msg = CONCAT('SHOWTIME_UPDATE: showtime ', p_showtime_id,
                           ' has already started or finished and cannot be edited');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    SET v_bookings = (SELECT COUNT(*) FROM Booking WHERE showtime_id = p_showtime_id);

    IF v_bookings > 0 THEN
        IF NOT (p_movie_id <=> v_old_movie) OR NOT (p_room_id <=> v_old_room)
           OR NOT (p_start <=> v_old_start) OR NOT (p_end <=> v_old_end)
           OR NOT (TRIM(p_format) <=> v_old_format) THEN
            SET v_msg = CONCAT('SHOWTIME_UPDATE: showtime ', p_showtime_id, ' has ', v_bookings,
                               ' booking(s), only the subtitle option can still be changed');
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
        END IF;

        UPDATE Showtime
        SET    subtitle_option = NULLIF(TRIM(p_subtitle), '')
        WHERE  showtime_id = p_showtime_id;
    ELSE
        CALL sp_validate_showtime(p_showtime_id, p_movie_id, p_room_id, p_start, p_end, p_format);

        UPDATE Showtime
        SET    movie_id            = p_movie_id,
               room_id             = p_room_id,
               start_time          = p_start,
               end_time            = p_end,
               presentation_format = TRIM(p_format),
               subtitle_option     = NULLIF(TRIM(p_subtitle), '')
        WHERE  showtime_id = p_showtime_id;
    END IF;
END$$

-- =============================================================
-- sp_delete_showtime
-- Purpose: remove a showtime that was scheduled by mistake or is cancelled
--   before any ticket is sold, so it disappears from the schedule and its
--   room slot becomes free for another movie.
-- Allowed when:  the showtime exists, has NOT started yet, and has NO bookings.
-- Refused when:
--   - it has bookings: deleting it would destroy paid orders and tickets;
--     those must be cancelled / refunded first (a separate business process)
--   - it has started or finished: past showtimes are history, used by reports,
--     customer spending and points, so they are kept
-- =============================================================
CREATE PROCEDURE sp_delete_showtime(IN p_showtime_id INT)
BEGIN
    DECLARE v_start    DATETIME;
    DECLARE v_bookings INT;
    DECLARE v_msg      VARCHAR(128);

    IF p_showtime_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'SHOWTIME_DELETE: showtime id is required';
    END IF;

    SET v_start = (SELECT start_time FROM Showtime WHERE showtime_id = p_showtime_id);
    IF v_start IS NULL THEN
        SET v_msg = CONCAT('SHOWTIME_DELETE: showtime ', p_showtime_id, ' does not exist');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    IF v_start <= NOW() THEN
        SET v_msg = CONCAT('SHOWTIME_DELETE: showtime ', p_showtime_id,
                           ' has already started or finished, it is kept as history');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    SET v_bookings = (SELECT COUNT(*) FROM Booking WHERE showtime_id = p_showtime_id);
    IF v_bookings > 0 THEN
        SET v_msg = CONCAT('SHOWTIME_DELETE: showtime ', p_showtime_id, ' has ', v_bookings,
                           ' booking(s), cancel and refund them before deleting');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    DELETE FROM Showtime WHERE showtime_id = p_showtime_id;
END$$

DELIMITER ;
