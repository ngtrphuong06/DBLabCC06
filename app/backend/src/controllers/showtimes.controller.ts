import type { RowDataPacket } from "mysql2";
import { pool } from "../config/db";
import { AppError } from "../middlewares/errorHandler";

// Spec 3.1 & 3.2:
//   - Writes (INSERT / UPDATE / DELETE) call section 2.1 procedures (sp_insert/update/delete_showtime).
//   - List retrieval calls section 2.3 procedure 1 (sp_list_showtimes).
//   - Occupancy lookup calls section 2.4 function 2 (fn_room_occupancy_rate).

export interface ShowtimeInput {
  movie_id: number | null;
  room_id: number | null;
  start_time: string | null;
  end_time: string | null;
  presentation_format: string | null;
  subtitle_option: string | null;
}

export interface ShowtimeFilters {
  cinema?: string;
  movie_id?: string;
  date?: string;
  scope?: string;
  q?: string;
  format?: string;
  sort_by?: string;
  sort_dir?: string;
}

const DATETIME_INPUT = /^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}(:\d{2})?$/;
const ALLOWED_SCOPES = new Set(["upcoming", "past", "all"]);
const ALLOWED_SORT_BY = new Set([
  "start_time",
  "title",
  "cinema_name",
  "slot_minutes",
  "occupancy_rate",
]);
const ALLOWED_SORT_DIR = new Set(["ASC", "DESC"]);

// "2026-12-20T19:00" (HTML datetime-local) -> "2026-12-20 19:00:00" (MySQL DATETIME)
function toMysqlDatetime(value: unknown, field: string): string | null {
  if (value === null || value === undefined || value === "") return null;
  if (typeof value !== "string" || !DATETIME_INPUT.test(value)) {
    throw new AppError(400, `${field} must be a date and time like 2026-12-20 19:00`);
  }
  const s = value.replace("T", " ");
  return s.length === 16 ? `${s}:00` : s;
}

function toId(value: unknown, field: string): number | null {
  if (value === null || value === undefined || value === "") return null;
  const n = Number(value);
  if (!Number.isInteger(n) || n <= 0) {
    throw new AppError(400, `${field} must be a positive whole number`);
  }
  return n;
}

function toText(value: unknown, field: string, maxLen: number): string | null {
  if (value === null || value === undefined) return null;
  if (typeof value !== "string") {
    throw new AppError(400, `${field} must be text`);
  }
  if (value.trim().length > maxLen) {
    throw new AppError(400, `${field} must be at most ${maxLen} characters`);
  }
  return value;
}

export interface ShowtimeRow {
  showtime_id: number;
  movie_id: number;
  title: string;
  duration: number;
  age_rating: string;
  room_id: number;
  room_name: string;
  room_type: string;
  capacity: number;
  cinema_name: string;
  city: string;
  start_time: string;
  end_time: string;
  slot_minutes: number;
  presentation_format: string;
  subtitle_option: string | null;
  has_started: number;
  booking_count: number;
  sold_seats: number;
  available_seats: number;
  occupancy_rate: number;
}

function normalizeShowtimeRow(row: RowDataPacket): ShowtimeRow {
  return {
    showtime_id: Number(row.showtime_id),
    movie_id: Number(row.movie_id),
    title: String(row.title ?? ""),
    duration: Number(row.duration),
    age_rating: String(row.age_rating ?? ""),
    room_id: Number(row.room_id),
    room_name: String(row.room_name ?? ""),
    room_type: String(row.room_type ?? ""),
    capacity: Number(row.capacity),
    cinema_name: String(row.cinema_name ?? ""),
    city: String(row.city ?? ""),
    start_time: String(row.start_time ?? ""),
    end_time: String(row.end_time ?? ""),
    slot_minutes: Number(row.slot_minutes),
    presentation_format: String(row.presentation_format ?? ""),
    subtitle_option: row.subtitle_option == null ? null : String(row.subtitle_option),
    has_started: Number(row.has_started),
    booking_count: Number(row.booking_count ?? 0),
    sold_seats: Number(row.sold_seats ?? 0),
    available_seats: Number(row.available_seats ?? 0),
    occupancy_rate: Number(row.occupancy_rate ?? 0),
  };
}

// Shape and type checks only. The business rules (overlap, duration, release
// date, room type, ...) are left to the procedures, which return precise messages.
export function parseShowtimeInput(body: unknown): ShowtimeInput {
  const b = (body ?? {}) as Record<string, unknown>;
  return {
    movie_id: toId(b.movie_id, "movie_id"),
    room_id: toId(b.room_id, "room_id"),
    start_time: toMysqlDatetime(b.start_time, "start_time"),
    end_time: toMysqlDatetime(b.end_time, "end_time"),
    presentation_format: toText(b.presentation_format, "presentation_format", 30),
    subtitle_option: toText(b.subtitle_option, "subtitle_option", 50),
  };
}

const SELECT_SHOWTIME = `
  SELECT s.showtime_id, s.movie_id, m.title, m.duration, m.age_rating,
         s.room_id, r.room_name, r.room_type, r.capacity, r.cinema_name, c.city,
         s.start_time, s.end_time,
         TIMESTAMPDIFF(MINUTE, s.start_time, s.end_time) AS slot_minutes,
         s.presentation_format, s.subtitle_option,
         (s.start_time <= NOW()) AS has_started,
         (SELECT COUNT(*) FROM Booking b WHERE b.showtime_id = s.showtime_id) AS booking_count,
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
  JOIN Cinema c         ON c.cinema_name = r.cinema_name`;

export async function listShowtimes(f: ShowtimeFilters) {
  const cinema = f.cinema?.trim() || null;
  const movieId = f.movie_id ? toId(f.movie_id, "movie_id") : null;

  let showDate: string | null = null;
  if (f.date && f.date.trim() !== "") {
    const trimmed = f.date.trim();
    if (!/^\d{4}-\d{2}-\d{2}$/.test(trimmed)) {
      throw new AppError(400, "date must look like 2026-12-20");
    }
    showDate = trimmed;
  }

  const scope = f.scope?.trim().toLowerCase() || "all";
  if (!ALLOWED_SCOPES.has(scope)) {
    throw new AppError(400, "scope must be upcoming, past, or all");
  }

  const search = f.q?.trim() || null;
  const format = f.format?.trim() || null;

  const sortBy = f.sort_by?.trim() || "start_time";
  if (!ALLOWED_SORT_BY.has(sortBy)) {
    throw new AppError(400, "Invalid sort_by column");
  }

  const sortDir = (f.sort_dir?.trim() || "ASC").toUpperCase();
  if (!ALLOWED_SORT_DIR.has(sortDir)) {
    throw new AppError(400, "sort_dir must be ASC or DESC");
  }

  // Section 2.3 - Procedure 1
  const [results] = await pool.query<RowDataPacket[][]>(
    "CALL sp_list_showtimes(?, ?, ?, ?, ?, ?, ?, ?)",
    [cinema, movieId, showDate, scope, search, format, sortBy, sortDir],
  );
  const rows = results[0] ?? [];
  return rows.map(normalizeShowtimeRow);
}

export async function getShowtime(id: number) {
  const [rows] = await pool.query<RowDataPacket[]>(`${SELECT_SHOWTIME} WHERE s.showtime_id = ?`, [id]);
  if (!rows[0]) throw new AppError(404, `Showtime ${id} does not exist`);
  return normalizeShowtimeRow(rows[0]);
}

export async function getShowtimeOccupancy(rawId: string) {
  const text = rawId?.trim() ?? "";
  if (text === "" || !/^-?\d+$/.test(text)) {
    throw new AppError(400, "showtime_id must be an integer");
  }
  const showtimeId = Number(text);

  // Business validation (<= 0 or missing showtime) is intentionally left to
  // fn_room_occupancy_rate so MySQL SIGNAL messages surface directly in the UI.
  const [occRows] = await pool.query<RowDataPacket[]>(
    "SELECT fn_room_occupancy_rate(?) AS occupancy_rate",
    [showtimeId],
  );
  const detail = await getShowtime(showtimeId);

  return {
    showtime_id: showtimeId,
    occupancy_rate: Number(occRows[0]?.occupancy_rate ?? 0),
    title: String(detail.title ?? ""),
    cinema_name: String(detail.cinema_name ?? ""),
    room_name: String(detail.room_name ?? ""),
    sold_seats: Number(detail.sold_seats ?? 0),
    available_seats: Number(detail.available_seats ?? 0),
  };
}

export async function createShowtime(input: ShowtimeInput) {
  // The OUT parameter lives in a session variable, so CALL and SELECT
  // must use the same connection.
  const conn = await pool.getConnection();
  try {
    await conn.query("CALL sp_insert_showtime(?, ?, ?, ?, ?, ?, @new_id)", [
      input.movie_id, input.room_id, input.start_time, input.end_time,
      input.presentation_format, input.subtitle_option,
    ]);
    const [rows] = await conn.query<RowDataPacket[]>("SELECT @new_id AS id");
    return getShowtime(Number(rows[0]?.id));
  } finally {
    conn.release();
  }
}

export async function updateShowtime(id: number, input: ShowtimeInput) {
  await pool.query("CALL sp_update_showtime(?, ?, ?, ?, ?, ?, ?)", [
    id, input.movie_id, input.room_id, input.start_time, input.end_time,
    input.presentation_format, input.subtitle_option,
  ]);
  return getShowtime(id);
}

export async function deleteShowtime(id: number) {
  await pool.query("CALL sp_delete_showtime(?)", [id]);
  return { message: `Showtime ${id} deleted` };
}

export function parseId(value: unknown): number {
  const id = toId(value, "showtime id");
  if (id === null) throw new AppError(400, "showtime id is required");
  return id;
}
