import axios from "axios";

export const api = axios.create({
  baseURL: import.meta.env.VITE_API_URL ?? "http://localhost:5000/api",
  timeout: 10000,
});

// The backend always answers errors as { message }. Fall back to a clear
// sentence when the server cannot be reached at all.
export function errorMessage(err: unknown): string {
  if (axios.isAxiosError(err)) {
    const data = err.response?.data as { message?: string } | undefined;
    if (data?.message) return data.message;
    if (!err.response) return "Cannot reach the backend. Is it running on port 5000 (bun run dev)?";
    return `Request failed with status ${err.response.status}`;
  }
  return err instanceof Error ? err.message : String(err);
}

export interface Movie {
  movie_id: number;
  title: string;
  duration: number;
  release_date: string;
  age_rating: string;
  language: string;
}

export interface Room {
  room_id: number;
  cinema_name: string;
  room_name: string;
  room_type: string;
  capacity: number;
  city: string;
}

export interface Cinema {
  cinema_name: string;
  city: string;
}

export interface Showtime {
  showtime_id: number;
  movie_id: number;
  title: string;
  duration: number;
  age_rating: string;
  room_id: number;
  room_name: string;
  room_type: string;
  capacity: number;
  cinema_name: string;
  city: string;
  start_time: string;
  end_time: string;
  slot_minutes: number;
  presentation_format: string;
  subtitle_option: string | null;
  has_started: number;
}

export interface ShowtimePayload {
  movie_id: number | null;
  room_id: number | null;
  start_time: string;
  end_time: string;
  presentation_format: string;
  subtitle_option: string | null;
}

export interface ShowtimeFilters {
  cinema?: string;
  movie_id?: string;
  date?: string;
  scope?: string;
  q?: string;
}

// ===== GROUP C TYPES (BOOKING, PAYMENT, VOUCHER & COMBO) =====
export interface CustomerOption {
  account_id: string;
  full_name: string;
  tier_name: string;
}

export interface VoucherItem {
  voucher_code: string;
  discount_amount: number | null;
  discount_percentage: number | null;
  min_order_value: number;
  valid_from: string;
  valid_to: string;
  account_id: string | null;
  owner_name?: string | null;
  used_in_booking_id?: number | null;
  computed_status: "ACTIVE" | "USED" | "EXPIRED" | "UPCOMING";
}

export interface VoucherPayload {
  voucher_code: string;
  discount_type: "AMOUNT" | "PERCENTAGE";
  discount_value: number;
  min_order_value: number;
  valid_from: string;
  valid_to: string;
  account_id: string | null;
}

export interface ComboItem {
  combo_id: number;
  name: string;
  description: string | null;
  image_url: string | null;
  status: "Available" | "Unavailable";
  price: number;
}

export interface ComboPayload {
  name: string;
  description: string | null;
  image_url: string | null;
  status: "Available" | "Unavailable";
  price: number;
}

export interface SeatMapItem {
  room_id: number;
  seat_row: string;
  seat_number: number;
  type: "Standard" | "VIP" | "Sweetbox";
  physical_status: "Available" | "Unavailable";
  booking_state: "AVAILABLE" | "BOOKED" | "UNAVAILABLE";
}

export interface BookingSummary {
  booking_id: number;
  booking_datetime: string;
  total_amount: number;
  account_id: string;
  customer_name: string;
  showtime_id: number;
  movie_title: string;
  cinema_name: string;
  room_id: number;
  room_name: string;
  showtime_start: string;
  voucher_code: string | null;
  active_tickets: number;
  total_paid: number;
}

export interface BookingDetailResponse {
  booking: BookingSummary;
  tickets: Array<{
    ticket_id: number;
    price: number;
    qr_code: string;
    status: "Valid" | "Used" | "Cancelled";
    room_id: number;
    seat_row: string;
    seat_number: number;
    seat_type: string;
  }>;
  combos: Array<{
    booking_id: number;
    combo_id: number;
    combo_name: string;
    quantity: number;
    unit_price: number;
    subtotal: number;
  }>;
  payments: PaymentRecord[];
}

export interface CreateBookingPayload {
  account_id: string;
  showtime_id: number;
  booking_datetime?: string;
  seats: Array<{
    room_id: number;
    seat_row: string;
    seat_number: number;
    price: number;
  }>;
  combos: Array<{
    combo_id: number;
    quantity: number;
  }>;
  voucher_code?: string | null;
}

export interface PaymentRecord {
  payment_id: number;
  booking_id: number;
  amount: number;
  payment_time: string;
  transaction_code: string;
  payment_status: "Success" | "Refunded";
  payment_type: "Credit_Card" | "E_Wallet" | "CGV_Giftcard";
  booking_total: number;
  customer_name: string;
  card_number?: string;
  card_holder_name?: string;
  bank_name?: string;
  wallet_provider?: string;
  phone_number?: string;
  cgv_giftcard_id?: string;
  balance_used?: number;
}

export interface CreatePaymentPayload {
  booking_id: number;
  amount: number;
  payment_type: "Credit_Card" | "E_Wallet" | "CGV_Giftcard";
  transaction_code?: string;
  card_number?: string;
  card_holder_name?: string;
  bank_name?: string;
  wallet_provider?: string;
  phone_number?: string;
  cgv_giftcard_id?: string;
}

export const metadataApi = {
  movies: () => api.get<Movie[]>("/metadata/movies").then((r) => r.data),
  rooms: () => api.get<Room[]>("/metadata/rooms").then((r) => r.data),
  cinemas: () => api.get<Cinema[]>("/metadata/cinemas").then((r) => r.data),
  customers: () => api.get<CustomerOption[]>("/metadata/customers").then((r) => r.data),
};

export const showtimeApi = {
  list: (filters: ShowtimeFilters) =>
    api.get<Showtime[]>("/showtimes", { params: filters }).then((r) => r.data),
  create: (payload: ShowtimePayload) =>
    api.post<Showtime>("/showtimes", payload).then((r) => r.data),
  update: (id: number, payload: ShowtimePayload) =>
    api.put<Showtime>(`/showtimes/${id}`, payload).then((r) => r.data),
  remove: (id: number) =>
    api.delete<{ message: string }>(`/showtimes/${id}`).then((r) => r.data),
};

// ===== GROUP C API CALLS =====
export const voucherApi = {
  list: (params?: { search?: string; status?: string; sort?: string }) =>
    api.get<{ data: VoucherItem[] }>("/vouchers", { params }).then((r) => r.data.data),
  create: (payload: VoucherPayload) =>
    api.post<{ message: string }>("/vouchers", payload).then((r) => r.data),
  update: (code: string, payload: VoucherPayload) =>
    api.put<{ message: string }>(`/vouchers/${code}`, payload).then((r) => r.data),
  remove: (code: string) =>
    api.delete<{ message: string }>(`/vouchers/${code}`).then((r) => r.data),
};

export const comboApi = {
  list: (params?: { search?: string; status?: string; sort?: string }) =>
    api.get<{ data: ComboItem[] }>("/combos", { params }).then((r) => r.data.data),
  create: (payload: ComboPayload) =>
    api.post<{ message: string }>("/combos", payload).then((r) => r.data),
  update: (id: number, payload: ComboPayload) =>
    api.put<{ message: string }>(`/combos/${id}`, payload).then((r) => r.data),
  remove: (id: number) =>
    api.delete<{ message: string }>(`/combos/${id}`).then((r) => r.data),
};

export const bookingApi = {
  list: (params?: { search?: string; payment_state?: string; sort?: string }) =>
    api.get<{ data: BookingSummary[] }>("/bookings", { params }).then((r) => r.data.data),
  detail: (id: number) =>
    api.get<{ data: BookingDetailResponse }>(`/bookings/${id}`).then((r) => r.data.data),
  seats: (showtimeId: number) =>
    api.get<{ data: SeatMapItem[] }>(`/showtimes/${showtimeId}/seats`).then((r) => r.data.data),
  create: (payload: CreateBookingPayload) =>
    api.post<{ message: string; booking_id: number }>("/bookings", payload).then((r) => r.data),
  applyVoucher: (id: number, voucher_code: string | null) =>
    api.patch<{ message: string }>(`/bookings/${id}/voucher`, { voucher_code }).then((r) => r.data),
  cancelTicket: (ticketId: number) =>
    api.patch<{ message: string }>(`/tickets/${ticketId}/cancel`).then((r) => r.data),
};

export const paymentApi = {
  list: (params?: { search?: string; payment_type?: string; payment_status?: string }) =>
    api.get<{ data: PaymentRecord[] }>("/payments", { params }).then((r) => r.data.data),
  create: (payload: CreatePaymentPayload) =>
    api.post<{ message: string }>("/payments", payload).then((r) => r.data),
  verifyRb6: (bookingId: number) =>
    api.post<{ message: string }>(`/bookings/${bookingId}/verify-payment`).then((r) => r.data),
};
