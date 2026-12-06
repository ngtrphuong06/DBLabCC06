import React, { useEffect, useState } from "react";
import { errorMessage } from "../services/api";
import {
  bookingApi,
  paymentApi,
  type BookingSummary,
  type PaymentRecord,
} from "../services/GroupCapi";

export default function PaymentManager() {
  const [payments, setPayments] = useState<PaymentRecord[]>([]);
  const [bookings, setBookings] = useState<BookingSummary[]>([]);

  const [form, setForm] = useState({
    booking_id: "",
    amount: "",
    payment_type: "E_Wallet" as "Credit_Card" | "E_Wallet" | "CGV_Giftcard",
    transaction_code: "",
    card_number: "",
    card_holder_name: "",
    bank_name: "",
    wallet_provider: "MoMo",
    phone_number: "",
    cgv_giftcard_id: "",
  });

  const [search, setSearch] = useState("");
  const [typeFilter, setTypeFilter] = useState("ALL");
  const [statusFilter, setStatusFilter] = useState("ALL");

  const [errorMsg, setErrorMsg] = useState<string | null>(null);
  const [successMsg, setSuccessMsg] = useState<string | null>(null);

  const loadData = async () => {
    try {
      const [payRows, bkRows] = await Promise.all([
        paymentApi.list({ search, payment_type: typeFilter, payment_status: statusFilter }),
        bookingApi.list(),
      ]);
      setPayments(payRows);
      setBookings(bkRows);
    } catch (err) {
      setErrorMsg(errorMessage(err));
    }
  };

  useEffect(() => {
    loadData();
  }, [search, typeFilter, statusFilter]);

  const selectedBooking = bookings.find((b) => String(b.booking_id) === form.booking_id);
  const remainingAmount = selectedBooking
    ? Math.max(Number(selectedBooking.total_amount) - Number(selectedBooking.total_paid), 0)
    : 0;

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setErrorMsg(null);
    setSuccessMsg(null);

    if (!form.booking_id) return setErrorMsg("Please select a booking.");
    if (!form.amount || Number(form.amount) <= 0) {
      return setErrorMsg("Payment amount must be greater than 0.");
    }
    if (form.payment_type === "E_Wallet" && !/^\d{9,15}$/.test(form.phone_number.trim())) {
      return setErrorMsg("Phone number must contain 9 to 15 digits.");
    }

    try {
      const res = await paymentApi.create({
        booking_id: Number(form.booking_id),
        amount: Number(form.amount),
        payment_type: form.payment_type,
        transaction_code: form.transaction_code.trim() || undefined,
        card_number: form.card_number.trim() || undefined,
        card_holder_name: form.card_holder_name.trim() || undefined,
        bank_name: form.bank_name.trim() || undefined,
        wallet_provider: form.wallet_provider || undefined,
        phone_number: form.phone_number.trim() || undefined,
        cgv_giftcard_id: form.cgv_giftcard_id.trim() || undefined,
      });
      setSuccessMsg(res.message);
      setForm({ ...form, amount: "", transaction_code: "" });
      loadData();
    } catch (err) {
      setErrorMsg(errorMessage(err));
    }
  };

  const handleVerifyPayment = async (bookingId: number) => {
    setErrorMsg(null);
    setSuccessMsg(null);
    try {
      const res = await paymentApi.verifyRb6(bookingId);
      setSuccessMsg(res.message);
    } catch (err) {
      setErrorMsg(errorMessage(err));
    }
  };

  return (
    <div className="manager-container">
      <h2>Payment & Gateway Subclasses</h2>

      {errorMsg && <div className="alert alert-error">{errorMsg}</div>}
      {successMsg && <div className="alert alert-success">{successMsg}</div>}

      <form onSubmit={handleSubmit} className="manager-form">
        <div className="form-grid">
          <label>
            Booking *
            <select
              value={form.booking_id}
              onChange={(e) => {
                const bk = bookings.find((b) => String(b.booking_id) === e.target.value);
                const rem = bk ? Math.max(Number(bk.total_amount) - Number(bk.total_paid), 0) : "";
                setForm({ ...form, booking_id: e.target.value, amount: String(rem) });
              }}
            >
              <option value="">-- Select Booking --</option>
              {bookings.map((b) => (
                <option key={b.booking_id} value={b.booking_id}>
                  #{b.booking_id} - {b.customer_name} | Total: {Number(b.total_amount).toLocaleString()} VND |
                  Paid: {Number(b.total_paid).toLocaleString()} VND
                </option>
              ))}
            </select>
          </label>

          <label>
            Amount (Remaining: {remainingAmount.toLocaleString()} VND) *
            <input
              type="number"
              min="1"
              value={form.amount}
              onChange={(e) => setForm({ ...form, amount: e.target.value })}
            />
          </label>

          <label>
            Payment Method *
            <select
              value={form.payment_type}
              onChange={(e) =>
                setForm({
                  ...form,
                  payment_type: e.target.value as "Credit_Card" | "E_Wallet" | "CGV_Giftcard",
                })
              }
            >
              <option value="E_Wallet">E-Wallet (E_wallet_payment)</option>
              <option value="Credit_Card">Credit Card (Credit_card_payment)</option>
              <option value="CGV_Giftcard">CGV Giftcard (CGV_giftcard_payment)</option>
            </select>
          </label>

          <label>
            Transaction Code (optional)
            <input
              type="text"
              value={form.transaction_code}
              onChange={(e) => setForm({ ...form, transaction_code: e.target.value })}
              placeholder="e.g. TXN_MOMO_001"
            />
          </label>

          {form.payment_type === "Credit_Card" && (
            <>
              <label>
                Card Number *
                <input
                  type="text"
                  value={form.card_number}
                  onChange={(e) => setForm({ ...form, card_number: e.target.value })}
                  placeholder="4111-XXXX-XXXX-1111"
                />
              </label>
              <label>
                Card Holder Name *
                <input
                  type="text"
                  value={form.card_holder_name}
                  onChange={(e) => setForm({ ...form, card_holder_name: e.target.value })}
                  placeholder="NGUYEN LUONG QUOC THINH"
                />
              </label>
              <label>
                Bank Name *
                <input
                  type="text"
                  value={form.bank_name}
                  onChange={(e) => setForm({ ...form, bank_name: e.target.value })}
                  placeholder="Vietcombank"
                />
              </label>
            </>
          )}

          {form.payment_type === "E_Wallet" && (
            <>
              <label>
                Wallet Provider *
                <select
                  value={form.wallet_provider}
                  onChange={(e) => setForm({ ...form, wallet_provider: e.target.value })}
                >
                  <option value="MoMo">MoMo</option>
                  <option value="ZaloPay">ZaloPay</option>
                  <option value="VNPAY">VNPAY</option>
                  <option value="ShopeePay">ShopeePay</option>
                </select>
              </label>
              <label>
                Phone Number *
                <input
                  type="text"
                  value={form.phone_number}
                  maxLength={15}
                  onChange={(e) => setForm({ ...form, phone_number: e.target.value })}
                  placeholder="0909123456"
                />
              </label>
            </>
          )}

          {form.payment_type === "CGV_Giftcard" && (
            <label>
              CGV Giftcard ID *
              <input
                type="text"
                value={form.cgv_giftcard_id}
                onChange={(e) => setForm({ ...form, cgv_giftcard_id: e.target.value })}
                placeholder="GC_888999"
              />
            </label>
          )}
        </div>

        <div className="form-actions">
          <button type="submit">Submit Payment</button>
          {form.booking_id && (
            <button type="button" onClick={() => handleVerifyPayment(Number(form.booking_id))}>
              Verify Booking Payment Total
            </button>
          )}
        </div>
      </form>

      <div className="filter-bar">
        <input
          type="text"
          placeholder="Search by transaction code, booking ID, customer..."
          value={search}
          onChange={(e) => setSearch(e.target.value)}
        />
        <select value={typeFilter} onChange={(e) => setTypeFilter(e.target.value)}>
          <option value="ALL">All Payment Methods</option>
          <option value="E_Wallet">E_Wallet</option>
          <option value="Credit_Card">Credit_Card</option>
          <option value="CGV_Giftcard">CGV_Giftcard</option>
        </select>
        <select value={statusFilter} onChange={(e) => setStatusFilter(e.target.value)}>
          <option value="ALL">All Statuses</option>
          <option value="Success">Success</option>
          <option value="Refunded">Refunded</option>
        </select>
      </div>

      <table className="data-table">
        <thead>
          <tr>
            <th>ID</th>
            <th>Booking</th>
            <th>Customer</th>
            <th>Method & Subclass Details</th>
            <th>Amount</th>
            <th>Transaction Code</th>
            <th>Status</th>
          </tr>
        </thead>
        <tbody>
          {payments.map((p) => (
            <tr key={p.payment_id}>
              <td>#{p.payment_id}</td>
              <td>#{p.booking_id}</td>
              <td>{p.customer_name}</td>
              <td>
                <strong>{p.payment_type}</strong>:{" "}
                {p.payment_type === "Credit_Card" && `${p.bank_name} (${p.card_number})`}
                {p.payment_type === "E_Wallet" && `${p.wallet_provider} (${p.phone_number})`}
                {p.payment_type === "CGV_Giftcard" && `Giftcard ${p.cgv_giftcard_id}`}
              </td>
              <td>{Number(p.amount).toLocaleString()} VND</td>
              <td>{p.transaction_code}</td>
              <td>{p.payment_status}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
