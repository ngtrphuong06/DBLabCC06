import mysql from 'mysql2/promise';

// Raw mysql2 connection pool (no ORM). Bun loads .env automatically.
export const pool = mysql.createPool({
  host: process.env.DB_HOST ?? '127.0.0.1',
  port: Number(process.env.DB_PORT ?? 3306),
  user: process.env.DB_USER ?? 'root',
  password: process.env.DB_PASSWORD ?? '',
  database: process.env.DB_NAME ?? 'cgv_test_nhomA',
  waitForConnections: true,
  connectionLimit: 10,
  decimalNumbers: true, // DECIMAL columns are returned as JS numbers instead of strings
  dateStrings: true, // DATETIME columns are returned as 'YYYY-MM-DD HH:MM:SS' strings (no timezone shift)
});