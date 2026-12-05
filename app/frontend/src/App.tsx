import { useState } from 'react';
import CustomerReportPage from './pages/CustomerReportPage';
import ShowtimeManager from './pages/ShowtimeManager';

type Tab = 'reports' | 'showtimes';

export function App() {
  const [activeTab, setActiveTab] = useState<Tab>('showtimes');

  return (
    <div>
      <nav
        style={{
          display: 'flex',
          alignItems: 'center',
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
          Showtime Manager (3.1)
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
      </nav>

      {activeTab === 'showtimes' && <ShowtimeManager />}
      {activeTab === 'reports' && <CustomerReportPage />}
    </div>
  );
}

export default App;