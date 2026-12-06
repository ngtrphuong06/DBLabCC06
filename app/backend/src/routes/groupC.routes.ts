import { Elysia } from "elysia";
import { getVouchers, createVoucher, updateVoucher, deleteVoucher } from "../controllers/vouchers.controller";
import { getCombos, createCombo, updateCombo, deleteCombo } from "../controllers/combos.controller";
import {
  getBookings,
  getBookingDetail,
  getShowtimeSeatMap,
  createFullBooking,
  applyVoucherToBooking,
  cancelTicket,
  removeBookingCombo,
} from "../controllers/bookings.controller";
import {
  getPayments,
  createPayment,
  refundPayment,
  verifyBookingPayment,
} from "../controllers/payments.controller";

export const groupCRoutes = new Elysia({ prefix: "/api" })
  // Vouchers
  .get("/vouchers", getVouchers)
  .post("/vouchers", createVoucher)
  .put("/vouchers/:code", updateVoucher)
  .delete("/vouchers/:code", deleteVoucher)

  // Combos
  .get("/combos", getCombos)
  .post("/combos", createCombo)
  .put("/combos/:id", updateCombo)
  .delete("/combos/:id", deleteCombo)

  // Bookings & Tickets & Booking Combos
  .get("/bookings", getBookings)
  .get("/bookings/:id", getBookingDetail)
  .get("/showtimes/:id/seats", getShowtimeSeatMap)
  .post("/bookings", createFullBooking)
  .patch("/bookings/:id/voucher", applyVoucherToBooking)
  .patch("/tickets/:ticketId/cancel", cancelTicket)
  .delete("/bookings/:bookingId/combos/:comboId", removeBookingCombo)

  // Payments
  .get("/payments", getPayments)
  .post("/payments", createPayment)
  .patch("/payments/:id/refund", refundPayment)
  .post("/bookings/:bookingId/verify-payment", verifyBookingPayment);
