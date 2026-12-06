// Turns every error into { message } JSON with a fitting HTTP status, so the
// frontend can show the exact reason (e.g. the text of a stored-procedure SIGNAL).

export class AppError extends Error {
  constructor(public status: number, message: string) {
    super(message);
  }
}
type MysqlError = Error & { errno?: number; code?: string; sqlMessage?: string };

export function toHttpError(error: unknown): { status: number; message: string } {
  if (error instanceof AppError) {
    return { status: error.status, message: error.message };
  }
const customStatus = (error as { statusCode?: unknown })?.statusCode;
  if (typeof customStatus === "number" && Number.isInteger(customStatus) && customStatus >= 400 && customStatus < 600) {
    const msg = error instanceof Error ? error.message : "Request failed.";
    return { status: customStatus, message: msg };
}

  const e = error as MysqlError;

  switch (e.errno) {
    // SIGNAL SQLSTATE '45000' from our procedures / triggers: business-rule violation
    case 1644:
      return { status: 400, message: e.sqlMessage ?? e.message };
    // CHECK constraint violated
    case 3819:
      return { status: 400, message: `Invalid value: ${e.sqlMessage ?? e.message}` };
    // UNIQUE / PRIMARY KEY duplicate
    case 1062:
      return { status: 409, message: `Already exists: ${e.sqlMessage ?? e.message}` };
    // Foreign key: parent row still referenced / child points to nothing
    case 1451:
      return { status: 409, message: "This record is still used by other data and cannot be changed or deleted." };
    case 1452:
      return { status: 400, message: "A referenced record does not exist." };
    // Value exceeds VARCHAR/CHAR column length
    case 1406:
      return { status: 400, message: `Value is too long: ${e.sqlMessage ?? e.message}` };
    // Invalid ENUM / truncated column value
    case 1265:
      return { status: 400, message: `Invalid option or value: ${e.sqlMessage ?? e.message}` };
  }

  if (e.code === "ECONNREFUSED") {
    return { status: 503, message: "Cannot reach MySQL on 127.0.0.1:3306. Is the MySQL80 service running?" };
  }
  if (e.code === "ER_ACCESS_DENIED_ERROR") {
    return { status: 503, message: "MySQL refused the login. Check DB_USER / DB_PASSWORD in app/backend/.env." };
  }

  console.error(error);
  return { status: 500, message: "Unexpected server error. See the backend console for details." };
}
