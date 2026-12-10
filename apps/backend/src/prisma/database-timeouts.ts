import { SYNC_TRANSACTION } from './sync-transaction';

/**
 * How long the database may keep a caller waiting.
 *
 * The driver's defaults are "for ever", twice: for a free connection, and for
 * the answer to a statement. A database that stalls without closing its
 * connections (a paused container, a stuck disk, a long lock) then holds every
 * request for as long as it stalls. The edge gives up after 30 s; the process
 * went on waiting, and worked the whole queue off once the database was back.
 */
export interface DatabaseTimeouts {
  /** Waiting for a connection: a free one of the pool, or a new one to open. */
  connectMs: number;
  /** One statement, enforced by PostgreSQL itself, which cancels it. */
  statementMs: number;
  /** Explicit pg.Pool ceiling rather than relying on the driver default (10). */
  maxConnections?: number;
}

/** Injection token of the budget the process's root module chose. */
export const DATABASE_TIMEOUTS = Symbol('DATABASE_TIMEOUTS');

/**
 * The HTTP API. Its reads are short, indexed queries: a few milliseconds of
 * database time per request (docs/performance-baseline.md §7). Ten seconds is
 * a statement that has gone wrong, and together with the wait for a connection
 * it still ends inside the 30 s the edge allows.
 */
export const API_DATABASE_TIMEOUTS: DatabaseTimeouts = {
  connectMs: 5_000,
  statementMs: 10_000,
  maxConnections: 20,
};

/**
 * The worker and the one-off sync and seed commands. A statement may take as
 * long as the transaction it runs in is allowed to (`SYNC_TRANSACTION`); a
 * shorter limit would cancel an import the transaction would have let finish.
 */
export const SYNC_DATABASE_TIMEOUTS: DatabaseTimeouts = {
  connectMs: 5_000,
  statementMs: SYNC_TRANSACTION.timeout,
  maxConnections: 5,
};

/** The pool options of the pg driver for `connectionString` and `timeouts`. */
export function databasePoolConfig(
  connectionString: string,
  timeouts: DatabaseTimeouts,
): {
  connectionString: string;
  connectionTimeoutMillis: number;
  statement_timeout: number;
  max?: number;
} {
  return {
    connectionString,
    connectionTimeoutMillis: timeouts.connectMs,
    statement_timeout: timeouts.statementMs,
    ...(timeouts.maxConnections !== undefined ? { max: timeouts.maxConnections } : {}),
  };
}
