import { useState } from 'react';
import './App.css';
import CustomerReportPage from './pages/CustomerReportPage';
import ShowtimeManager from './pages/ShowtimeManager';
import BookingManager from './pages/BookingManager';
import PaymentManager from './pages/PaymentManager';
import ComboManager from './pages/ComboManager';
import VoucherManager from './pages/VoucherManager';

type Tab = 'reports' | 'showtimes' | 'bookings' | 'payments' | 'combos' | 'vouchers';

export function App() {
  const [activeTab, setActiveTab] = useState<Tab>('showtimes');

  return (
    <div>
      <nav
        style={{
          display: 'flex',
          alignItems: 'center',
          flexWrap: 'wrap',
          gap: 10,
          padding: '12px 24px',
          backgroundColor: '#111827',
          borderBottom: '2px solid #dc2626',
        }}
      >
        <span style={{ color: '#fff', fontWeight: 700, marginRight: 16 }}>
          CGV Booking System
        </span>
        <button
          onClick={() => setActiveTab('showtimes')}
          style={{
            padding: '8px 16px',
            backgroundColor: activeTab === 'showtimes' ? '#dc2626' : '#374151',
            color: '#fff',
            border: 'none',
            borderRadius: 6,
            cursor: 'pointer',
            fontWeight: 600,
          }}
        >
          Showtimes (3.1 &amp; 3.2)
        </button>
        <button
          onClick={() => setActiveTab('reports')}
          style={{
            padding: '8px 16px',
            backgroundColor: activeTab === 'reports' ? '#dc2626' : '#374151',
            color: '#fff',
            border: 'none',
            borderRadius: 6,
            cursor: 'pointer',
            fontWeight: 600,
          }}
        >
          Customer Reports (3.3)
        </button>
        <button
          onClick={() => setActiveTab('bookings')}
          style={{
            padding: '8px 16px',
            backgroundColor: activeTab === 'bookings' ? '#dc2626' : '#374151',
            color: '#fff',
            border: 'none',
            borderRadius: 6,
            cursor: 'pointer',
            fontWeight: 600,
          }}
        >
          Booking & Tickets
        </button>
        <button
          onClick={() => setActiveTab('payments')}
          style={{
            padding: '8px 16px',
            backgroundColor: activeTab === 'payments' ? '#dc2626' : '#374151',
            color: '#fff',
            border: 'none',
            borderRadius: 6,
            cursor: 'pointer',
            fontWeight: 600,
          }}
        >
          Payments
        </button>
        <button
          onClick={() => setActiveTab('combos')}
          style={{
            padding: '8px 16px',
            backgroundColor: activeTab === 'combos' ? '#dc2626' : '#374151',
            color: '#fff',
            border: 'none',
            borderRadius: 6,
            cursor: 'pointer',
            fontWeight: 600,
          }}
        >
          Combos
        </button>
        <button
          onClick={() => setActiveTab('vouchers')}
          style={{
            padding: '8px 16px',
            backgroundColor: activeTab === 'vouchers' ? '#dc2626' : '#374151',
            color: '#fff',
            border: 'none',
            borderRadius: 6,
            cursor: 'pointer',
            fontWeight: 600,
          }}
        >
          Vouchers
        </button>
      </nav>

      {activeTab === 'showtimes' && <ShowtimeManager />}
      {activeTab === 'reports' && <CustomerReportPage />}
      {activeTab === 'bookings' && <BookingManager />}
      {activeTab === 'payments' && <PaymentManager />}
      {activeTab === 'combos' && <ComboManager />}
      {activeTab === 'vouchers' && <VoucherManager />}
    </div>
  );
}

export default App;
