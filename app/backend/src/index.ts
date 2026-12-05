import { cors } from "@elysiajs/cors";
import { Elysia } from "elysia";
import { pool } from "./config/db";
import { toHttpError } from "./middlewares/errorHandler";
import { metadataRoutes } from "./routes/metadata.routes";
import { reportsRoutes } from "./routes/reports.routes";
import { showtimesRoutes } from "./routes/showtimes.routes";
import { bookingsRoutes } from "./routes/bookings.routes";
import { paymentsRoutes } from "./routes/payments.routes";
import { combosRoutes } from "./routes/combos.routes";
import { vouchersRoutes } from "./routes/vouchers.routes";

const port = Number(process.env.PORT ?? 5000);

const app = new Elysia()
  .use(cors())
  // Registered before the routes so it applies to all of them.
  .onError({ as: "global" }, ({ code, error, set }) => {
    if (code === "NOT_FOUND") {
      set.status = 404;
      return { message: "Route not found" };
    }
    const { status, message } = toHttpError(error);
    set.status = status;
    return { message };
  })
  .get("/api/health", async () => {
    await pool.query("SELECT 1");
    return { status: "ok", database: process.env.DB_NAME ?? "cgv_booking_system" };
  })
  .use(metadataRoutes)
  .use(showtimesRoutes)
  // Other groups: add their route plugins here (e.g. reportsRoutes).
  .use(reportsRoutes)
  .use(bookingsRoutes)
  .use(paymentsRoutes)
  .use(combosRoutes)
  .use(vouchersRoutes)
  .listen(port);

console.log(`Backend running at http://localhost:${app.server?.port}/api`);
