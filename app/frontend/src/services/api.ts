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
  booking_count: number;
  sold_seats: number;
  available_seats: number;
  occupancy_rate: number;
}

export interface ShowtimeOccupancyResult {
  showtime_id: number;
  occupancy_rate: number;
  title: string;
  cinema_name: string;
  room_name: string;
  sold_seats: number;
  available_seats: number;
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
  format?: string;
  sort_by?: string;
  sort_dir?: "ASC" | "DESC";
}

export const metadataApi = {
  movies: () => api.get<Movie[]>("/metadata/movies").then((r) => r.data),
  rooms: () => api.get<Room[]>("/metadata/rooms").then((r) => r.data),
  cinemas: () => api.get<Cinema[]>("/metadata/cinemas").then((r) => r.data),
};

export const showtimeApi = {
  list: (filters: ShowtimeFilters) =>
    api.get<Showtime[]>("/showtimes", { params: filters }).then((r) => r.data),
  occupancy: (id: string | number) =>
    api
      .get<ShowtimeOccupancyResult>(`/showtimes/${encodeURIComponent(String(id))}/occupancy`)
      .then((r) => r.data),
  create: (payload: ShowtimePayload) =>
    api.post<Showtime>("/showtimes", payload).then((r) => r.data),
  update: (id: number, payload: ShowtimePayload) =>
    api.put<Showtime>(`/showtimes/${id}`, payload).then((r) => r.data),
  remove: (id: number) =>
    api.delete<{ message: string }>(`/showtimes/${id}`).then((r) => r.data),
};
