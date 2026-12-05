-- =============================================================
-- Part B (group B): triggers for rules a CHECK constraint cannot express
--   B7  Screening_room.capacity = number of seats   (derived attribute)
--   B8  Movie prequel rules                         (recursive sequel_to)
--   B9  RB1 no overlapping showtimes in one room
--   B10 RB2 a showtime lasts at least the movie duration
-- Runs after sql/01_ddl_nhomB.sql and before the seed files.
-- Uses DELIMITER: run with the mysql command line, not the VS Code extension.
--
-- Shared checks live in small helper procedures so the triggers (and the
-- Showtime procedures in routines/01_sp_nhomB.sql) reuse ONE copy of each rule.
-- =============================================================

DROP TRIGGER IF EXISTS trg_seat_ai;
DROP TRIGGER IF EXISTS trg_seat_ad;
DROP TRIGGER IF EXISTS trg_seat_au;
DROP TRIGGER IF EXISTS trg_room_bi;
DROP TRIGGER IF EXISTS trg_room_bu;
DROP TRIGGER IF EXISTS trg_movie_bi;
DROP TRIGGER IF EXISTS trg_movie_bu;
DROP TRIGGER IF EXISTS trg_showtime_bi;
DROP TRIGGER IF EXISTS trg_showtime_bu;
DROP PROCEDURE IF EXISTS sp_refresh_room_capacity;
DROP PROCEDURE IF EXISTS sp_check_movie_prequel;
DROP PROCEDURE IF EXISTS sp_check_showtime_duration;
DROP PROCEDURE IF EXISTS sp_check_showtime_overlap;

DELIMITER $$

-- =============================================================
-- B7. capacity = number of seats of the room (derived attribute)
--
-- Which operations change a room's seat count:
--   INSERT Seat                 -> the new seat's room gains a seat
--   DELETE Seat                 -> the old seat's room loses a seat
--   UPDATE Seat.room_id         -> one room loses a seat, another gains one
--   UPDATE Screening_room.capacity by hand -> would break the rule
-- Not affected: UPDATE of seat type/status/row/number (same room, same count).
-- Why not a CHECK: a CHECK cannot count rows of another table.
-- The count is recomputed with COUNT(*) (not +1 / -1) so it can never drift.
-- Note: rows removed by an FK CASCADE do not fire triggers in MySQL. Seats
-- deleted together with their room need no recount: the room is gone too.
-- =============================================================
CREATE PROCEDURE sp_refresh_room_capacity(IN p_room_id INT)
BEGIN
    UPDATE Screening_room
    SET    capacity = (SELECT COUNT(*) FROM Seat WHERE room_id = p_room_id)
    WHERE  room_id = p_room_id;
END$$

CREATE TRIGGER trg_seat_ai
AFTER INSERT ON Seat
FOR EACH ROW
BEGIN
    CALL sp_refresh_room_capacity(NEW.room_id);
END$$

CREATE TRIGGER trg_seat_ad
AFTER DELETE ON Seat
FOR EACH ROW
BEGIN
    CALL sp_refresh_room_capacity(OLD.room_id);
END$$

CREATE TRIGGER trg_seat_au
AFTER UPDATE ON Seat
FOR EACH ROW
BEGIN
    IF NEW.room_id <> OLD.room_id THEN
        CALL sp_refresh_room_capacity(OLD.room_id);
        CALL sp_refresh_room_capacity(NEW.room_id);
    END IF;
END$$

-- A new room has no seats yet, whatever capacity the INSERT supplied.
CREATE TRIGGER trg_room_bi
BEFORE INSERT ON Screening_room
FOR EACH ROW
BEGIN
    SET NEW.capacity = 0;
END$$

-- capacity is derived: any manual value is replaced by the real seat count.
-- OLD.room_id is used because the seats still carry the old id at this point.
CREATE TRIGGER trg_room_bu
BEFORE UPDATE ON Screening_room
FOR EACH ROW
BEGIN
    SET NEW.capacity = (SELECT COUNT(*) FROM Seat WHERE room_id = OLD.room_id);
END$$

-- =============================================================
-- B8. Movie prequel rules (recursive relationship sequel_to)
--   (a) a movie cannot be its own prequel
--   (b) the prequel is released on or before its sequel
--   (c) no loops: A -> B -> A, A -> B -> C -> A, ...
--
-- Which operations can break them:
--   INSERT Movie with a prequel_id                      -> (b)
--   UPDATE Movie.prequel_id                             -> (a) (b) (c)
--   UPDATE Movie.release_date of a sequel               -> (b)
--   UPDATE Movie.release_date of a prequel (later date) -> (b) for its sequel
-- DELETE cannot break them (the FK sets the sequel's prequel_id to NULL).
-- Why not a CHECK: MySQL rejects a CHECK on an AUTO_INCREMENT column
-- (error 3818) and (b)/(c) compare different rows.
-- =============================================================
CREATE PROCEDURE sp_check_movie_prequel(
    IN p_movie_id     INT,
    IN p_prequel_id   INT,
    IN p_release_date DATE
)
BEGIN
    DECLARE v_prequel_release DATE;
    DECLARE v_cur   INT;
    DECLARE v_steps INT DEFAULT 0;
    DECLARE v_msg   VARCHAR(128);

    IF p_prequel_id IS NOT NULL THEN
        -- (a) In a BEFORE INSERT trigger an auto id is still 0, so this
        -- only matters on UPDATE or when an id is given explicitly.
        IF p_prequel_id = p_movie_id THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'MOVIE_PREQUEL: a movie cannot be its own prequel';
        END IF;

        SET v_prequel_release = (SELECT release_date FROM Movie WHERE movie_id = p_prequel_id);
        IF v_prequel_release IS NULL THEN
            SET v_msg = CONCAT('MOVIE_PREQUEL: prequel movie ', p_prequel_id, ' does not exist');
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
        END IF;

        -- (b)
        IF v_prequel_release > p_release_date THEN
            SET v_msg = CONCAT('MOVIE_PREQUEL: prequel ', p_prequel_id, ' is released on ',
                               v_prequel_release, ', after this movie (', p_release_date, ')');
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
        END IF;

        -- (c) Walk up the chain of prequels. Reaching this movie again means a loop.
        -- The step limit guards against an endless loop on bad existing data.
        SET v_cur = (SELECT prequel_id FROM Movie WHERE movie_id = p_prequel_id);
        WHILE v_cur IS NOT NULL AND v_steps < 1000 DO
            IF v_cur = p_movie_id THEN
                SET v_msg = CONCAT('MOVIE_PREQUEL: linking movie ', p_movie_id, ' to prequel ',
                                   p_prequel_id, ' would create a loop of sequels');
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
            END IF;
            SET v_cur   = (SELECT prequel_id FROM Movie WHERE movie_id = v_cur);
            SET v_steps = v_steps + 1;
        END WHILE;
    END IF;
END$$

-- =============================================================
-- B10. RB2: a showtime lasts at least as long as its movie
--   (end_time - start_time) in minutes >= Movie.duration
--
-- Which operations can break it:
--   INSERT Showtime
--   UPDATE Showtime.movie_id / start_time / end_time
--   UPDATE Movie.duration (a longer movie no longer fits its showtimes)
-- DELETE cannot break it.
-- Why not a CHECK: the duration is stored in another table (Movie).
-- =============================================================
CREATE PROCEDURE sp_check_showtime_duration(
    IN p_movie_id INT,
    IN p_start    DATETIME,
    IN p_end      DATETIME
)
BEGIN
    DECLARE v_duration INT;
    DECLARE v_length   INT;
    DECLARE v_msg      VARCHAR(128);

    -- end <= start is reported by the RB11 CHECK; a missing movie by the FK.
    IF p_end > p_start THEN
        SET v_duration = (SELECT duration FROM Movie WHERE movie_id = p_movie_id);
        SET v_length   = TIMESTAMPDIFF(MINUTE, p_start, p_end);
        IF v_duration IS NOT NULL AND v_length < v_duration THEN
            SET v_msg = CONCAT('RB2: showtime lasts ', v_length, ' min but movie ',
                               p_movie_id, ' runs ', v_duration, ' min');
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
        END IF;
    END IF;
END$$

-- =============================================================
-- B9. RB1: two showtimes in the same room must not overlap
--   s1 <> s2 AND same room  =>  s1.end <= s2.start OR s2.end <= s1.start
-- Back-to-back shows (one ends 20:00, the next starts 20:00) are allowed.
--
-- Which operations can break it:
--   INSERT Showtime
--   UPDATE Showtime.room_id / start_time / end_time
-- DELETE cannot break it; changes to Movie cannot break it.
-- Why not a CHECK: it compares a row with OTHER rows of the same table.
-- p_showtime_id excludes the row itself on UPDATE (0 or NULL on INSERT).
-- =============================================================
CREATE PROCEDURE sp_check_showtime_overlap(
    IN p_showtime_id INT,
    IN p_room_id     INT,
    IN p_start       DATETIME,
    IN p_end         DATETIME
)
BEGIN
    DECLARE v_clash_id INT;
    DECLARE v_msg      VARCHAR(128);

    SET v_clash_id = (
        SELECT showtime_id
        FROM   Showtime
        WHERE  room_id = p_room_id
          AND  showtime_id <> IFNULL(p_showtime_id, 0)
          AND  start_time < p_end
          AND  end_time   > p_start
        ORDER BY start_time
        LIMIT 1
    );

    IF v_clash_id IS NOT NULL THEN
        SELECT CONCAT('RB1: room ', p_room_id, ' already has showtime ', showtime_id, ' from ',
                      DATE_FORMAT(start_time, '%Y-%m-%d %H:%i'), ' to ',
                      DATE_FORMAT(end_time, '%H:%i'))
        INTO   v_msg
        FROM   Showtime
        WHERE  showtime_id = v_clash_id;
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;
END$$

-- -------------------------------------------------------------
-- Movie triggers: B8 (prequel rules) and B10 (duration change)
-- -------------------------------------------------------------
CREATE TRIGGER trg_movie_bi
BEFORE INSERT ON Movie
FOR EACH ROW
BEGIN
    CALL sp_check_movie_prequel(NEW.movie_id, NEW.prequel_id, NEW.release_date);
END$$

CREATE TRIGGER trg_movie_bu
BEFORE UPDATE ON Movie
FOR EACH ROW
BEGIN
    DECLARE v_sequel_id INT;
    DECLARE v_short_id  INT;
    DECLARE v_msg       VARCHAR(128);

    -- B8: this movie's own prequel link
    IF NOT (NEW.prequel_id <=> OLD.prequel_id) OR NEW.release_date <> OLD.release_date THEN
        CALL sp_check_movie_prequel(NEW.movie_id, NEW.prequel_id, NEW.release_date);
    END IF;

    -- B8: moving a prequel's release date after its sequel's
    IF NEW.release_date > OLD.release_date THEN
        SET v_sequel_id = (SELECT movie_id FROM Movie
                           WHERE prequel_id = NEW.movie_id AND release_date < NEW.release_date
                           LIMIT 1);
        IF v_sequel_id IS NOT NULL THEN
            SET v_msg = CONCAT('MOVIE_PREQUEL: movie ', NEW.movie_id, ' cannot be released after its sequel ',
                               v_sequel_id);
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
        END IF;
    END IF;

    -- B10 / RB2: a longer duration must still fit every existing showtime
    IF NEW.duration > OLD.duration THEN
        SET v_short_id = (SELECT showtime_id FROM Showtime
                          WHERE movie_id = NEW.movie_id
                            AND TIMESTAMPDIFF(MINUTE, start_time, end_time) < NEW.duration
                          LIMIT 1);
        IF v_short_id IS NOT NULL THEN
            SET v_msg = CONCAT('RB2: movie ', NEW.movie_id, ' cannot run ', NEW.duration,
                               ' min, showtime ', v_short_id, ' is shorter than that');
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
        END IF;
    END IF;
END$$

-- -------------------------------------------------------------
-- Showtime triggers: B9 (RB1) and B10 (RB2)
-- -------------------------------------------------------------
CREATE TRIGGER trg_showtime_bi
BEFORE INSERT ON Showtime
FOR EACH ROW
BEGIN
    CALL sp_check_showtime_duration(NEW.movie_id, NEW.start_time, NEW.end_time);
    CALL sp_check_showtime_overlap(NEW.showtime_id, NEW.room_id, NEW.start_time, NEW.end_time);
END$$

-- On UPDATE only re-check what the changed columns can break
-- (e.g. changing only subtitle_option re-checks nothing).
CREATE TRIGGER trg_showtime_bu
BEFORE UPDATE ON Showtime
FOR EACH ROW
BEGIN
    IF NEW.movie_id <> OLD.movie_id
       OR NEW.start_time <> OLD.start_time
       OR NEW.end_time <> OLD.end_time THEN
        CALL sp_check_showtime_duration(NEW.movie_id, NEW.start_time, NEW.end_time);
    END IF;

    IF NEW.room_id <> OLD.room_id
       OR NEW.start_time <> OLD.start_time
       OR NEW.end_time <> OLD.end_time THEN
        CALL sp_check_showtime_overlap(NEW.showtime_id, NEW.room_id, NEW.start_time, NEW.end_time);
    END IF;
END$$

DELIMITER ;
