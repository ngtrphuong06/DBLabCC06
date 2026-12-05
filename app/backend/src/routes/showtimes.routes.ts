import { Elysia } from "elysia";
import {
  createShowtime,
  deleteShowtime,
  getShowtime,
  listShowtimes,
  parseId,
  parseShowtimeInput,
  updateShowtime,
  type ShowtimeFilters,
} from "../controllers/showtimes.controller";

// Group B, spec 3.1: Showtime add / edit / delete
//   GET    /api/showtimes?cinema=&movie_id=&date=&scope=upcoming|past|all&q=
//   GET    /api/showtimes/:id
//   POST   /api/showtimes        -> sp_insert_showtime
//   PUT    /api/showtimes/:id    -> sp_update_showtime
//   DELETE /api/showtimes/:id    -> sp_delete_showtime
export const showtimesRoutes = new Elysia({ prefix: "/api/showtimes" })
  .get("/", ({ query }) => listShowtimes(query as ShowtimeFilters))
  .get("/:id", ({ params }) => getShowtime(parseId(params.id)))
  .post("/", async ({ body, set }) => {
    const created = await createShowtime(parseShowtimeInput(body));
    set.status = 201;
    return created;
  })
  .put("/:id", ({ params, body }) => updateShowtime(parseId(params.id), parseShowtimeInput(body)))
  .delete("/:id", ({ params }) => deleteShowtime(parseId(params.id)));
