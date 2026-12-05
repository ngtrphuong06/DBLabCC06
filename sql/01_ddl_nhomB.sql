-- =============================================================
-- Part B (group B): Cinemas, rooms, seats, movies, showtimes
-- Runs before group A and C files: they reference these tables.
-- Run with the mysql command line, not the VS Code extension.
-- =============================================================

-- Drop in reverse dependency order so the file can be re-run.
-- Children first (Showtime, Seat, multivalued tables), parents last.
-- Note: once group A and C tables exist they reference these tables,
-- so run_all.sql should drop and recreate the whole database instead.
DROP TABLE IF EXISTS Showtime;
DROP TABLE IF EXISTS Movie_genre;
DROP TABLE IF EXISTS Movie_cast_member;
DROP TABLE IF EXISTS Movie_director;
DROP TABLE IF EXISTS Movie;
DROP TABLE IF EXISTS Seat;
DROP TABLE IF EXISTS Screening_room;
DROP TABLE IF EXISTS Cinema;

-- -------------------------------------------------------------
-- B1. Cinema
-- -------------------------------------------------------------
CREATE TABLE Cinema (
    cinema_name              VARCHAR(100) NOT NULL,
    hotline                  VARCHAR(15)  NOT NULL,
    fax_number               VARCHAR(15)  NULL,
    level                    VARCHAR(50)  NULL,
    building                 VARCHAR(100) NULL,
    street_number_and_street VARCHAR(150) NOT NULL,
    ward                     VARCHAR(50)  NOT NULL,
    district                 VARCHAR(50)  NOT NULL,
    city                     VARCHAR(50)  NOT NULL,

    CONSTRAINT pk_cinema PRIMARY KEY (cinema_name),

    -- Hotline: 8 to 11 digits (e.g. 19006017, 02838123456)
    CONSTRAINT chk_cinema_hotline
        CHECK (REGEXP_LIKE(hotline, '^[0-9]{8,11}$')),

    -- Fax is optional. A NULL fax makes the check UNKNOWN, which MySQL lets pass
    CONSTRAINT chk_cinema_fax
        CHECK (REGEXP_LIKE(fax_number, '^[0-9]{8,11}$')),

    -- Required text must not be only spaces
    CONSTRAINT chk_cinema_name_not_blank     CHECK (TRIM(cinema_name) <> ''),
    CONSTRAINT chk_cinema_street_not_blank   CHECK (TRIM(street_number_and_street) <> ''),
    CONSTRAINT chk_cinema_ward_not_blank     CHECK (TRIM(ward) <> ''),
    CONSTRAINT chk_cinema_district_not_blank CHECK (TRIM(district) <> ''),
    CONSTRAINT chk_cinema_city_not_blank     CHECK (TRIM(city) <> '')
);

-- -------------------------------------------------------------
-- B2. Screening_room
-- capacity is DERIVED (= number of seats). Triggers on Seat keep it
-- up to date (B7), so it starts at 0 and is never typed by hand.
-- -------------------------------------------------------------
CREATE TABLE Screening_room (
    room_id      INT          NOT NULL AUTO_INCREMENT,
    cinema_name  VARCHAR(100) NOT NULL,
    room_name    VARCHAR(50)  NOT NULL,
    room_type    VARCHAR(50)  NOT NULL,
    capacity     INT          NOT NULL DEFAULT 0,

    CONSTRAINT pk_screening_room PRIMARY KEY (room_id),

    -- Room name is unique within its cinema (other cinemas may reuse it)
    CONSTRAINT uq_room_cinema_name UNIQUE (cinema_name, room_name),

    -- RESTRICT: a cinema that still has rooms cannot be deleted.
    -- CASCADE on update: renaming a cinema carries over to its rooms.
    CONSTRAINT fk_room_cinema FOREIGN KEY (cinema_name)
        REFERENCES Cinema (cinema_name)
        ON DELETE RESTRICT ON UPDATE CASCADE,

    CONSTRAINT chk_room_name_not_blank CHECK (TRIM(room_name) <> ''),
    CONSTRAINT chk_room_type_not_blank CHECK (TRIM(room_type) <> ''),
    CONSTRAINT chk_room_capacity       CHECK (capacity >= 0)
);

-- -------------------------------------------------------------
-- B3. Seat (weak entity of Screening_room)
-- Seat code (e.g. A10) is flattened into seat_row + seat_number.
-- -------------------------------------------------------------
CREATE TABLE Seat (
    room_id      INT     NOT NULL,
    seat_row     CHAR(1) NOT NULL,
    seat_number  INT     NOT NULL,
    type         ENUM('Standard', 'VIP', 'Sweetbox')  NOT NULL,
    status       ENUM('Available', 'Unavailable')     NOT NULL DEFAULT 'Available',

    CONSTRAINT pk_seat PRIMARY KEY (room_id, seat_row, seat_number),

    -- CASCADE: seats cannot exist without their room.
    -- A seat that already has tickets still blocks the delete (Ticket FK).
    CONSTRAINT fk_seat_room FOREIGN KEY (room_id)
        REFERENCES Screening_room (room_id)
        ON DELETE CASCADE ON UPDATE CASCADE,

    -- Row is one capital letter. Match type c = case-sensitive,
    -- otherwise the default collation would accept a lowercase a.
    CONSTRAINT chk_seat_row
        CHECK (REGEXP_LIKE(seat_row, '^[A-Z]$', 'c')),
    CONSTRAINT chk_seat_number
        CHECK (seat_number BETWEEN 1 AND 50)
);

-- -------------------------------------------------------------
-- B4. Movie
-- prequel_id implements the recursive sequel_to relationship (1:1).
-- The rules "not its own prequel / prequel released first / no loops"
-- cannot be CHECKs (MySQL error 3818 on AUTO_INCREMENT columns,
-- and they compare different rows), so they are triggers (B8).
-- -------------------------------------------------------------
CREATE TABLE Movie (
    movie_id      INT          NOT NULL AUTO_INCREMENT,
    title         VARCHAR(200) NOT NULL,
    duration      INT          NOT NULL,
    release_date  DATE         NOT NULL,
    age_rating    ENUM('P', 'K', 'T13', 'T16', 'T18') NOT NULL,
    language      VARCHAR(50)  NOT NULL,
    summary       TEXT         NULL,
    poster_url    VARCHAR(255) NULL,
    trailer_url   VARCHAR(255) NULL,
    prequel_id    INT          NULL,

    CONSTRAINT pk_movie PRIMARY KEY (movie_id),

    -- 1:1 sequel_to: a movie is the prequel of at most one movie
    CONSTRAINT uq_movie_prequel UNIQUE (prequel_id),

    -- Deleting a prequel just unlinks its sequel
    CONSTRAINT fk_movie_prequel FOREIGN KEY (prequel_id)
        REFERENCES Movie (movie_id)
        ON DELETE SET NULL ON UPDATE CASCADE,

    CONSTRAINT chk_movie_title_not_blank    CHECK (TRIM(title) <> ''),
    CONSTRAINT chk_movie_language_not_blank CHECK (TRIM(language) <> ''),
    -- Duration in minutes, between 1 minute and 10 hours
    CONSTRAINT chk_movie_duration           CHECK (duration BETWEEN 1 AND 600),
    CONSTRAINT chk_movie_poster_url         CHECK (poster_url LIKE 'http%'),
    CONSTRAINT chk_movie_trailer_url        CHECK (trailer_url LIKE 'http%')
);

-- -------------------------------------------------------------
-- B5. Multivalued attributes of Movie: directors, cast, genres
-- Each value is one row. CASCADE: they disappear with the movie.
-- -------------------------------------------------------------
CREATE TABLE Movie_director (
    movie_id       INT          NOT NULL,
    director_name  VARCHAR(100) NOT NULL,

    CONSTRAINT pk_movie_director PRIMARY KEY (movie_id, director_name),
    CONSTRAINT fk_movie_director_movie FOREIGN KEY (movie_id)
        REFERENCES Movie (movie_id)
        ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT chk_director_name_not_blank CHECK (TRIM(director_name) <> '')
);

CREATE TABLE Movie_cast_member (
    movie_id          INT          NOT NULL,
    cast_member_name  VARCHAR(100) NOT NULL,

    CONSTRAINT pk_movie_cast_member PRIMARY KEY (movie_id, cast_member_name),
    CONSTRAINT fk_movie_cast_movie FOREIGN KEY (movie_id)
        REFERENCES Movie (movie_id)
        ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT chk_cast_member_name_not_blank CHECK (TRIM(cast_member_name) <> '')
);

CREATE TABLE Movie_genre (
    movie_id  INT         NOT NULL,
    genre     VARCHAR(50) NOT NULL,

    CONSTRAINT pk_movie_genre PRIMARY KEY (movie_id, genre),
    CONSTRAINT fk_movie_genre_movie FOREIGN KEY (movie_id)
        REFERENCES Movie (movie_id)
        ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT chk_genre_not_blank CHECK (TRIM(genre) <> '')
);

-- -------------------------------------------------------------
-- B6. Showtime
-- start_time / end_time are full DATETIMEs (no separate show_date),
-- so a show that runs past midnight is stored correctly.
-- RB1 (no overlap in a room) and RB2 (long enough for the movie)
-- compare rows / tables, so they are triggers (B9, B10).
-- -------------------------------------------------------------
CREATE TABLE Showtime (
    showtime_id          INT         NOT NULL AUTO_INCREMENT,
    movie_id             INT         NOT NULL,
    room_id              INT         NOT NULL,
    start_time           DATETIME    NOT NULL,
    end_time             DATETIME    NOT NULL,
    presentation_format  VARCHAR(30) NOT NULL,
    subtitle_option      VARCHAR(50) NULL,

    CONSTRAINT pk_showtime PRIMARY KEY (showtime_id),

    -- RESTRICT: a movie or room with scheduled shows cannot be deleted
    CONSTRAINT fk_showtime_movie FOREIGN KEY (movie_id)
        REFERENCES Movie (movie_id)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_showtime_room FOREIGN KEY (room_id)
        REFERENCES Screening_room (room_id)
        ON DELETE RESTRICT ON UPDATE CASCADE,

    -- RB11: a show ends after it starts
    CONSTRAINT chk_showtime_end_after_start CHECK (end_time > start_time),
    CONSTRAINT chk_showtime_format_not_blank CHECK (TRIM(presentation_format) <> ''),

    -- Speeds up the RB1 overlap search (same room, nearby times)
    INDEX idx_showtime_room_start (room_id, start_time)
);
