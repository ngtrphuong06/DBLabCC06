import { Elysia } from "elysia";
import type { RowDataPacket } from "mysql2";
import { pool } from "../config/db";

// Lookup data for dropdowns (movie, room, cinema pickers).
export const metadataRoutes = new Elysia({ prefix: "/api/metadata" })
  .get("/movies", async () => {
    const [rows] = await pool.query<RowDataPacket[]>(
      `SELECT movie_id, title, duration, release_date, age_rating, language
       FROM Movie ORDER BY title`,
    );
    return rows;
  })
  .get("/rooms", async () => {
    const [rows] = await pool.query<RowDataPacket[]>(
      `SELECT r.room_id, r.cinema_name, r.room_name, r.room_type, r.capacity, c.city
       FROM Screening_room r JOIN Cinema c ON c.cinema_name = r.cinema_name
       ORDER BY c.city, r.cinema_name, r.room_name`,
    );
    return rows;
  })
  .get("/customers", async () => {
    const [rows] = await pool.query<RowDataPacket[]>(
      `SELECT c.account_id, ua.full_name, c.tier_name
       FROM Customer c
       JOIN User_account ua ON ua.account_id = c.account_id
       ORDER BY c.account_id ASC`,
    );
    return rows;
  })
  .get("/cinemas", async () => {
    const [rows] = await pool.query<RowDataPacket[]>(
      `SELECT cinema_name, city FROM Cinema ORDER BY city, cinema_name`,
    );
    return rows;
  });
  
