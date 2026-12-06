import { pool } from "../config/db";
import type { RowDataPacket } from "mysql2";

export const getVouchers = async ({ query }: { query: Record<string, string | undefined> }) => {
  const { search = "", status = "ALL", sort = "valid_to_desc" } = query;

  let sql = `
    SELECT
      v.voucher_code,
      v.discount_amount,
      v.discount_percentage,
      v.min_order_value,
      v.valid_from,
      v.valid_to,
      v.account_id,
      ua.full_name AS owner_name,
      b.booking_id AS used_in_booking_id,
      CASE
        WHEN b.booking_id IS NOT NULL THEN 'USED'
        WHEN NOW() < v.valid_from THEN 'UPCOMING'
        WHEN NOW() > v.valid_to THEN 'EXPIRED'
        ELSE 'ACTIVE'
      END AS computed_status
    FROM Voucher v
    LEFT JOIN Customer c ON v.account_id = c.account_id
    LEFT JOIN User_account ua ON c.account_id = ua.account_id
    LEFT JOIN Booking b ON b.voucher_code = v.voucher_code
    WHERE 1 = 1
  `;
  const params: unknown[] = [];

  if (search.trim()) {
    sql += ` AND (v.voucher_code LIKE ? OR v.account_id LIKE ? OR ua.full_name LIKE ?)`;
    const kw = `%${search.trim()}%`;
    params.push(kw, kw, kw);
  }

  if (status === "USED") sql += ` AND b.booking_id IS NOT NULL`;
  else if (status === "ACTIVE") sql += ` AND b.booking_id IS NULL AND NOW() BETWEEN v.valid_from AND v.valid_to`;
  else if (status === "EXPIRED") sql += ` AND b.booking_id IS NULL AND NOW() > v.valid_to`;

  const sortMap: Record<string, string> = {
    valid_to_desc: "v.valid_to DESC",
    valid_to_asc: "v.valid_to ASC",
    min_order_asc: "v.min_order_value ASC",
    min_order_desc: "v.min_order_value DESC",
    code_asc: "v.voucher_code ASC",
  };
  sql += ` ORDER BY ${sortMap[sort] || "v.valid_to DESC"}`;

  const [rows] = await pool.query<RowDataPacket[]>(sql, params);
  return { data: rows };
};

export const createVoucher = async ({ body }: { body: any }) => {
  const {
    voucher_code,
    discount_type,
    discount_value,
    min_order_value,
    valid_from,
    valid_to,
    account_id,
  } = body;

  const discountAmount = discount_type === "AMOUNT" ? Number(discount_value) : null;
  const discountPercentage = discount_type === "PERCENTAGE" ? Number(discount_value) : null;

  await pool.query("CALL sp_insert_voucher(?, ?, ?, ?, ?, ?, ?)", [
    voucher_code,
    discountAmount,
    discountPercentage,
    Number(min_order_value ?? 0),
    valid_from,
    valid_to,
    account_id || null,
  ]);

  return { message: "Voucher created successfully." };
};

export const updateVoucher = async ({ params, body }: { params: { code: string }; body: any }) => {
  const {
    discount_type,
    discount_value,
    min_order_value,
    valid_from,
    valid_to,
    account_id,
  } = body;

  const discountAmount = discount_type === "AMOUNT" ? Number(discount_value) : null;
  const discountPercentage = discount_type === "PERCENTAGE" ? Number(discount_value) : null;

  await pool.query("CALL sp_update_voucher(?, ?, ?, ?, ?, ?, ?)", [
    params.code,
    discountAmount,
    discountPercentage,
    Number(min_order_value ?? 0),
    valid_from,
    valid_to,
    account_id || null,
  ]);

  return { message: "Voucher updated successfully." };
};

export const deleteVoucher = async ({ params }: { params: { code: string } }) => {
  await pool.query("CALL sp_delete_voucher(?)", [params.code]);
  return { message: "Voucher deleted successfully." };
};
