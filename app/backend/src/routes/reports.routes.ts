import { Elysia } from 'elysia';
import * as reports from '../controllers/reports.controller';

export const reportsRoutes = new Elysia({ prefix: '/api/reports' })
  .get('/filters', () => reports.getFilters())
  .get('/customer-spending', ({ query }) => reports.getCustomerSpending(query))
  .get('/booking-points/:bookingId', ({ params }) => reports.getBookingPoints(params.bookingId))
  .post('/annual-review', ({ body }) => reports.runAnnualReview(body as { year?: unknown } | null));