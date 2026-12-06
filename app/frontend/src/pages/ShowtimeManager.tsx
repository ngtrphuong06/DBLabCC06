import { useCallback, useEffect, useMemo, useRef, useState, type FormEvent } from "react";
import {
  errorMessage,
  metadataApi,
  showtimeApi,
  type Cinema,
  type Movie,
  type Room,
  type Showtime,
  type ShowtimeFilters,
  type ShowtimeOccupancyResult,
} from "../services/api";
import "./ShowtimeManager.css";

// Group B (spec 3.1) & Group D (spec 3.2): Showtime add/edit/delete & list/occupancy screen.
//   - List retrieval + search + filter + sort calls sp_list_showtimes (2.3, proc 1).
//   - Room occupancy lookup calls fn_room_occupancy_rate (2.4, fn 2).
//   - Every write calls sp_insert_showtime, sp_update_showtime or sp_delete_showtime (2.1).
// The form only checks shape (required fields, end after start); business rules and
// exact error messages come directly from MySQL SIGNAL statements.

interface FormState {
  movie_id: string;
  room_id: string;
  start: string;
  end: string;
  format: string;
  subtitle: string;
}

type FormErrors = Partial<Record<keyof FormState, string>>;
type SortKey = "start_time" | "title" | "cinema_name" | "slot_minutes" | "occupancy_rate";
type Banner = { kind: "ok" | "err"; text: string } | null;

const EMPTY_FORM: FormState = { movie_id: "", room_id: "", start: "", end: "", format: "2D", subtitle: "" };
const DEFAULT_FILTERS: ShowtimeFilters = { scope: "upcoming", sort_by: "start_time", sort_dir: "ASC" };
const SUBTITLE_OPTIONS = ["Vietnamese subtitles", "English subtitles", "Vietnamese dubbing"];
const FORMAT_FILTER_OPTIONS = ["2D", "3D", "IMAX 2D", "IMAX 3D", "4DX 2D", "4DX 3D", "ScreenX 2D"];
const BUFFER_MINUTES = 15;

// "2026-12-12 19:00:00" -> "2026-12-12T19:00" (value of <input type="datetime-local">)
const toInput = (dbValue: string) => dbValue.slice(0, 16).replace(" ", "T");

const pad = (n: number) => String(n).padStart(2, "0");
const toLocalInput = (d: Date) =>
  `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}`;

function minutesBetween(start: string, end: string): number | null {
  if (!start || !end) return null;
  return Math.round((new Date(end).getTime() - new Date(start).getTime()) / 60000);
}

function formatSuggestions(roomType: string | undefined): string[] {
  switch (roomType) {
    case "IMAX":
      return ["IMAX 2D", "IMAX 3D", "2D"];
    case "4DX":
      return ["4DX 2D", "4DX 3D", "2D"];
    case "ScreenX":
      return ["ScreenX 2D", "2D"];
    default:
      return ["2D", "3D"];
  }
}

function validate(form: FormState): FormErrors {
  const errors: FormErrors = {};
  if (!form.movie_id) errors.movie_id = "Choose a movie.";
  if (!form.room_id) errors.room_id = "Choose a screening room.";
  if (!form.start) errors.start = "Pick the start date and time.";
  if (!form.end) errors.end = "Pick the end date and time.";
  if (!form.format.trim()) errors.format = "Enter the presentation format, e.g. 2D.";
  if (form.start && form.end && new Date(form.end) <= new Date(form.start)) {
    errors.end = "The end time must be after the start time.";
  }
  return errors;
}

export default function ShowtimeManager() {
  const [movies, setMovies] = useState<Movie[]>([]);
  const [rooms, setRooms] = useState<Room[]>([]);
  const [cinemas, setCinemas] = useState<Cinema[]>([]);

  const [filters, setFilters] = useState<ShowtimeFilters>(DEFAULT_FILTERS);
  const [rows, setRows] = useState<Showtime[]>([]);
  const [loading, setLoading] = useState(false);

  const [form, setForm] = useState<FormState>(EMPTY_FORM);
  const [formErrors, setFormErrors] = useState<FormErrors>({});
  const [editingId, setEditingId] = useState<number | null>(null);
  const [saving, setSaving] = useState(false);
  const [banner, setBanner] = useState<Banner>(null);
  const formRef = useRef<HTMLFormElement>(null);

  // ---------- Room Occupancy Checker (fn_room_occupancy_rate) ----------
  const [occInput, setOccInput] = useState("10");
  const [occLoading, setOccLoading] = useState(false);
  const [occResult, setOccResult] = useState<ShowtimeOccupancyResult | null>(null);
  const [occError, setOccError] = useState<string | null>(null);

  // ---------- data loading ----------
  useEffect(() => {
    Promise.all([metadataApi.movies(), metadataApi.rooms(), metadataApi.cinemas()])
      .then(([m, r, c]) => {
        setMovies(m);
        setRooms(r);
        setCinemas(c);
      })
      .catch((err) => setBanner({ kind: "err", text: errorMessage(err) }));
  }, []);

  const loadRows = useCallback(async () => {
    setLoading(true);
    try {
      const clean = Object.fromEntries(Object.entries(filters).filter(([, v]) => v)) as ShowtimeFilters;
      setRows(await showtimeApi.list(clean));
    } catch (err) {
      setBanner({ kind: "err", text: errorMessage(err) });
    } finally {
      setLoading(false);
    }
  }, [filters]);

  // Small delay so typing in the search box does not fire a request per key.
  useEffect(() => {
    const t = setTimeout(loadRows, 250);
    return () => clearTimeout(t);
  }, [loadRows]);

  // ---------- derived values ----------
  const selectedMovie = movies.find((m) => String(m.movie_id) === form.movie_id);
  const selectedRoom = rooms.find((r) => String(r.room_id) === form.room_id);
  const slot = minutesBetween(form.start, form.end);

  const roomsByCinema = useMemo(() => {
    const groups = new Map<string, Room[]>();
    for (const r of rooms) {
      const key = `${r.cinema_name} (${r.city})`;
      groups.set(key, [...(groups.get(key) ?? []), r]);
    }
    return [...groups.entries()];
  }, [rooms]);

  // ---------- form handlers ----------
  const setField = (field: keyof FormState, value: string) => {
    setForm((f) => ({ ...f, [field]: value }));
    setFormErrors((e) => ({ ...e, [field]: undefined }));
  };

  const autoEnd = () => {
    if (!form.start || !selectedMovie) {
      setFormErrors((e) => ({ ...e, end: "Pick a movie and a start time first." }));
      return;
    }
    const end = new Date(new Date(form.start).getTime() + (selectedMovie.duration + BUFFER_MINUTES) * 60000);
    setField("end", toLocalInput(end));
  };

  const resetForm = () => {
    setForm(EMPTY_FORM);
    setFormErrors({});
    setEditingId(null);
  };

  const startEdit = (s: Showtime) => {
    setEditingId(s.showtime_id);
    setForm({
      movie_id: String(s.movie_id),
      room_id: String(s.room_id),
      start: toInput(s.start_time),
      end: toInput(s.end_time),
      format: s.presentation_format,
      subtitle: s.subtitle_option ?? "",
    });
    setFormErrors({});
    setBanner(null);
    formRef.current?.scrollIntoView({ behavior: "smooth", block: "start" });
  };

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    const errors = validate(form);
    setFormErrors(errors);
    if (Object.keys(errors).length > 0) {
      setBanner({ kind: "err", text: "Please fix the highlighted fields." });
      return;
    }

    const payload = {
      movie_id: Number(form.movie_id),
      room_id: Number(form.room_id),
      start_time: form.start,
      end_time: form.end,
      presentation_format: form.format.trim(),
      subtitle_option: form.subtitle.trim() || null,
    };

    setSaving(true);
    try {
      if (editingId === null) {
        const created = await showtimeApi.create(payload);
        setBanner({ kind: "ok", text: `Showtime #${created.showtime_id} created: ${created.title}, ${created.cinema_name} ${created.room_name}.` });
      } else {
        await showtimeApi.update(editingId, payload);
        setBanner({ kind: "ok", text: `Showtime #${editingId} updated.` });
      }
      resetForm();
      await loadRows();
    } catch (err) {
      // The stored procedure's own message, e.g. "RB1: room 1 already has showtime 7 ..."
      setBanner({ kind: "err", text: errorMessage(err) });
    } finally {
      setSaving(false);
    }
  };

  const remove = async (s: Showtime) => {
    const ok = window.confirm(
      `Delete showtime #${s.showtime_id}?\n\n${s.title}\n${s.cinema_name}, ${s.room_name}\n${s.start_time.slice(0, 16)}\n\nThis cannot be undone.`,
    );
    if (!ok) return;
    try {
      const res = await showtimeApi.remove(s.showtime_id);
      setBanner({ kind: "ok", text: res.message });
      if (editingId === s.showtime_id) resetForm();
      await loadRows();
    } catch (err) {
      setBanner({ kind: "err", text: errorMessage(err) });
    }
  };

  const runOccupancyCheck = async (targetId: string) => {
    const trimmed = targetId.trim();
    if (trimmed === "" || !/^-?\d+$/.test(trimmed)) {
      setOccResult(null);
      setOccError("Showtime ID must be an integer (e.g. 10, or -1 / 99999 to test SQL validation).");
      return;
    }

    setOccLoading(true);
    setOccError(null);
    try {
      const res = await showtimeApi.occupancy(trimmed);
      setOccResult(res);
    } catch (err) {
      setOccResult(null);
      setOccError(errorMessage(err));
    } finally {
      setOccLoading(false);
    }
  };

  const handleOccupancySubmit = (e: FormEvent) => {
    e.preventDefault();
    void runOccupancyCheck(occInput);
  };

  const activeSortBy = (filters.sort_by ?? "start_time") as SortKey;
  const activeSortDir = filters.sort_dir ?? "ASC";

  const toggleSort = (key: SortKey) => {
    setFilters((f) => {
      const same = (f.sort_by ?? "start_time") === key;
      const nextDir = same && (f.sort_dir ?? "ASC") === "ASC" ? "DESC" : "ASC";
      return { ...f, sort_by: key, sort_dir: nextDir };
    });
  };
  const sortMark = (key: SortKey) =>
    activeSortBy === key ? (activeSortDir === "ASC" ? " ▲" : " ▼") : "";

  // ---------- render ----------
  return (
    <div className="stm">
      <header className="stm-header">
        <div>
          <h1>Showtime management &amp; schedule list</h1>
          <p className="muted">
            List search/filter/sort calls <code>sp_list_showtimes</code> (2.3); occupancy calls{" "}
            <code>fn_room_occupancy_rate</code> (2.4); add/edit/delete calls{" "}
            <code>sp_insert_showtime</code>, <code>sp_update_showtime</code> and{" "}
            <code>sp_delete_showtime</code> (2.1).
          </p>
        </div>
      </header>

      {banner && (
        <div className={`banner banner-${banner.kind}`} role="alert">
          <span>{banner.text}</span>
          <button type="button" className="link" onClick={() => setBanner(null)} aria-label="Dismiss">
            ✕
          </button>
        </div>
      )}

      <div className="stm-layout">
        {/* ---------------- form ---------------- */}
        <form ref={formRef} className="card form" onSubmit={submit} noValidate>
          <h2>{editingId === null ? "New showtime" : `Edit showtime #${editingId}`}</h2>

          <label>
            Movie
            <select value={form.movie_id} onChange={(e) => setField("movie_id", e.target.value)} className={formErrors.movie_id ? "invalid" : ""}>
              <option value="">Choose a movie…</option>
              {movies.map((m) => (
                <option key={m.movie_id} value={m.movie_id}>
                  {m.title} · {m.duration} min · {m.age_rating}
                </option>
              ))}
            </select>
            {formErrors.movie_id && <small className="field-err">{formErrors.movie_id}</small>}
            {selectedMovie && <small className="muted">Released {selectedMovie.release_date} · {selectedMovie.language}</small>}
          </label>

          <label>
            Screening room
            <select value={form.room_id} onChange={(e) => setField("room_id", e.target.value)} className={formErrors.room_id ? "invalid" : ""}>
              <option value="">Choose a room…</option>
              {roomsByCinema.map(([cinema, list]) => (
                <optgroup key={cinema} label={cinema}>
                  {list.map((r) => (
                    <option key={r.room_id} value={r.room_id}>
                      {r.room_name} · {r.room_type} · {r.capacity} seats
                    </option>
                  ))}
                </optgroup>
              ))}
            </select>
            {formErrors.room_id && <small className="field-err">{formErrors.room_id}</small>}
          </label>

          <div className="row2">
            <label>
              Start
              <input type="datetime-local" value={form.start} onChange={(e) => setField("start", e.target.value)} className={formErrors.start ? "invalid" : ""} />
              {formErrors.start && <small className="field-err">{formErrors.start}</small>}
            </label>
            <label>
              End
              <input type="datetime-local" value={form.end} onChange={(e) => setField("end", e.target.value)} className={formErrors.end ? "invalid" : ""} />
              {formErrors.end && <small className="field-err">{formErrors.end}</small>}
            </label>
          </div>

          <div className="slot-line">
            <button type="button" className="secondary" onClick={autoEnd}>
              Auto end time (+{BUFFER_MINUTES} min)
            </button>
            {slot !== null && selectedMovie && (
              <span className={slot < selectedMovie.duration ? "hint-warn" : "muted"}>
                Slot {slot} min · movie {selectedMovie.duration} min
                {slot < selectedMovie.duration ? " · shorter than the movie (RB2)" : ""}
              </span>
            )}
          </div>

          <div className="row2">
            <label>
              Presentation format
              <input list="format-options" value={form.format} onChange={(e) => setField("format", e.target.value)} className={formErrors.format ? "invalid" : ""} placeholder="2D" />
              <datalist id="format-options">
                {formatSuggestions(selectedRoom?.room_type).map((f) => (
                  <option key={f} value={f} />
                ))}
              </datalist>
              {formErrors.format && <small className="field-err">{formErrors.format}</small>}
            </label>
            <label>
              Subtitle option <span className="muted">(optional)</span>
              <input list="subtitle-options" value={form.subtitle} onChange={(e) => setField("subtitle", e.target.value)} placeholder="None" />
              <datalist id="subtitle-options">
                {SUBTITLE_OPTIONS.map((s) => (
                  <option key={s} value={s} />
                ))}
              </datalist>
            </label>
          </div>

          <div className="actions">
            <button type="submit" className="primary" disabled={saving}>
              {saving ? "Saving…" : editingId === null ? "Create showtime" : "Save changes"}
            </button>
            {editingId !== null && (
              <button type="button" className="secondary" onClick={resetForm}>
                Cancel edit
              </button>
            )}
          </div>
        </form>

        {/* ---------------- right column: list + occupancy checker ---------------- */}
        <div className="stm-main">
          <section className="card occ-card">
            <div className="occ-head">
              <div>
                <h2>Room Occupancy Checker</h2>
                <p className="muted small">
                  Calls MySQL function <code>fn_room_occupancy_rate(p_showtime_id)</code> using a cursor over{" "}
                  <code>Seat</code>. Try <code>10</code> (33.33%), <code>12</code> (0%), or{" "}
                  <code>-1</code> / <code>99999</code> for validation errors.
                </p>
              </div>
              <form className="occ-form" onSubmit={handleOccupancySubmit} noValidate>
                <input
                  type="text"
                  value={occInput}
                  onChange={(e) => setOccInput(e.target.value)}
                  placeholder="Showtime ID…"
                  aria-label="Showtime ID for occupancy check"
                />
                <button type="submit" className="primary" disabled={occLoading}>
                  {occLoading ? "Checking…" : "Check occupancy"}
                </button>
              </form>
            </div>

            {occError && (
              <div className="occ-msg occ-err" role="alert">
                {occError}
              </div>
            )}
            {occResult && (
              <div className="occ-msg occ-ok">
                <strong>
                  Showtime #{occResult.showtime_id} — {occResult.title}
                </strong>{" "}
                ({occResult.cinema_name} · {occResult.room_name}):{" "}
                <span className="occ-rate">{occResult.occupancy_rate.toFixed(2)}%</span> occupied (
                {occResult.sold_seats} / {occResult.available_seats} available seats)
              </div>
            )}
          </section>

          <section className="card list">
            <div className="filters">
              <input
                placeholder="Search movie, cinema, or room…"
                value={filters.q ?? ""}
                onChange={(e) => setFilters((f) => ({ ...f, q: e.target.value }))}
              />
              <select
                value={filters.cinema ?? ""}
                onChange={(e) => setFilters((f) => ({ ...f, cinema: e.target.value }))}
              >
                <option value="">All cinemas</option>
                {cinemas.map((c) => (
                  <option key={c.cinema_name} value={c.cinema_name}>
                    {c.cinema_name}
                  </option>
                ))}
              </select>
              <select
                value={filters.movie_id ?? ""}
                onChange={(e) => setFilters((f) => ({ ...f, movie_id: e.target.value }))}
              >
                <option value="">All movies</option>
                {movies.map((m) => (
                  <option key={m.movie_id} value={m.movie_id}>
                    {m.title}
                  </option>
                ))}
              </select>
              <select
                value={filters.format ?? ""}
                onChange={(e) => setFilters((f) => ({ ...f, format: e.target.value }))}
              >
                <option value="">All formats</option>
                {FORMAT_FILTER_OPTIONS.map((fmt) => (
                  <option key={fmt} value={fmt}>
                    {fmt}
                  </option>
                ))}
              </select>
              <input
                type="date"
                value={filters.date ?? ""}
                onChange={(e) => setFilters((f) => ({ ...f, date: e.target.value }))}
                title="Show date"
              />
              <select
                value={filters.scope ?? "all"}
                onChange={(e) => setFilters((f) => ({ ...f, scope: e.target.value }))}
              >
                <option value="upcoming">Upcoming</option>
                <option value="past">Past</option>
                <option value="all">All</option>
              </select>
              <button type="button" className="link" onClick={() => setFilters(DEFAULT_FILTERS)}>
                Reset
              </button>
            </div>

            <div className="table-wrap">
              <table>
                <thead>
                  <tr>
                    <th>#</th>
                    <th className="sortable" onClick={() => toggleSort("title")}>
                      Movie{sortMark("title")}
                    </th>
                    <th className="sortable" onClick={() => toggleSort("cinema_name")}>
                      Cinema / room{sortMark("cinema_name")}
                    </th>
                    <th className="sortable" onClick={() => toggleSort("start_time")}>
                      Time{sortMark("start_time")}
                    </th>
                    <th className="sortable" onClick={() => toggleSort("slot_minutes")}>
                      Slot{sortMark("slot_minutes")}
                    </th>
                    <th>Format</th>
                    <th className="sortable" onClick={() => toggleSort("occupancy_rate")}>
                      Occupancy{sortMark("occupancy_rate")}
                    </th>
                    <th />
                  </tr>
                </thead>
                <tbody>
                  {rows.map((s) => {
                    const nextDay = s.end_time.slice(0, 10) !== s.start_time.slice(0, 10);
                    return (
                      <tr
                        key={s.showtime_id}
                        className={`${s.has_started ? "past" : ""} ${editingId === s.showtime_id ? "editing" : ""}`}
                      >
                        <td>{s.showtime_id}</td>
                        <td>
                          <strong>{s.title}</strong>
                          <div className="muted small">
                            {s.age_rating} · {s.duration} min
                          </div>
                        </td>
                        <td>
                          {s.cinema_name}
                          <div className="muted small">
                            {s.room_name} · {s.room_type}
                          </div>
                        </td>
                        <td>
                          {s.start_time.slice(0, 10)}
                          <div className="small">
                            {s.start_time.slice(11, 16)}–{s.end_time.slice(11, 16)}
                            {nextDay && <span className="tag">+1 day</span>}
                            {s.has_started ? <span className="tag tag-past">past</span> : null}
                          </div>
                        </td>
                        <td>{s.slot_minutes} min</td>
                        <td>
                          {s.presentation_format}
                          <div className="muted small">{s.subtitle_option ?? "No subtitles"}</div>
                        </td>
                        <td>
                          <button
                            type="button"
                            className="occ-pill"
                            onClick={() => {
                              setOccInput(String(s.showtime_id));
                              void runOccupancyCheck(String(s.showtime_id));
                            }}
                            title="Inspect via fn_room_occupancy_rate"
                          >
                            {s.occupancy_rate.toFixed(2)}%
                          </button>
                          <div className="muted small">
                            {s.sold_seats}/{s.available_seats} seats
                            {s.booking_count > 0 && (
                              <span className="tag tag-booked">{s.booking_count} booking(s)</span>
                            )}
                          </div>
                        </td>
                        <td className="row-actions">
                          <button type="button" className="secondary" onClick={() => startEdit(s)}>
                            Edit
                          </button>
                          <button type="button" className="danger" onClick={() => remove(s)}>
                            Delete
                          </button>
                        </td>
                      </tr>
                    );
                  })}
                  {!loading && rows.length === 0 && (
                    <tr>
                      <td colSpan={8} className="empty">
                        No showtimes match these filters.
                      </td>
                    </tr>
                  )}
                </tbody>
              </table>
            </div>
            <p className="muted small">{loading ? "Loading…" : `${rows.length} showtime(s)`}</p>
          </section>
        </div>
      </div>
    </div>
  );
}
