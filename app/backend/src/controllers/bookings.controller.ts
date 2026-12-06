import { pool } from "../config/db";
import type { PoolConnection, RowDataPacket } from "mysql2/promise";

const SEAT_PRICES: Record<string, number> = {
  Standard: 90000,
  VIP: 110000,
  Sweetbox: 220000,
};

function parsePositiveInt(raw: string | undefined, label = "ID"): number {
  const n = Number(raw);
  if (!Number.isInteger(n) || n <= 0) {
    const err = new Error(`Invalid ${label}: "${raw ?? ""}".`) as Error & { statusCode?: number };
    err.statusCode = 400;
    throw err;
  }
  return n;
}

const PAID_AMOUNT_SQL = `
  COALESCE((
    SELECT SUM(
      CASE
        WHEN p.payment_status = 'Refunded' THEN -p.amount
        ELSE p.amount
      END
    )
    FROM Payment p
    WHERE p.booking_id = b.booking_id
  ), 0)
`;

/**
 * Helper:
 * 1. Trước khi hủy vé hoặc xóa combo: kiểm tra tổng tiền dự kiến sau thay đổi.
 *    Nếu có gắn voucher mà không còn đủ min_order_value (hoặc tổng <= 0),
 *    tự động gỡ voucher (SET voucher_code = NULL) để không vi phạm RB5/RB7.
 * 2. Sau khi sp_recalc_booking_total cập nhật Booking.total_amount mới:
 *    nếu net_paid > total_amount mới thì tự động ghi nhận khoản hoàn tiền (Refunded).
 */
async function autoDetachVoucherIfUnderMin(
  conn: PoolConnection,
  bookingId: number,
  excludeTicketId: number | null,
  excludeComboId: number | null
) {
  const [[bookingRow]] = await conn.query<RowDataPacket[]>(
    `SELECT b.booking_id, b.voucher_code, v.min_order_value
     FROM Booking b
     LEFT JOIN Voucher v ON b.voucher_code = v.voucher_code
     WHERE b.booking_id = ?`,
    [bookingId]
  );

  if (!bookingRow?.voucher_code) return;

  const [[ticketSumRow]] = await conn.query<RowDataPacket[]>(
    `SELECT COALESCE(SUM(price), 0) AS remaining_tickets
     FROM Ticket
     WHERE booking_id = ?
       AND status <> 'Cancelled'
       AND (? IS NULL OR ticket_id <> ?)`,
    [bookingId, excludeTicketId, excludeTicketId]
  );

  const [[comboSumRow]] = await conn.query<RowDataPacket[]>(
    `SELECT COALESCE(SUM(subtotal), 0) AS remaining_combos
     FROM Combo_item_line
     WHERE booking_id = ?
       AND (? IS NULL OR combo_id <> ?)`,
    [bookingId, excludeComboId, excludeComboId]
  );

  const rawSubtotal =
    Number(ticketSumRow?.remaining_tickets ?? 0) + Number(comboSumRow?.remaining_combos ?? 0);
  const minOrder = Number(bookingRow.min_order_value ?? 0);

  if (rawSubtotal <= 0 || rawSubtotal < minOrder) {
    await conn.query(`UPDATE Booking SET voucher_code = NULL WHERE booking_id = ?`, [bookingId]);
  }
}

async function autoRefundExcessPayment(
  conn: PoolConnection,
  bookingId: number,
  refTag: string
) {
  const [[summary]] = await conn.query<RowDataPacket[]>(
    `SELECT
       b.booking_id,
       b.total_amount,
       COALESCE((
         SELECT SUM(
           CASE
             WHEN p.payment_status = 'Refunded' THEN -p.amount
             ELSE p.amount
           END
         )
         FROM Payment p
         WHERE p.booking_id = b.booking_id
       ), 0) AS net_paid,
       (
         SELECT p.payment_type
         FROM Payment p
         WHERE p.booking_id = b.booking_id AND p.payment_status = 'Success'
         ORDER BY p.payment_time DESC, p.payment_id DESC
         LIMIT 1
       ) AS last_payment_type
     FROM Booking b
     WHERE b.booking_id = ?`,
    [bookingId]
  );

  const totalAmount = Number(summary?.total_amount ?? 0);
  const netPaid = Number(summary?.net_paid ?? 0);
  const excessPaid = Number((netPaid - totalAmount).toFixed(2));

  if (excessPaid > 0 && summary?.last_payment_type) {
    const refundCode = `REF-${refTag}-${bookingId}-${Date.now()}`;
    const [lastPayRows] = (await conn.query(
      `SELECT payment_id, payment_type
       FROM Payment
       WHERE booking_id = ? AND payment_status = 'Success'
       ORDER BY payment_time DESC, payment_id DESC
       LIMIT 1`,
      [bookingId]
    )) as [Array<{ payment_id: number; payment_type: string }>, unknown];

    const lastPayment = lastPayRows[0];
    const paymentType = lastPayment?.payment_type ?? summary.last_payment_type;

    const [insertRes] = (await conn.query(
      `INSERT INTO Payment (booking_id, amount, transaction_code, payment_status, payment_type)
       VALUES (?, ?, ?, 'Refunded', ?)`,
      [bookingId, excessPaid, refundCode, paymentType]
    )) as [{ insertId: number }, unknown];

    const refundPaymentId = insertRes.insertId;

    if (lastPayment?.payment_id && refundPaymentId) {
      if (paymentType === "E_Wallet") {
        await conn.query(
          `INSERT INTO E_wallet_payment (payment_id, wallet_provider, phone_number)
           SELECT ?, wallet_provider, phone_number
           FROM E_wallet_payment
           WHERE payment_id = ?`,
          [refundPaymentId, lastPayment.payment_id]
        );
      } else if (paymentType === "Credit_Card") {
        await conn.query(
          `INSERT INTO Credit_card_payment (payment_id, card_number, card_holder_name, bank_name)
           SELECT ?, card_number, card_holder_name, bank_name
           FROM Credit_card_payment
           WHERE payment_id = ?`,
          [refundPaymentId, lastPayment.payment_id]
        );
      } else if (paymentType === "CGV_Giftcard") {
        await conn.query(
          `INSERT INTO CGV_giftcard_payment (payment_id, cgv_giftcard_id, balance_used)
           SELECT ?, cgv_giftcard_id, ?
           FROM CGV_giftcard_payment
           WHERE payment_id = ?`,
          [refundPaymentId, excessPaid, lastPayment.payment_id]
        );
      }
    }
  }
}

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
      ${PAID_AMOUNT_SQL} AS total_paid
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
  const bookingId = parsePositiveInt(params.id, "booking ID");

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

  if (!booking) {
    const err = new Error(`Booking #${bookingId} not found.`) as Error & { statusCode?: number };
    err.statusCode = 404;
    throw err;
  }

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
  const showtimeId = parsePositiveInt(params.id, "showtime ID");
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

export const createFullBooking = async ({ body }: { body: any }) => {
  const { account_id, showtime_id, booking_datetime, seats = [], combos = [], voucher_code } = body;

  if (!Array.isArray(seats) || seats.length === 0) {
    const err = new Error("At least one seat must be selected.") as Error & { statusCode?: number };
    err.statusCode = 400;
    throw err;
  }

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
      const [[seatRow]] = await conn.query<RowDataPacket[]>(
        `SELECT type FROM Seat WHERE room_id = ? AND seat_row = ? AND seat_number = ?`,
        [Number(s.room_id), String(s.seat_row).trim().toUpperCase(), Number(s.seat_number)]
      );

      if (!seatRow) {
        const err = new Error(
          `Seat ${s.seat_row}${s.seat_number} does not exist in room ${s.room_id}.`
        ) as Error & { statusCode?: number };
        err.statusCode = 400;
        throw err;
      }

      const serverPrice = SEAT_PRICES[String(seatRow.type)] ?? 100000;

      await conn.query("CALL sp_add_booking_ticket(?, ?, ?, ?, ?)", [
        bookingId,
        Number(s.room_id),
        s.seat_row,
        Number(s.seat_number),
        serverPrice,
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
    return { message: `Booking #${bookingId} created successfully.`, booking_id: bookingId };
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
};

export const applyVoucherToBooking = async ({ params, body }: { params: { id: string }; body: any }) => {
  const bookingId = parsePositiveInt(params.id, "booking ID");

  const [[payRow]] = await pool.query<RowDataPacket[]>(
    `SELECT COALESCE(SUM(
       CASE WHEN payment_status = 'Refunded' THEN -amount ELSE amount END
     ), 0) AS net_paid
     FROM Payment
     WHERE booking_id = ?`,
    [bookingId]
  );

  if (Number(payRow?.net_paid ?? 0) > 0) {
    const err = new Error(
      "Cannot change or remove voucher on a booking that already has payments."
    ) as Error & { statusCode?: number; sqlState?: string };
    err.statusCode = 400;
    err.sqlState = "45000";
    throw err;
  }

  await pool.query("CALL sp_apply_booking_voucher(?, ?)", [
    bookingId,
    body.voucher_code || null,
  ]);
  return { message: "Booking voucher updated successfully." };
};

export const cancelTicket = async ({ params }: { params: { ticketId: string } }) => {
  const ticketId = parsePositiveInt(params.ticketId, "ticket ID");
  const conn = await pool.getConnection();
  try {
    await conn.beginTransaction();

    const [[ticketInfo]] = await conn.query<RowDataPacket[]>(
      `SELECT t.booking_id, s.start_time
       FROM Ticket t
       JOIN Booking b ON t.booking_id = b.booking_id
       JOIN Showtime s ON b.showtime_id = s.showtime_id
       WHERE t.ticket_id = ?`,
      [ticketId]
    );

    if (
      ticketInfo?.start_time &&
      new Date(String(ticketInfo.start_time).replace(" ", "T")).getTime() <= Date.now()
    ) {
      const err = new Error(
        "Cannot cancel ticket because the showtime has already started or passed."
      ) as Error & { statusCode?: number; sqlState?: string };
      err.statusCode = 400;
      err.sqlState = "45000";
      throw err;
    }

    const bookingId = ticketInfo?.booking_id ? Number(ticketInfo.booking_id) : null;

    if (bookingId) {
      await autoDetachVoucherIfUnderMin(conn, bookingId, ticketId, null);
    }

    await conn.query("CALL sp_cancel_ticket(?)", [ticketId]);

    if (bookingId) {
      await autoRefundExcessPayment(conn, bookingId, `TK${ticketId}`);
    }

    await conn.commit();
    return { message: "Ticket cancelled. Voucher eligibility checked and any difference refunded." };
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
};

export const removeBookingCombo = async ({
  params,
}: {
  params: { bookingId: string; comboId: string };
}) => {
  const bookingId = parsePositiveInt(params.bookingId, "booking ID");
  const comboId = parsePositiveInt(params.comboId, "combo ID");
  const conn = await pool.getConnection();

  try {
    await conn.beginTransaction();

    const [[stInfo]] = await conn.query<RowDataPacket[]>(
      `SELECT s.start_time
       FROM Booking b
       JOIN Showtime s ON b.showtime_id = s.showtime_id
       WHERE b.booking_id = ?`,
      [bookingId]
    );

    if (
      stInfo?.start_time &&
      new Date(String(stInfo.start_time).replace(" ", "T")).getTime() <= Date.now()
    ) {
      const err = new Error(
        "Cannot cancel combo because the showtime has already started or passed."
      ) as Error & { statusCode?: number; sqlState?: string };
      err.statusCode = 400;
      err.sqlState = "45000";
      throw err;
    }

    await autoDetachVoucherIfUnderMin(conn, bookingId, null, comboId);

    await conn.query(
      `DELETE FROM Combo_item_line WHERE booking_id = ? AND combo_id = ?`,
      [bookingId, comboId]
    );

    await autoRefundExcessPayment(conn, bookingId, `CB${comboId}`);

    await conn.commit();
    return { message: "Combo removed. Voucher eligibility checked and booking total updated." };
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
};
