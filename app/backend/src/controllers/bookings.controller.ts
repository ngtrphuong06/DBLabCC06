import { pool } from "../config/db";
import type { RowDataPacket } from "mysql2";

export const getBookings = async ({ query }: { query: Record<string, string | undefined> }) => {
  const { search = "", payment_state = "ALL", sort = "datetime_desc" } = query;

  let sql = `
    SELECT
      b.booking_id,
      b.booking_datetime,
      b.total_amount,
      b.account_id,
      ua.full_name AS customer_name,
      b.showtime_id,
      m.title AS movie_title,
      c.cinema_name,
      sr.room_id,
      sr.room_name,
      s.start_time AS showtime_start,
      b.voucher_code,
      (SELECT COUNT(*) FROM Ticket t WHERE t.booking_id = b.booking_id AND t.status <> 'Cancelled') AS active_tickets,
      COALESCE((SELECT SUM(p.amount) FROM Payment p WHERE p.booking_id = b.booking_id), 0) AS total_paid
    FROM Booking b
    JOIN Customer cust ON b.account_id = cust.account_id
    JOIN User_account ua ON cust.account_id = ua.account_id
    JOIN Showtime s ON b.showtime_id = s.showtime_id
    JOIN Movie m ON s.movie_id = m.movie_id
    JOIN Screening_room sr ON s.room_id = sr.room_id
    JOIN Cinema c ON sr.cinema_name = c.cinema_name
    WHERE 1 = 1
  `;
  const params: unknown[] = [];

  if (search.trim()) {
    sql += ` AND (CAST(b.booking_id AS CHAR) LIKE ? OR b.account_id LIKE ? OR ua.full_name LIKE ? OR m.title LIKE ?)`;
    const kw = `%${search.trim()}%`;
    params.push(kw, kw, kw, kw);
  }

  if (payment_state === "PAID") {
    sql += ` HAVING total_paid >= b.total_amount AND b.total_amount > 0`;
  } else if (payment_state === "UNPAID") {
    sql += ` HAVING total_paid < b.total_amount`;
  }

  const sortMap: Record<string, string> = {
    datetime_desc: "b.booking_datetime DESC",
    datetime_asc: "b.booking_datetime ASC",
    amount_desc: "b.total_amount DESC",
    amount_asc: "b.total_amount ASC",
  };
  sql += ` ORDER BY ${sortMap[sort] || "b.booking_datetime DESC"}`;

  const [rows] = await pool.query<RowDataPacket[]>(sql, params);
  return { data: rows };
};

export const getBookingDetail = async ({ params }: { params: { id: string } }) => {
  const bookingId = Number(params.id);

  const [[booking]] = await pool.query<RowDataPacket[]>(
    `SELECT b.*, ua.full_name AS customer_name, m.title AS movie_title,
            sr.room_id, sr.room_name, c.cinema_name, s.start_time AS showtime_start
     FROM Booking b
     JOIN User_account ua ON b.account_id = ua.account_id
     JOIN Showtime s ON b.showtime_id = s.showtime_id
     JOIN Movie m ON s.movie_id = m.movie_id
     JOIN Screening_room sr ON s.room_id = sr.room_id
     JOIN Cinema c ON sr.cinema_name = c.cinema_name
     WHERE b.booking_id = ?`,
    [bookingId]
  );

  const [tickets] = await pool.query<RowDataPacket[]>(
    `SELECT t.*, seat.type AS seat_type
     FROM Ticket t
     JOIN Seat seat ON t.room_id = seat.room_id AND t.seat_row = seat.seat_row AND t.seat_number = seat.seat_number
     WHERE t.booking_id = ?
     ORDER BY t.seat_row, t.seat_number`,
    [bookingId]
  );

  const [combos] = await pool.query<RowDataPacket[]>(
    `SELECT cl.*, ci.name AS combo_name
     FROM Combo_item_line cl
     JOIN Combo_item ci ON cl.combo_id = ci.combo_id
     WHERE cl.booking_id = ?`,
    [bookingId]
  );

  const [payments] = await pool.query<RowDataPacket[]>(
    `SELECT p.*,
            cc.card_number, cc.card_holder_name, cc.bank_name,
            ew.wallet_provider, ew.phone_number,
            gc.cgv_giftcard_id, gc.balance_used
     FROM Payment p
     LEFT JOIN Credit_card_payment cc ON p.payment_id = cc.payment_id
     LEFT JOIN E_wallet_payment ew ON p.payment_id = ew.payment_id
     LEFT JOIN CGV_giftcard_payment gc ON p.payment_id = gc.payment_id
     WHERE p.booking_id = ?
     ORDER BY p.payment_time DESC`,
    [bookingId]
  );

  return { data: { booking, tickets, combos, payments } };
};

export const getShowtimeSeatMap = async ({ params }: { params: { id: string } }) => {
  const showtimeId = Number(params.id);
  const [rows] = await pool.query<RowDataPacket[]>(
    `SELECT
       seat.room_id,
       seat.seat_row,
       seat.seat_number,
       seat.type,
       seat.status AS physical_status,
       CASE
         WHEN seat.status = 'Unavailable' THEN 'UNAVAILABLE'
         WHEN EXISTS (
           SELECT 1
           FROM Ticket t
           JOIN Booking b ON t.booking_id = b.booking_id
           WHERE b.showtime_id = s.showtime_id
             AND t.room_id = seat.room_id
             AND t.seat_row = seat.seat_row
             AND t.seat_number = seat.seat_number
             AND t.status <> 'Cancelled'
         ) THEN 'BOOKED'
         ELSE 'AVAILABLE'
       END AS booking_state
     FROM Showtime s
     JOIN Seat seat ON s.room_id = seat.room_id
     WHERE s.showtime_id = ?
     ORDER BY seat.seat_row ASC, seat.seat_number ASC`,
    [showtimeId]
  );
  return { data: rows };
};

// Tạo trọn gói Booking + Tickets + Combos + Voucher trong 1 transaction (Trigger RB3, RB4, RB5, RB7 tự kiểm tra)
export const createFullBooking = async ({ body }: { body: any }) => {
  const { account_id, showtime_id, booking_datetime, seats = [], combos = [], voucher_code } = body;

  const conn = await pool.getConnection();
  try {
    await conn.beginTransaction();

    await conn.query("CALL sp_create_booking(?, ?, ?, @new_booking_id)", [
      account_id,
      Number(showtime_id),
      booking_datetime || null,
    ]);
    const [idRows] = await conn.query<RowDataPacket[]>("SELECT @new_booking_id AS booking_id");
    const bookingId = idRows[0]?.booking_id;
    if (!bookingId) {
      throw new Error("Failed to retrieve newly created booking_id");
    }

    for (const s of seats) {
      await conn.query("CALL sp_add_booking_ticket(?, ?, ?, ?, ?)", [
        bookingId,
        Number(s.room_id),
        s.seat_row,
        Number(s.seat_number),
        Number(s.price),
      ]);
    }

    for (const c of combos) {
      if (Number(c.quantity) > 0) {
        await conn.query("CALL sp_add_booking_combo(?, ?, ?)", [
          bookingId,
          Number(c.combo_id),
          Number(c.quantity),
        ]);
      }
    }

    if (voucher_code && voucher_code.trim() !== "") {
      await conn.query("CALL sp_apply_booking_voucher(?, ?)", [bookingId, voucher_code]);
    }

    await conn.commit();
    return { message: `Tạo đơn đặt vé #${bookingId} thành công!`, booking_id: bookingId };
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
};

export const applyVoucherToBooking = async ({ params, body }: { params: { id: string }; body: any }) => {
  await pool.query("CALL sp_apply_booking_voucher(?, ?)", [
    Number(params.id),
    body.voucher_code || null,
  ]);
  return { message: "Cập nhật voucher cho đơn đặt vé thành công!" };
};

export const cancelTicket = async ({ params }: { params: { ticketId: string } }) => {
  await pool.query("CALL sp_cancel_ticket(?)", [Number(params.ticketId)]);
  return { message: "Đã hủy vé và cập nhật lại tổng tiền đơn đặt!" };
};
