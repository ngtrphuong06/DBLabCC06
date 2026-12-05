import type { RowDataPacket } from "mysql2";
import { pool } from "../config/db";
import { AppError } from "../middlewares/errorHandler";

// Spec 3.1: every INSERT / UPDATE / DELETE on Showtime goes through the
// stored procedures of section 2.1 (sql/routines/01_sp_nhomB.sql).
// Reads are plain SELECTs for the screen's own list and dropdowns.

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
}

const DATETIME_INPUT = /^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}(:\d{2})?$/;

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

function toText(value: unknown): string | null {
  if (value === null || value === undefined) return null;
  return String(value);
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
    presentation_format: toText(b.presentation_format),
    subtitle_option: toText(b.subtitle_option),
  };
}

const SELECT_SHOWTIME = `
  SELECT s.showtime_id, s.movie_id, m.title, m.duration, m.age_rating,
         s.room_id, r.room_name, r.room_type, r.capacity, r.cinema_name, c.city,
         s.start_time, s.end_time,
         TIMESTAMPDIFF(MINUTE, s.start_time, s.end_time) AS slot_minutes,
         s.presentation_format, s.subtitle_option,
         (s.start_time <= NOW()) AS has_started
  FROM Showtime s
  JOIN Movie m          ON m.movie_id = s.movie_id
  JOIN Screening_room r ON r.room_id = s.room_id
  JOIN Cinema c         ON c.cinema_name = r.cinema_name`;

export async function listShowtimes(f: ShowtimeFilters) {
  const where: string[] = [];
  const params: unknown[] = [];

  if (f.cinema) { where.push("r.cinema_name = ?"); params.push(f.cinema); }
  if (f.movie_id) { where.push("s.movie_id = ?"); params.push(toId(f.movie_id, "movie_id")); }
  if (f.date) {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(f.date)) throw new AppError(400, "date must look like 2026-12-20");
    where.push("DATE(s.start_time) = ?");
    params.push(f.date);
  }
  if (f.scope === "upcoming") where.push("s.start_time > NOW()");
  if (f.scope === "past") where.push("s.start_time <= NOW()");
  if (f.q && f.q.trim()) { where.push("m.title LIKE ?"); params.push(`%${f.q.trim()}%`); }

  const sql = `${SELECT_SHOWTIME}
    ${where.length ? "WHERE " + where.join(" AND ") : ""}
    ORDER BY s.start_time, s.room_id`;
  const [rows] = await pool.query<RowDataPacket[]>(sql, params);
  return rows;
}

export async function getShowtime(id: number) {
  const [rows] = await pool.query<RowDataPacket[]>(`${SELECT_SHOWTIME} WHERE s.showtime_id = ?`, [id]);
  if (!rows[0]) throw new AppError(404, `Showtime ${id} does not exist`);
  return rows[0];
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
