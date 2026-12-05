import { pool } from "../config/db";
import type { RowDataPacket } from "mysql2";

export const getPayments = async ({ query }: { query: Record<string, string | undefined> }) => {
  const { search = "", payment_type = "ALL", payment_status = "ALL" } = query;

  let sql = `
    SELECT
      p.payment_id,
      p.booking_id,
      p.amount,
      p.payment_time,
      p.transaction_code,
      p.payment_status,
      p.payment_type,
      b.total_amount AS booking_total,
      ua.full_name AS customer_name,
      cc.card_number, cc.card_holder_name, cc.bank_name,
      ew.wallet_provider, ew.phone_number,
      gc.cgv_giftcard_id, gc.balance_used
    FROM Payment p
    JOIN Booking b ON p.booking_id = b.booking_id
    JOIN User_account ua ON b.account_id = ua.account_id
    LEFT JOIN Credit_card_payment cc ON p.payment_id = cc.payment_id
    LEFT JOIN E_wallet_payment ew ON p.payment_id = ew.payment_id
    LEFT JOIN CGV_giftcard_payment gc ON p.payment_id = gc.payment_id
    WHERE 1 = 1
  `;
  const params: unknown[] = [];

  if (search.trim()) {
    sql += ` AND (p.transaction_code LIKE ? OR CAST(p.booking_id AS CHAR) LIKE ? OR ua.full_name LIKE ?)`;
    const kw = `%${search.trim()}%`;
    params.push(kw, kw, kw);
  }

  if (payment_type !== "ALL") {
    sql += ` AND p.payment_type = ?`;
    params.push(payment_type);
  }

  if (payment_status !== "ALL") {
    sql += ` AND p.payment_status = ?`;
    params.push(payment_status);
  }

  sql += ` ORDER BY p.payment_time DESC`;

  const [rows] = await pool.query<RowDataPacket[]>(sql, params);
  return { data: rows };
};

export const createPayment = async ({ body }: { body: any }) => {
  const {
    booking_id,
    amount,
    payment_type,
    transaction_code,
    card_number,
    card_holder_name,
    bank_name,
    wallet_provider,
    phone_number,
    cgv_giftcard_id,
  } = body;

  const conn = await pool.getConnection();
  try {
    await conn.beginTransaction();
    await conn.query("CALL sp_insert_payment(?, ?, ?, ?, ?, ?, ?, ?, ?, ?)", [
      Number(booking_id),
      Number(amount),
      payment_type,
      transaction_code || null,
      card_number || null,
      card_holder_name || null,
      bank_name || null,
      wallet_provider || null,
      phone_number || null,
      cgv_giftcard_id || null,
    ]);
    await conn.commit();
    return { message: "Ghi nhận thanh toán thành công!" };
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
};

export const refundPayment = async ({ params }: { params: { id: string } }) => {
  await pool.query("CALL sp_refund_payment(?)", [Number(params.id)]);
  return { message: "Đã cập nhật trạng thái hoàn tiền (Refunded)!" };
};

export const verifyBookingPayment = async ({ params }: { params: { bookingId: string } }) => {
  await pool.query("CALL sp_verify_booking_payment(?)", [Number(params.bookingId)]);
  return { message: "Hợp lệ RB6: Tổng các khoản thanh toán khớp chính xác với tổng tiền Booking!" };
};
