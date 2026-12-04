import { Elysia } from 'elysia';

// Error thrown by our own code for invalid request data (HTTP 400).
export class HttpError extends Error {
  status: number;

  constructor(status: number, message: string) {
    super(message);
    this.status = status;
  }
}

interface MysqlError extends Error {
  errno: number;
  code?: string;
  sqlState?: string;
  sqlMessage: string;
}

function isMysqlError(error: unknown): error is MysqlError {
  return typeof error === 'object' && error !== null && 'errno' in error && 'sqlMessage' in error;
}

// 1644 = SIGNAL SQLSTATE '45000' (business rule / input validation in a trigger, procedure or function)
// 3819 = CHECK constraint violated, 1048 = NOT NULL, 1406 = data too long, 1264 = out of range, 1366 = incorrect value
const BAD_REQUEST_ERRNOS = new Set([1644, 3819, 1048, 1406, 1264, 1366]);
// 1062 = UNIQUE / PRIMARY KEY duplicate, 1451 = row is referenced by a FK, 1452 = referenced row does not exist
const CONFLICT_ERRNOS = new Set([1062, 1451, 1452]);

function fail(code: string, message: string, errno?: number) {
  return { success: false, error: { code, message, errno } };
}

// Registered with `as: 'global'` so it also covers routes defined in other plugins.
export const errorHandler = new Elysia({ name: 'error-handler' }).onError(
  { as: 'global' },
  ({ code, error, set }) => {
    if (code === 'NOT_FOUND') {
      set.status = 404;
      return fail('NOT_FOUND', 'Route not found.');
    }

    if (error instanceof HttpError) {
      set.status = error.status;
      return fail('VALIDATION_ERROR', error.message);
    }

    if (isMysqlError(error)) {
      if (BAD_REQUEST_ERRNOS.has(error.errno)) {
        set.status = 400;
        // For errno 1644 this is exactly the MESSAGE_TEXT written in the SIGNAL statement
        return fail(
          error.errno === 1644 ? 'BUSINESS_RULE_VIOLATION' : 'CONSTRAINT_VIOLATION',
          error.sqlMessage,
          error.errno,
        );
      }
      if (CONFLICT_ERRNOS.has(error.errno)) {
        set.status = 409;
        return fail('CONFLICT', error.sqlMessage, error.errno);
      }
      console.error('[mysql]', error.errno, error.sqlMessage);
      set.status = 500;
      return fail('DATABASE_ERROR', 'Unexpected database error. See the server log.', error.errno);
    }

    console.error('[server]', error);
    set.status = 500;
    return fail('INTERNAL_ERROR', 'Unexpected server error.');
  },
);