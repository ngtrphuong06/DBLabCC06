-- =============================================================
-- Part D (group D - Nguyen Truc Phuong): ROUTINES
--   1) fn_room_occupancy_rate : Section 2.4 - Function 2
--        Computes the seat occupancy percentage (0.00..100.00) of a
--        showtime over its room's sellable (Available) seats using a
--        cursor, LOOP, IF validation, and SQL queries.
--   2) sp_list_showtimes      : Section 2.3 - Procedure 1
--        Pure SELECT query joining Showtime (section 2.1 table), Movie,
--        Screening_room, and Cinema with WHERE filters and ORDER BY.
--
-- Depends on: sql/01_ddl_nhomB.sql, sql/02_ddl_nhomA.sql, sql/03_ddl_nhomC.sql
-- Run with the mysql command line (uses DELIMITER).
-- =============================================================

DROP PROCEDURE IF EXISTS sp_list_showtimes;
DROP FUNCTION IF EXISTS fn_room_occupancy_rate;

DELIMITER $$

-- -------------------------------------------------------------
-- 1) Section 2.4 - Function 2: fn_room_occupancy_rate(p_showtime_id)
--    Returns percentage (0.00 .. 100.00) of Available seats in the
--    showtime's room that have a non-cancelled Ticket for that showtime.
--    Uses:
--      - Input validation via IF + SQL query + SIGNAL SQLSTATE '45000'
--      - Cursor + LOOP + nested IF over all Seat rows of the room
-- -------------------------------------------------------------
CREATE FUNCTION fn_room_occupancy_rate(p_showtime_id INT)
RETURNS DECIMAL(5, 2)
NOT DETERMINISTIC
READS SQL DATA
BEGIN
    DECLARE v_done           BOOLEAN DEFAULT FALSE;
    DECLARE v_room_id        INT     DEFAULT NULL;
    DECLARE v_seat_status    VARCHAR(20);
    DECLARE v_is_sold        TINYINT DEFAULT 0;
    DECLARE v_sellable_seats INT     DEFAULT 0;
    DECLARE v_sold_seats     INT     DEFAULT 0;
    DECLARE v_msg            VARCHAR(128);

    DECLARE cur_room_seats CURSOR FOR
        SELECT
            st.status,
            EXISTS (
                SELECT 1
                FROM Ticket t
                JOIN Booking b ON b.booking_id = t.booking_id
                WHERE b.showtime_id = p_showtime_id
                  AND t.room_id     = st.room_id
                  AND t.seat_row    = st.seat_row
                  AND t.seat_number = st.seat_number
                  AND t.status     <> 'Cancelled'
            ) AS is_sold
        FROM Seat st
        WHERE st.room_id = v_room_id;

    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = TRUE;

    -- Input validation
    IF p_showtime_id IS NULL OR p_showtime_id <= 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'OCCUPANCY: showtime_id must be a positive integer.';
    END IF;

    SELECT room_id
    INTO v_room_id
    FROM Showtime
    WHERE showtime_id = p_showtime_id;

    IF v_room_id IS NULL THEN
        SET v_msg = CONCAT('OCCUPANCY: showtime ', p_showtime_id, ' does not exist.');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    SET v_done = FALSE;

    -- Iterate all seats in the room via cursor and count sellable vs sold seats
    OPEN cur_room_seats;
    seat_loop: LOOP
        FETCH cur_room_seats INTO v_seat_status, v_is_sold;
        IF v_done THEN
            LEAVE seat_loop;
        END IF;

        IF v_seat_status = 'Available' THEN
            SET v_sellable_seats = v_sellable_seats + 1;
            IF v_is_sold = 1 THEN
                SET v_sold_seats = v_sold_seats + 1;
            END IF;
        END IF;
    END LOOP;
    CLOSE cur_room_seats;

    IF v_sellable_seats = 0 THEN
        RETURN 0.00;
    END IF;

    RETURN ROUND((v_sold_seats * 100.0) / v_sellable_seats, 2);
END$$

-- -------------------------------------------------------------
-- 2) Section 2.3 - Procedure 1: sp_list_showtimes
--    Pure retrieval procedure joining Showtime (2.1 table), Movie,
--    Screening_room, and Cinema with dynamic WHERE and ORDER BY.
--    Pass NULL or empty string to ignore any filter parameter.
-- -------------------------------------------------------------
CREATE PROCEDURE sp_list_showtimes(
    IN p_cinema_name         VARCHAR(100),
    IN p_movie_id            INT,
    IN p_show_date           DATE,
    IN p_scope               VARCHAR(10),
    IN p_search              VARCHAR(200),
    IN p_presentation_format VARCHAR(30),
    IN p_sort_by             VARCHAR(30),
    IN p_sort_dir            VARCHAR(4)
)
READS SQL DATA
BEGIN
    SELECT
        sub.showtime_id,
        sub.movie_id,
        sub.title,
        sub.duration,
        sub.age_rating,
        sub.room_id,
        sub.room_name,
        sub.room_type,
        sub.capacity,
        sub.cinema_name,
        sub.city,
        sub.start_time,
        sub.end_time,
        sub.slot_minutes,
        sub.presentation_format,
        sub.subtitle_option,
        sub.has_started,
        sub.booking_count,
        sub.sold_seats,
        sub.available_seats,
        sub.occupancy_rate
    FROM (
        SELECT
            s.showtime_id,
            s.movie_id,
            m.title,
            m.duration,
            m.age_rating,
            s.room_id,
            r.room_name,
            r.room_type,
            r.capacity,
            r.cinema_name,
            c.city,
            s.start_time,
            s.end_time,
            TIMESTAMPDIFF(MINUTE, s.start_time, s.end_time) AS slot_minutes,
            s.presentation_format,
            s.subtitle_option,
            (s.start_time <= NOW()) AS has_started,
            (SELECT COUNT(*)
             FROM Booking b
             WHERE b.showtime_id = s.showtime_id) AS booking_count,
            (SELECT COUNT(*)
             FROM Ticket t
             JOIN Booking b ON b.booking_id = t.booking_id
             WHERE b.showtime_id = s.showtime_id
               AND t.status <> 'Cancelled') AS sold_seats,
            (SELECT COUNT(*)
             FROM Seat st
             WHERE st.room_id = s.room_id
               AND st.status = 'Available') AS available_seats,
            fn_room_occupancy_rate(s.showtime_id) AS occupancy_rate
        FROM Showtime s
        JOIN Movie m          ON m.movie_id = s.movie_id
        JOIN Screening_room r ON r.room_id = s.room_id
        JOIN Cinema c         ON c.cinema_name = r.cinema_name
        WHERE (NULLIF(TRIM(p_cinema_name), '') IS NULL OR r.cinema_name = TRIM(p_cinema_name))
          AND (p_movie_id IS NULL OR s.movie_id = p_movie_id)
          AND (p_show_date IS NULL OR DATE(s.start_time) = p_show_date)
          AND (
              CASE LOWER(COALESCE(NULLIF(TRIM(p_scope), ''), 'all'))
                  WHEN 'upcoming' THEN s.start_time > NOW()
                  WHEN 'past'     THEN s.start_time <= NOW()
                  ELSE TRUE
              END
          )
          AND (
              NULLIF(TRIM(p_search), '') IS NULL
              OR m.title LIKE CONCAT('%', TRIM(p_search), '%')
              OR r.cinema_name LIKE CONCAT('%', TRIM(p_search), '%')
              OR r.room_name LIKE CONCAT('%', TRIM(p_search), '%')
          )
          AND (NULLIF(TRIM(p_presentation_format), '') IS NULL OR s.presentation_format = TRIM(p_presentation_format))
    ) AS sub
    ORDER BY
        CASE WHEN COALESCE(NULLIF(TRIM(p_sort_by), ''), 'start_time') = 'title'
              AND UPPER(COALESCE(NULLIF(TRIM(p_sort_dir), ''), 'ASC')) = 'ASC'  THEN sub.title END ASC,
        CASE WHEN COALESCE(NULLIF(TRIM(p_sort_by), ''), 'start_time') = 'title'
              AND UPPER(COALESCE(NULLIF(TRIM(p_sort_dir), ''), 'ASC')) = 'DESC' THEN sub.title END DESC,
        CASE WHEN COALESCE(NULLIF(TRIM(p_sort_by), ''), 'start_time') = 'cinema_name'
              AND UPPER(COALESCE(NULLIF(TRIM(p_sort_dir), ''), 'ASC')) = 'ASC'  THEN sub.cinema_name END ASC,
        CASE WHEN COALESCE(NULLIF(TRIM(p_sort_by), ''), 'start_time') = 'cinema_name'
              AND UPPER(COALESCE(NULLIF(TRIM(p_sort_dir), ''), 'ASC')) = 'DESC' THEN sub.cinema_name END DESC,
        CASE WHEN COALESCE(NULLIF(TRIM(p_sort_by), ''), 'start_time') = 'slot_minutes'
              AND UPPER(COALESCE(NULLIF(TRIM(p_sort_dir), ''), 'ASC')) = 'ASC'  THEN sub.slot_minutes END ASC,
        CASE WHEN COALESCE(NULLIF(TRIM(p_sort_by), ''), 'start_time') = 'slot_minutes'
              AND UPPER(COALESCE(NULLIF(TRIM(p_sort_dir), ''), 'ASC')) = 'DESC' THEN sub.slot_minutes END DESC,
        CASE WHEN COALESCE(NULLIF(TRIM(p_sort_by), ''), 'start_time') = 'occupancy_rate'
              AND UPPER(COALESCE(NULLIF(TRIM(p_sort_dir), ''), 'ASC')) = 'ASC'  THEN sub.occupancy_rate END ASC,
        CASE WHEN COALESCE(NULLIF(TRIM(p_sort_by), ''), 'start_time') = 'occupancy_rate'
              AND UPPER(COALESCE(NULLIF(TRIM(p_sort_dir), ''), 'ASC')) = 'DESC' THEN sub.occupancy_rate END DESC,
        CASE WHEN COALESCE(NULLIF(TRIM(p_sort_by), ''), 'start_time') = 'start_time'
              AND UPPER(COALESCE(NULLIF(TRIM(p_sort_dir), ''), 'ASC')) = 'DESC' THEN sub.start_time END DESC,
        sub.start_time ASC,
        sub.room_id ASC;
END$$

DELIMITER ;
