import mysql from "mysql2/promise";

const host = process.env.DB_HOST ?? "127.0.0.1";
const isLocalHost = ["127.0.0.1", "localhost", "::1"].includes(host);

// Bun loads app/backend/.env automatically (copy .env.example to .env and set DB_PASSWORD).
export const pool = mysql.createPool({
  host,
  // MySQL 8 logs in with caching_sha2_password, which needs the server's RSA key
  // when the connection has no TLS. Fetching that key is only safe when nobody can
  // sit between the app and MySQL, so it is allowed for a local server only.
  allowPublicKeyRetrieval: isLocalHost,
  port: Number(process.env.DB_PORT ?? 3306),  
  user: process.env.DB_USER ?? "root",
  password: process.env.DB_PASSWORD ?? "",
  database: process.env.DB_NAME ?? "cgv_booking_system",
  charset: "utf8mb4",
  waitForConnections: true,
  connectionLimit: 10,
  // Return DATETIME/DATE as plain strings ("2026-12-12 19:00:00") instead of JS Dates,
  // so no timezone shifting happens between MySQL, the API and the browser.
  dateStrings: true,
});
