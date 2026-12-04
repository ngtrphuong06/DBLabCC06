import { BrowserRouter, NavLink, Navigate, Route, Routes } from "react-router-dom";
import ShowtimeManager from "./pages/ShowtimeManager";
import "./App.css";

// App shell. Each group adds its page as a route + a nav link.
export default function App() {
  return (
    <BrowserRouter>
      <nav className="topnav">
        <span className="brand">CGV Booking · Admin</span>
        <NavLink to="/showtimes">Showtimes (3.1)</NavLink>
      </nav>
      <Routes>
        <Route path="/" element={<Navigate to="/showtimes" replace />} />
        <Route path="/showtimes" element={<ShowtimeManager />} />
        <Route path="*" element={<Navigate to="/showtimes" replace />} />
      </Routes>
    </BrowserRouter>
  );
}
