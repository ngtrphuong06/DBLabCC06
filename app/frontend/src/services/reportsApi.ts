import axios from 'axios';

const api = axios.create({
  baseURL: import.meta.env.VITE_API_URL ?? 'http://localhost:5000/api',
});

export interface CustomerSpendingRow {
  account_id: string;
  full_name: string;
  email: string;
  region: string;
  tier_name: string;
  booking_count: number;
  total_spent: number;
  avg_booking_value: number;
  last_booking: string | null;
}

export interface ReportFilters {
  year: string;
  tier: string;
  region: string;
  minSpending: string;
  sortOrder: 'ASC' | 'DESC';
}

export interface FilterOptions {
  tiers: string[];
  regions: string[];
}

export interface BookingPoints {
  bookingId: number;
  points: number;
}

export interface AnnualReviewResult {
  year: number;
  customers: number;
  message: string;
}

interface ApiResponse<T> {
  success: boolean;
  data: T;
}

// Turns any error into the text shown to the user. For database errors this is the
// MESSAGE_TEXT of the SIGNAL statement (or the MySQL constraint message).
export function getErrorMessage(error: unknown): string {
  if (axios.isAxiosError(error)) {
    // The backend answers { message } (shared error handler of the project)
    const data = error.response?.data as { message?: string; error?: { message?: string } } | undefined;
    const message = data?.message ?? data?.error?.message;
    if (message) return message;
    if (!error.response) return 'Cannot reach the server. Is the backend running?';
    return error.message;
  }
  return 'Unexpected error.';
}

export async function fetchFilterOptions(): Promise<FilterOptions> {
  const response = await api.get<ApiResponse<FilterOptions>>('/reports/filters');
  return response.data.data;
}

// Calls sp_customer_spending_report
export async function fetchCustomerSpending(filters: ReportFilters): Promise<CustomerSpendingRow[]> {
  const response = await api.get<ApiResponse<CustomerSpendingRow[]>>('/reports/customer-spending', {
    params: {
      year: filters.year,
      tier: filters.tier,
      region: filters.region,
      minSpending: filters.minSpending,
      sortOrder: filters.sortOrder,
    },
  });
  return response.data.data;
}

// Calls fn_calc_booking_points
export async function fetchBookingPoints(bookingId: number): Promise<BookingPoints> {
  const response = await api.get<ApiResponse<BookingPoints>>(`/reports/booking-points/${bookingId}`);
  return response.data.data;
}

// Calls sp_annual_membership_review (demo only: changes data)
export async function runAnnualReview(year: number): Promise<AnnualReviewResult> {
  const response = await api.post<ApiResponse<AnnualReviewResult>>('/reports/annual-review', { year });
  return response.data.data;
}