import { cors } from '@elysiajs/cors';
import { Elysia } from 'elysia';
import { pool } from './config/db';
import { errorHandler } from './middlewares/errorHandler';
import { reportsRoutes } from './routes/reports.routes';

const port = Number(process.env.PORT ?? 3000);

new Elysia()
  .use(cors({ origin: process.env.CORS_ORIGIN ?? 'http://localhost:5173' }))
  .use(errorHandler)
  .get('/api/health', async () => {
    await pool.query('SELECT 1');
    return { status: 'ok' };
  })
  .use(reportsRoutes)
  .listen(port);

console.log(`API running at http://localhost:${port}`);