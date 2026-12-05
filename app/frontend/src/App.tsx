import { BrowserRouter, NavLink, Navigate, Route, Routes } from "react-router-dom";
import ShowtimeManager from "./pages/ShowtimeManager";
import BookingManager from "./pages/BookingManager";
import PaymentManager from "./pages/PaymentManager";
import ComboManager from "./pages/ComboManager";
import VoucherManager from "./pages/VoucherManager";
import "./App.css";
import "./pages/ShowtimeManager.css";

// App shell. Each screen is mounted directly as its own route and nav link.
export default function App() {
  return (
    <BrowserRouter>
      <nav className="topnav">
        <span className="brand">CGV Booking · Admin</span>
        <NavLink to="/showtimes">Showtimes</NavLink>
        <NavLink to="/bookings">Booking & Tickets</NavLink>
        <NavLink to="/payments">Payments</NavLink>
        <NavLink to="/combos">Combos</NavLink>
        <NavLink to="/vouchers">Vouchers</NavLink>
      </nav>
      <Routes>
        <Route path="/" element={<Navigate to="/showtimes" replace />} />
        <Route path="/showtimes" element={<ShowtimeManager />} />
        <Route path="/bookings" element={<BookingManager />} />
        <Route path="/payments" element={<PaymentManager />} />
        <Route path="/combos" element={<ComboManager />} />
        <Route path="/vouchers" element={<VoucherManager />} />
        <Route path="*" element={<Navigate to="/showtimes" replace />} />
      </Routes>
    </BrowserRouter>
  );
}
