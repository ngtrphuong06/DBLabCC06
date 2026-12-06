import type { RowDataPacket } from 'mysql2';
import { pool } from '../config/db';
import { AppError } from '../middlewares/errorHandler';

type QueryParams = Record<string, string | undefined>;

// The backend only checks the TYPE of each value. Business rules (negative id, unknown booking,
// invalid year...) are deliberately left to MySQL so that SIGNAL messages reach the UI.
function toNullableString(value: unknown): string | null {
  if (typeof value !== 'string') return null;
  const trimmed = value.trim();
  return trimmed === '' ? null : trimmed;
}

function toNullableInt(value: unknown, field: string): number | null {
  const text = toNullableString(typeof value === 'number' ? String(value) : value);
  if (text === null) return null;
  const parsed = Number(text);
  if (!Number.isInteger(parsed)) throw new AppError(400, `${field} must be an integer.`);
  return parsed;
}

function toNullableNumber(value: unknown, field: string): number | null {
  const text = toNullableString(value);
  if (text === null) return null;
  const parsed = Number(text);
  if (Number.isNaN(parsed)) throw new AppError(400, `${field} must be a number.`);
  return parsed;
}

// Values for the filter drop-downs of the report page
export async function getFilters() {
  const [tierRows] = await pool.query<RowDataPacket[]>(
    "SELECT tier_name FROM Membership_tier ORDER BY FIELD(tier_name, 'General', 'U22', 'Elite', 'CGV VIP', 'CGV VVIP')",
  );
  const [regionRows] = await pool.query<RowDataPacket[]>('SELECT DISTINCT region FROM Customer ORDER BY region');
  return {
    success: true,
    data: {
      tiers: tierRows.map((row) => String(row.tier_name)),
      regions: regionRows.map((row) => String(row.region)),
    },
  };
}

// Section 2.3 - procedure 2
export async function getCustomerSpending(query: QueryParams) {
  const year = toNullableInt(query.year, 'Year');
  const tier = toNullableString(query.tier);
  const region = toNullableString(query.region);
  const minSpending = toNullableNumber(query.minSpending, 'Minimum spending');
  const sortOrder = toNullableString(query.sortOrder)?.toUpperCase() ?? null;
  if (sortOrder !== null && sortOrder !== 'ASC' && sortOrder !== 'DESC') {
    throw new AppError(400, 'Sort order must be ASC or DESC.');
  }

  // CALL returns [resultSetRows, okPacket]; the report rows are the first element
  const [results] = await pool.query<RowDataPacket[][]>('CALL sp_customer_spending_report(?, ?, ?, ?, ?)', [
    year,
    tier,
    region,
    minSpending,
    sortOrder,
  ]);
  // The shared pool returns DECIMAL / aggregates as strings, so convert the numeric columns here
  const reportRows = results[0] ?? [];
  const data = reportRows.map((row) => ({
    ...row,
    booking_count: Number(row.booking_count),
    total_spent: Number(row.total_spent),
    avg_booking_value: Number(row.avg_booking_value),
  }));
  return { success: true, data };
}

// Section 2.4 - function 1
export async function getBookingPoints(rawBookingId: string) {
  const bookingId = toNullableInt(rawBookingId, 'Booking ID');
  if (bookingId === null) throw new AppError(400, 'Booking ID is required.');

  const [rows] = await pool.query<RowDataPacket[]>('SELECT fn_calc_booking_points(?) AS points', [bookingId]);
  return { success: true, data: { bookingId, points: Number(rows[0]?.points ?? 0) } };
}

// Demo only: closes a year (this CHANGES tiers and current_year_spending of every customer)
export async function runAnnualReview(body: { year?: unknown } | null | undefined) {
  const year = toNullableInt(body?.year, 'Year');
  await pool.query('CALL sp_annual_membership_review(?)', [year]);
  const [rows] = await pool.query<RowDataPacket[]>('SELECT COUNT(*) AS customers FROM Customer');
  return {
    success: true,
    data: { year, customers: Number(rows[0]?.customers ?? 0), message: `Annual membership review for ${year} finished.` },
  };
}