import { useCallback, useEffect, useState } from 'react';
import type { FormEvent } from 'react';
import {
  fetchBookingPoints,
  fetchCustomerSpending,
  fetchFilterOptions,
  getErrorMessage,
  runAnnualReview,
} from '../services/reportsApi';
import type { BookingPoints, CustomerSpendingRow, FilterOptions, ReportFilters } from '../services/reportsApi';
import { bookingApi, type BookingSummary } from '../services/GroupCapi';
import './CustomerReportPage.css';

interface Problem {
  source: 'Validation' | 'Database';
  message: string;
}

const EMPTY_FILTERS: ReportFilters = { year: '', tier: '', region: '', minSpending: '', sortOrder: 'DESC' };

function formatMoney(value: number): string {
  return `${new Intl.NumberFormat('en-US', { maximumFractionDigits: 0 }).format(value)} VND`;
}

// Client-side checks only cover the FORMAT of the input; business rules are enforced by MySQL.
function validateFilters(filters: ReportFilters): string | null {
  if (filters.year !== '' && !/^\d{4}$/.test(filters.year)) {
    return 'Year must be a 4-digit number (leave it empty for the current year).';
  }
  if (filters.minSpending !== '' && (Number.isNaN(Number(filters.minSpending)) || Number(filters.minSpending) < 0)) {
    return 'Minimum spending must be a number greater than or equal to 0.';
  }
  return null;
}

function ProblemBox({ problem }: { problem: Problem | null }) {
  if (problem === null) return null;
  return (
    <div className="report-error" role="alert">
      <strong>{problem.source} error:</strong> {problem.message}
    </div>
  );
}

export default function CustomerReportPage() {
  // ---- Customer spending report (stored procedure sp_customer_spending_report) ----
  const [options, setOptions] = useState<FilterOptions>({ tiers: [], regions: [] });
  const [filters, setFilters] = useState<ReportFilters>(EMPTY_FILTERS);
  const [rows, setRows] = useState<CustomerSpendingRow[]>([]);
  const [loading, setLoading] = useState(false);
  const [reportProblem, setReportProblem] = useState<Problem | null>(null);

  const loadReport = useCallback(async (current: ReportFilters) => {
    const formatProblem = validateFilters(current);
    if (formatProblem !== null) {
      setReportProblem({ source: 'Validation', message: formatProblem });
      return;
    }
    setLoading(true);
    setReportProblem(null);
    try {
      setRows(await fetchCustomerSpending(current));
    } catch (error) {
      setRows([]);
      setReportProblem({ source: 'Database', message: getErrorMessage(error) });
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    fetchFilterOptions()
      .then(setOptions)
      .catch((error: unknown) => setReportProblem({ source: 'Database', message: getErrorMessage(error) }));
    void loadReport(EMPTY_FILTERS);
  }, [loadReport]);

  function handleReportSubmit(event: FormEvent) {
    event.preventDefault();
    void loadReport(filters);
  }

  function handleReset() {
    setFilters(EMPTY_FILTERS);
    void loadReport(EMPTY_FILTERS);
  }

  // ---- Booking points (function fn_calc_booking_points) ----
  const [bookingIdText, setBookingIdText] = useState('');
  const [points, setPoints] = useState<BookingPoints | null>(null);
  const [pointsProblem, setPointsProblem] = useState<Problem | null>(null);

  async function handlePointsSubmit(event: FormEvent) {
    event.preventDefault();
    setPoints(null);
    const text = bookingIdText.trim();
    if (text === '') {
      setPointsProblem({ source: 'Validation', message: 'Please enter a booking ID.' });
      return;
    }
    // Negative or unknown ids are NOT rejected here on purpose: the database validates them.
    if (!/^-?\d+$/.test(text)) {
      setPointsProblem({ source: 'Validation', message: 'Booking ID must be an integer.' });
      return;
    }
    setPointsProblem(null);
    try {
      setPoints(await fetchBookingPoints(Number(text)));
    } catch (error) {
      setPointsProblem({ source: 'Database', message: getErrorMessage(error) });
    }
  }

  const [bookings, setBookings] = useState<BookingSummary[]>([]);
  const [showSuggestions, setShowSuggestions] = useState(false);

  const filteredBookings = bookings.filter((b) => {
    const q = bookingIdText.trim().toLowerCase();
    if (!q) return true;
    return (
      String(b.booking_id).includes(q) ||
      b.customer_name.toLowerCase().includes(q)
    );
  });

  useEffect(() => {
    bookingApi.list().then(setBookings).catch(() => {});
  }, []);

  // ---- Year-end membership review (procedure sp_annual_membership_review, demo only) ----
  const [reviewYear, setReviewYear] = useState(String(new Date().getFullYear() - 1));
  const [reviewMessage, setReviewMessage] = useState<string | null>(null);
  const [reviewProblem, setReviewProblem] = useState<Problem | null>(null);

  async function handleReviewSubmit(event: FormEvent) {
    event.preventDefault();
    setReviewMessage(null);
    if (!/^\d{4}$/.test(reviewYear.trim())) {
      setReviewProblem({ source: 'Validation', message: 'Year must be a 4-digit number.' });
      return;
    }
    if (!window.confirm(`Run the year-end review for ${reviewYear}? Tiers and yearly spending of ALL customers will change.`)) {
      return;
    }
    setReviewProblem(null);
    try {
      const result = await runAnnualReview(Number(reviewYear));
      setReviewMessage(`${result.message} (${result.customers} customers re-evaluated)`);
      void loadReport(filters);
    } catch (error) {
      setReviewProblem({ source: 'Database', message: getErrorMessage(error) });
    }
  }

  return (
    <div className="report-page">
      <h1>Customer Reports</h1>

      <section className="report-card">
        <h2>Customer spending report</h2>
        <form className="report-form" onSubmit={handleReportSubmit}>
          <label>
            Year
            <input
              type="text"
              inputMode="numeric"
              placeholder="Current year"
              value={filters.year}
              onChange={(e) => setFilters({ ...filters, year: e.target.value })}
            />
          </label>
          <label>
            Tier
            <select value={filters.tier} onChange={(e) => setFilters({ ...filters, tier: e.target.value })}>
              <option value="">All tiers</option>
              {options.tiers.map((tier) => (
                <option key={tier} value={tier}>
                  {tier}
                </option>
              ))}
            </select>
          </label>
          <label>
            Region
            <select value={filters.region} onChange={(e) => setFilters({ ...filters, region: e.target.value })}>
              <option value="">All regions</option>
              {options.regions.map((region) => (
                <option key={region} value={region}>
                  {region}
                </option>
              ))}
            </select>
          </label>
          <label>
            Minimum spending (VND)
            <input
              type="text"
              inputMode="decimal"
              placeholder="0"
              value={filters.minSpending}
              onChange={(e) => setFilters({ ...filters, minSpending: e.target.value })}
            />
          </label>
          <label>
            Sort by total spent
            <select
              value={filters.sortOrder}
              onChange={(e) => setFilters({ ...filters, sortOrder: e.target.value === 'ASC' ? 'ASC' : 'DESC' })}
            >
              <option value="DESC">Highest first</option>
              <option value="ASC">Lowest first</option>
            </select>
          </label>
          <div className="report-actions">
            <button type="submit" disabled={loading}>
              {loading ? 'Loading...' : 'Search'}
            </button>
            <button type="button" className="secondary" onClick={handleReset}>
              Reset
            </button>
          </div>
        </form>

        <ProblemBox problem={reportProblem} />

        <div className="report-table-wrapper">
          <table className="report-table">
            <thead>
              <tr>
                <th>Account</th>
                <th>Name</th>
                <th>Email</th>
                <th>Region</th>
                <th>Tier</th>
                <th className="num">Bookings</th>
                <th className="num">Total spent</th>
                <th className="num">Average booking</th>
                <th>Last booking</th>
              </tr>
            </thead>
            <tbody>
              {rows.length === 0 && (
                <tr>
                  <td colSpan={9} className="empty">
                    {loading ? 'Loading...' : 'No customer matches the filters.'}
                  </td>
                </tr>
              )}
              {rows.map((row) => (
                <tr key={row.account_id}>
                  <td>{row.account_id}</td>
                  <td>{row.full_name}</td>
                  <td>{row.email}</td>
                  <td>{row.region}</td>
                  <td>
                    <span className="tier-badge">{row.tier_name}</span>
                  </td>
                  <td className="num">{row.booking_count}</td>
                  <td className="num">{formatMoney(row.total_spent)}</td>
                  <td className="num">{formatMoney(row.avg_booking_value)}</td>
                  <td>{row.last_booking ?? '-'}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </section>

      <section className="report-card">
        <h2>Loyalty points of a booking</h2>
        <p className="hint">
          Earned from the actual amount paid (after voucher discounts, split proportionally between tickets and combos).
          1 point = 1,000 VND in reward value.
        </p>
        <details style={{ marginBottom: 12, fontSize: 13 }}>
          <summary style={{ cursor: "pointer", fontWeight: 500, color: "#374151" }}>
            View membership tier reward rates
          </summary>
          <table
            style={{
              width: "100%",
              maxWidth: 420,
              marginTop: 8,
              borderCollapse: "collapse",
              fontSize: 13,
            }}
          >
            <thead>
              <tr style={{ borderBottom: "1px solid #e5e7eb", textAlign: "left" }}>
                <th style={{ padding: "4px 8px" }}>Tier</th>
                <th style={{ padding: "4px 8px" }}>Box Office (Tickets)</th>
                <th style={{ padding: "4px 8px" }}>Concession (Combos)</th>
              </tr>
            </thead>
            <tbody>
              {[
                { tier: "General", ticket: "5%", combo: "3%" },
                { tier: "U22", ticket: "5%", combo: "3%" },
                { tier: "Elite", ticket: "5%", combo: "3%" },
                { tier: "CGV VIP", ticket: "7%", combo: "4%" },
                { tier: "CGV VVIP", ticket: "10%", combo: "5%" },
              ].map((row) => (
                <tr key={row.tier} style={{ borderBottom: "1px solid #f3f4f6" }}>
                  <td style={{ padding: "4px 8px", fontWeight: 500 }}>{row.tier}</td>
                  <td style={{ padding: "4px 8px" }}>{row.ticket}</td>
                  <td style={{ padding: "4px 8px" }}>{row.combo}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </details>
        <form className="report-form" onSubmit={(e) => void handlePointsSubmit(e)}>
          <label style={{ position: "relative" }}>
          Booking ID
          <input
            type="text"
            inputMode="numeric"
            autoComplete="off"
            value={bookingIdText}
            onFocus={() => setShowSuggestions(true)}
            onBlur={() => setShowSuggestions(false)}
            onChange={(e) => {
              setBookingIdText(e.target.value);
              setShowSuggestions(true);
            }}
            placeholder="Enter or select booking ID"
          />

          {showSuggestions && filteredBookings.length > 0 && (
            <ul
              style={{
                position: "absolute",
                top: "100%",
                left: 0,
                minWidth: 300,
                maxHeight: 220,
                overflowY: "auto",
                margin: "4px 0 0",
                padding: 4,
                listStyle: "none",
                background: "#fff",
                border: "1px solid #d1d5db",
                borderRadius: 8,
                boxShadow: "0 8px 20px rgba(0,0,0,0.12)",
                zIndex: 30,
              }}
            >
              {filteredBookings.map((b) => (
                <li
                  key={b.booking_id}
                  onMouseDown={(e) => {
                    e.preventDefault();
                    setBookingIdText(String(b.booking_id));
                    setShowSuggestions(false);
                  }}
                  style={{
                    display: "flex",
                    justifyContent: "space-between",
                    alignItems: "center",
                    gap: 12,
                    padding: "7px 10px",
                    borderRadius: 6,
                    cursor: "pointer",
                    fontSize: 13,
                    color: "#111827",
                  }}
                  onMouseEnter={(e) => (e.currentTarget.style.background = "#f3f4f6")}
                  onMouseLeave={(e) => (e.currentTarget.style.background = "transparent")}
                >
                  <span>
                    <strong>#{b.booking_id}</strong> {b.customer_name}
                  </span>
                  <span style={{ color: "#6b7280", whiteSpace: "nowrap" }}>
                    {Number(b.total_amount).toLocaleString()} VND
                  </span>
                </li>
              ))}
            </ul>
          )}
        </label>
          <div className="report-actions">
            <button type="submit">Calculate points</button>
          </div>
        </form>
        <ProblemBox problem={pointsProblem} />
        {points !== null && (
          <div className="report-success">
            Booking #{points.bookingId} earns <strong>{points.points}</strong> points.
          </div>
        )}
      </section>

      <section className="report-card">
        <h2>Year-end membership review (demo)</h2>
        <p className="hint">Re-evaluates the tier of every customer from the spending of the chosen year. Tiers may go down.</p>
        <form className="report-form" onSubmit={(e) => void handleReviewSubmit(e)}>
          <label>
            Year to close
            <input type="text" inputMode="numeric" value={reviewYear} onChange={(e) => setReviewYear(e.target.value)} />
          </label>
          <div className="report-actions">
            <button type="submit" className="danger">
              Run review
            </button>
          </div>
        </form>
        <ProblemBox problem={reviewProblem} />
        {reviewMessage !== null && <div className="report-success">{reviewMessage}</div>}
      </section>
    </div>
  );
}