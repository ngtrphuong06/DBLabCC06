import { Elysia } from "elysia";
import {
  createShowtime,
  deleteShowtime,
  getShowtime,
  getShowtimeOccupancy,
  listShowtimes,
  parseId,
  parseShowtimeInput,
  updateShowtime,
  type ShowtimeFilters,
} from "../controllers/showtimes.controller";

// Group B (3.1) & Group D (3.2): Showtime listing, occupancy & add/edit/delete
//   GET    /api/showtimes?cinema=&movie_id=&date=&scope=upcoming|past|all&q=&format=&sort_by=&sort_dir=  -> sp_list_showtimes
//   GET    /api/showtimes/:id/occupancy  -> fn_room_occupancy_rate
//   GET    /api/showtimes/:id
//   POST   /api/showtimes                -> sp_insert_showtime
//   PUT    /api/showtimes/:id            -> sp_update_showtime
//   DELETE /api/showtimes/:id            -> sp_delete_showtime
export const showtimesRoutes = new Elysia({ prefix: "/api/showtimes" })
  .get("/", ({ query }) => listShowtimes(query as ShowtimeFilters))
  .get("/:id/occupancy", ({ params }) => getShowtimeOccupancy(params.id))
  .get("/:id", ({ params }) => getShowtime(parseId(params.id)))
  .post("/", async ({ body, set }) => {
    const created = await createShowtime(parseShowtimeInput(body));
    set.status = 201;
    return created;
  })
  .put("/:id", ({ params, body }) => updateShowtime(parseId(params.id), parseShowtimeInput(body)))
  .delete("/:id", ({ params }) => deleteShowtime(parseId(params.id)));
