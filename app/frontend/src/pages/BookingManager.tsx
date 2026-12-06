import React, { useCallback, useEffect, useState } from "react";
import { showtimeApi, errorMessage, type Showtime } from "../services/api";
import {
  groupCMetadataApi,
  comboApi,
  voucherApi,
  bookingApi,
  type BookingSummary,
  type BookingDetailResponse,
  type ComboItem,
  type VoucherItem,
  type SeatMapItem,
  type CustomerOption,
} from "../services/GroupCapi";

const SEAT_PRICES: Record<string, number> = {
  Standard: 90000,
  VIP: 110000,
  Sweetbox: 220000,
};

export default function BookingManager() {
  const [bookings, setBookings] = useState<BookingSummary[]>([]);
  const [showtimes, setShowtimes] = useState<Showtime[]>([]);
  const [customers, setCustomers] = useState<CustomerOption[]>([]);
  const [combos, setCombos] = useState<ComboItem[]>([]);
  const [availableVouchers, setAvailableVouchers] = useState<VoucherItem[]>([]);

  const [accountId, setAccountId] = useState("");
  const [showtimeId, setShowtimeId] = useState<number | "">("");
  const [seatMap, setSeatMap] = useState<SeatMapItem[]>([]);
  const [selectedSeats, setSelectedSeats] = useState<SeatMapItem[]>([]);
  const [comboQty, setComboQty] = useState<Record<number, number>>({});
  const [voucherCode, setVoucherCode] = useState("");

  const [search, setSearch] = useState("");
  const [paymentState, setPaymentState] = useState("ALL");
  const [sort, setSort] = useState("datetime_desc");

  const [detail, setDetail] = useState<BookingDetailResponse | null>(null);
  const [newVoucherInput, setNewVoucherInput] = useState("");

  const [errorMsg, setErrorMsg] = useState<string | null>(null);
  const [successMsg, setSuccessMsg] = useState<string | null>(null);

  const loadInitial = async () => {
    try {
      const [stRows, cbRows, custRows] = await Promise.all([
        showtimeApi.list({ scope: "upcoming" }),
        comboApi.list({ status: "Available" }),
        groupCMetadataApi.customers(),
      ]);
      setShowtimes(stRows);
      setCombos(cbRows);
      setCustomers(custRows);
    } catch (err) {
      setErrorMsg(errorMessage(err));
    }
  };

  const handleRemoveCombo = async (comboId: number) => {
    if (!detail) return;
    setErrorMsg(null);
    setSuccessMsg(null);
    try {
      const res = await bookingApi.removeCombo(detail.booking.booking_id, comboId);
      setSuccessMsg(res.message);
      await openBookingDetail(detail.booking.booking_id);
      await loadBookings();
    } catch (err) {
      setErrorMsg(errorMessage(err));
    }
  };

  const loadBookings = async () => {
    try {
      const rows = await bookingApi.list({ search, payment_state: paymentState, sort });
      setBookings(rows);
    } catch (err) {
      setErrorMsg(errorMessage(err));
    }
  };

  const loadCustomerVouchers = useCallback(async (targetAccountId: string) => {
    if (!targetAccountId) {
      setAvailableVouchers([]);
      return;
    }
    try {
      const rows = await voucherApi.list({ status: "ACTIVE" });
      const filtered = rows.filter(
        (v) =>
          v.computed_status === "ACTIVE" &&
          !v.used_in_booking_id &&
          (v.account_id === targetAccountId || v.account_id === null)
      );
      setAvailableVouchers(filtered);
    } catch (err) {
      setErrorMsg(errorMessage(err));
    }
  }, []);

  useEffect(() => {
    loadInitial();
  }, []);

  useEffect(() => {
    loadBookings();
  }, [search, paymentState, sort]);

  useEffect(() => {
    setVoucherCode("");
    void loadCustomerVouchers(accountId);
  }, [accountId, loadCustomerVouchers]);

  useEffect(() => {
    setSelectedSeats([]);
    if (!showtimeId) {
      setSeatMap([]);
      return;
    }
    bookingApi
      .seats(Number(showtimeId))
      .then((rows) => setSeatMap(rows))
      .catch((err) => setErrorMsg(errorMessage(err)));
  }, [showtimeId]);

  const toggleSeat = (seat: SeatMapItem) => {
    if (seat.booking_state !== "AVAILABLE") return;
    const exists = selectedSeats.some(
      (s) => s.seat_row === seat.seat_row && s.seat_number === seat.seat_number
    );
    if (exists) {
      setSelectedSeats(
        selectedSeats.filter(
          (s) => !(s.seat_row === seat.seat_row && s.seat_number === seat.seat_number)
        )
      );
    } else {
      setSelectedSeats([...selectedSeats, seat]);
    }
  };

  const estimatedSubtotal =
    selectedSeats.reduce((sum, s) => sum + (SEAT_PRICES[s.type] ?? 100000), 0) +
    combos.reduce((sum, c) => sum + (comboQty[c.combo_id] || 0) * Number(c.price), 0);

  const handleCreateBooking = async (e: React.FormEvent) => {
    e.preventDefault();
    setErrorMsg(null);
    setSuccessMsg(null);

    if (!accountId) return setErrorMsg("Please select a customer.");
    if (!showtimeId) return setErrorMsg("Please select a showtime.");
    if (selectedSeats.length === 0) return setErrorMsg("Please select at least one seat.");

    try {
      const res = await bookingApi.create({
        account_id: accountId,
        showtime_id: Number(showtimeId),
        seats: selectedSeats.map((s) => ({
          room_id: s.room_id,
          seat_row: s.seat_row,
          seat_number: s.seat_number,
          price: SEAT_PRICES[s.type] ?? 100000,
        })),
        combos: Object.entries(comboQty)
          .filter(([, qty]) => qty > 0)
          .map(([combo_id, quantity]) => ({ combo_id: Number(combo_id), quantity })),
        voucher_code: voucherCode || null,
      });

      setSuccessMsg(res.message);
      setSelectedSeats([]);
      setComboQty({});
      setVoucherCode("");
      await Promise.all([
        bookingApi.seats(Number(showtimeId)).then(setSeatMap),
        loadBookings(),
        loadCustomerVouchers(accountId),
      ]);
    } catch (err) {
      setErrorMsg(errorMessage(err));
    }
  };

  const openBookingDetail = async (bookingId: number) => {
    try {
      const data = await bookingApi.detail(bookingId);
      setDetail(data);
      setNewVoucherInput(data.booking.voucher_code || "");
    } catch (err) {
      setErrorMsg(errorMessage(err));
    }
  };

  const handleUpdateBookingVoucher = async () => {
    if (!detail) return;
    setErrorMsg(null);
    setSuccessMsg(null);
    try {
      const res = await bookingApi.applyVoucher(
        detail.booking.booking_id,
        newVoucherInput.trim() || null
      );
      setSuccessMsg(res.message);
      await openBookingDetail(detail.booking.booking_id);
      await loadBookings();
      if (accountId) {
        await loadCustomerVouchers(accountId);
      }
    } catch (err) {
      setErrorMsg(errorMessage(err));
    }
  };

  const handleCancelTicket = async (ticketId: number) => {
    if (!detail) return;
    setErrorMsg(null);
    setSuccessMsg(null);
    try {
      const res = await bookingApi.cancelTicket(ticketId);
      setSuccessMsg(res.message);
      await openBookingDetail(detail.booking.booking_id);
      await loadBookings();
    } catch (err) {
      setErrorMsg(errorMessage(err));
    }
  };

  const seatsByRow = React.useMemo(() => {
    const map = new Map<string, SeatMapItem[]>();
    for (const s of seatMap) {
      const list = map.get(s.seat_row) ?? [];
      list.push(s);
      map.set(s.seat_row, list);
    }
    return Array.from(map.entries())
      .sort(([rowA], [rowB]) => rowA.localeCompare(rowB))
      .map(([row, list]) => [
        row,
        list.sort((a, b) => a.seat_number - b.seat_number),
      ] as const);
  }, [seatMap]);

  return (
    <div className="manager-container">
      <h2>Ticket Booking & Bookings</h2>

      {errorMsg && <div className="alert alert-error">{errorMsg}</div>}
      {successMsg && <div className="alert alert-success">{successMsg}</div>}

      <form onSubmit={handleCreateBooking} className="manager-form">
        <div className="form-grid">
          <label>
            Customer *
            <select value={accountId} onChange={(e) => setAccountId(e.target.value)}>
              <option value="">-- Select Customer --</option>
              {customers.map((c) => (
                <option key={c.account_id} value={c.account_id}>
                  {c.account_id} - {c.full_name} ({c.tier_name})
                </option>
              ))}
            </select>
          </label>

          <label>
            Showtime *
            <select
              value={showtimeId}
              onChange={(e) => setShowtimeId(e.target.value ? Number(e.target.value) : "")}
            >
              <option value="">-- Select Showtime --</option>
              {showtimes.map((st) => (
                <option key={st.showtime_id} value={st.showtime_id}>
                  #{st.showtime_id} | {st.title} - {st.cinema_name} ({st.room_name}) | {st.start_time}
                </option>
              ))}
            </select>
          </label>

          <label>
            Voucher (optional)
            <select
              value={voucherCode}
              onChange={(e) => setVoucherCode(e.target.value)}
              disabled={!accountId}
            >
              <option value="">
                {!accountId
                  ? "-- Select Customer first --"
                  : availableVouchers.length === 0
                    ? "-- No active vouchers --"
                    : "-- No Voucher --"}
              </option>
              {availableVouchers.map((v) => {
                const discountLabel =
                  v.discount_amount !== null
                    ? `-${Number(v.discount_amount).toLocaleString()} VND`
                    : `-${v.discount_percentage}%`;
                const ownerLabel = v.account_id ? "Personal" : "Public";
                return (
                  <option key={v.voucher_code} value={v.voucher_code}>
                    {v.voucher_code} ({discountLabel} | Min{" "}
                    {Number(v.min_order_value).toLocaleString()} VND | {ownerLabel})
                  </option>
                );
              })}
            </select>
          </label>
        </div>

        {seatMap.length > 0 && (
          <div style={{ marginTop: 12 }}>
            <strong>Select Seats (Green = Selected, Gray = Booked/Unavailable):</strong>
            <div
              style={{
                display: "flex",
                flexDirection: "column",
                gap: 8,
                overflowX: "auto",
                padding: "12px 4px",
                marginTop: 8,
              }}
            >
              <div
                style={{
                  textAlign: "center",
                  fontSize: 12,
                  fontWeight: 600,
                  letterSpacing: 3,
                  color: "#6b7280",
                  borderBottom: "3px solid #d1d5db",
                  paddingBottom: 4,
                  marginBottom: 8,
                }}
              >
                SCREEN
              </div>

              {seatsByRow.map(([rowLabel, rowSeats]) => (
                <div
                  key={rowLabel}
                  style={{
                    display: "flex",
                    alignItems: "center",
                    justifyContent: "center",
                    gap: 6,
                    minWidth: "max-content",
                  }}
                >
                  <span
                    style={{
                      width: 24,
                      fontWeight: 700,
                      fontSize: 13,
                      color: "#4b5563",
                      textAlign: "center",
                      flexShrink: 0,
                    }}
                  >
                    {rowLabel}
                  </span>

                  {rowSeats.map((seat) => {
                    const isSelected = selectedSeats.some(
                      (s) => s.seat_row === seat.seat_row && s.seat_number === seat.seat_number
                    );
                    const disabled = seat.booking_state !== "AVAILABLE";
                    return (
                      <button
                        type="button"
                        key={`${seat.seat_row}${seat.seat_number}`}
                        disabled={disabled}
                        onClick={() => toggleSeat(seat)}
                        style={{
                          minWidth: 64,
                          padding: "6px 8px",
                          backgroundColor: disabled ? "#ccc" : isSelected ? "#16a34a" : "#fff",
                          color: isSelected ? "#fff" : "#111",
                          border: "1px solid #888",
                          cursor: disabled ? "not-allowed" : "pointer",
                        }}
                      >
                        {seat.seat_row}
                        {seat.seat_number} ({seat.type[0]})
                      </button>
                    );
                  })}
                </div>
              ))}
            </div>
          </div>
        )}

        <div style={{ marginTop: 12 }}>
          <strong>Add Combos:</strong>
          <div style={{ display: "flex", gap: 16, flexWrap: "wrap", marginTop: 6 }}>
            {combos.map((c) => (
              <div key={c.combo_id}>
                <span>
                  {c.name} ({Number(c.price).toLocaleString()} VND):{" "}
                </span>
                <input
                  type="number"
                  min={0}
                  max={20}
                  style={{ width: 60 }}
                  value={comboQty[c.combo_id] || 0}
                  onChange={(e) =>
                    setComboQty({ ...comboQty, [c.combo_id]: Math.max(0, Number(e.target.value)) })
                  }
                />
              </div>
            ))}
          </div>
        </div>

        <div style={{ marginTop: 12 }}>
          <strong>Subtotal before discount: {estimatedSubtotal.toLocaleString()} VND</strong> (Final total
          is computed automatically)
        </div>

        <div className="form-actions">
          <button type="submit">Create Booking</button>
        </div>
      </form>

      <div className="filter-bar">
        <input
          type="text"
          placeholder="Search by booking ID, customer, movie..."
          value={search}
          onChange={(e) => setSearch(e.target.value)}
        />
        <select value={paymentState} onChange={(e) => setPaymentState(e.target.value)}>
          <option value="ALL">All Payment States</option>
          <option value="PAID">Paid in Full</option>
          <option value="UNPAID">Unpaid / Partial</option>
        </select>
        <select value={sort} onChange={(e) => setSort(e.target.value)}>
          <option value="datetime_desc">Newest First</option>
          <option value="datetime_asc">Oldest First</option>
          <option value="amount_desc">Total: High to Low</option>
          <option value="amount_asc">Total: Low to High</option>
        </select>
      </div>

      <table className="data-table">
        <thead>
          <tr>
            <th>Booking ID</th>
            <th>Customer</th>
            <th>Movie / Room</th>
            <th>Active Tickets</th>
            <th>Voucher</th>
            <th>Total Amount</th>
            <th>Total Paid</th>
            <th>Actions</th>
          </tr>
        </thead>
        <tbody>
          {bookings.map((b) => (
            <tr key={b.booking_id}>
              <td>#{b.booking_id}</td>
              <td>
                {b.customer_name} ({b.account_id})
              </td>
              <td>
                {b.movie_title} - {b.cinema_name} ({b.room_name})
              </td>
              <td>{b.active_tickets}</td>
              <td>{b.voucher_code || "-"}</td>
              <td>
                <strong>{Number(b.total_amount).toLocaleString()} VND</strong>
              </td>
              <td>{Number(b.total_paid).toLocaleString()} VND</td>
              <td>
                <button onClick={() => openBookingDetail(b.booking_id)}>Details</button>
              </td>
            </tr>
          ))}
        </tbody>
      </table>

      {detail && (() => {
        const isShowtimeStarted = detail.booking.showtime_start
          ? new Date(String(detail.booking.showtime_start).replace(" ", "T")).getTime() <= Date.now()
          : false;

        return (
          <div className="detail-card" style={{ marginTop: 20, padding: 16, border: "1px solid #ccc" }}>
            <h3>Booking #{detail.booking.booking_id} Details</h3>

            {errorMsg && <div className="alert alert-error">{errorMsg}</div>}
            {successMsg && <div className="alert alert-success">{successMsg}</div>}

            <p>
              Current Total Amount:{" "}
              <strong>{Number(detail.booking.total_amount).toLocaleString()} VND</strong>
            </p>
            {isShowtimeStarted && (
              <p style={{ color: "#b91c1c" }}>
                Showtime has already started or passed; tickets and combos cannot be cancelled.
              </p>
            )}

            <div style={{ marginBottom: 12 }}>
              <input
                type="text"
                placeholder="Enter or clear voucher code"
                value={newVoucherInput}
                onChange={(e) => setNewVoucherInput(e.target.value.toUpperCase())}
              />
              <button onClick={handleUpdateBookingVoucher}>Apply / Update Voucher</button>
            </div>

            <h4>Tickets:</h4>
            <ul>
              {detail.tickets.map((t) => (
                <li key={t.ticket_id}>
                  Seat {t.seat_row}
                  {t.seat_number} ({t.seat_type}) - {Number(t.price).toLocaleString()} VND - Status:{" "}
                  <strong>{t.status}</strong>{" "}
                  {t.status === "Valid" && !isShowtimeStarted && (
                    <button onClick={() => handleCancelTicket(t.ticket_id)}>Cancel Ticket</button>
                  )}
                </li>
              ))}
            </ul>

            <h4>Combos:</h4>
            {detail.combos.length === 0 ? (
              <p>No combos in this booking.</p>
            ) : (
              <ul>
                {detail.combos.map((c) => (
                  <li key={`${c.booking_id}-${c.combo_id}`}>
                    {c.combo_name} × {c.quantity} ({Number(c.unit_price).toLocaleString()} VND) — Subtotal:{" "}
                    <strong>{Number(c.subtotal).toLocaleString()} VND</strong>{" "}
                    {!isShowtimeStarted && (
                      <button type="button" onClick={() => handleRemoveCombo(c.combo_id)}>
                        Cancel Combo
                      </button>
                    )}
                  </li>
                ))}
              </ul>
            )}

            <button onClick={() => setDetail(null)}>Close Details</button>
          </div>
        );
      })()}
    </div>
  );
}
