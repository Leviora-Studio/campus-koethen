/**
 * Tells a database that cannot answer right now from a statement that is
 * wrong.
 *
 * Both used to leave as `500 INTERNAL_ERROR`. The first is a temporary state a
 * client may retry — the very case the connection and statement limits of
 * `database-timeouts.ts` exist for — and the documented answers for it are
 * `504 UPSTREAM_TIMEOUT` and `503 UPSTREAM_UNAVAILABLE`.
 *
 * The match is deliberately narrow: named Prisma codes, PostgreSQL's own
 * SQLSTATE as the pg driver adapter hands it on, and the two literal messages
 * of the pg driver, which carry no code. Anything else stays a 500. The shapes
 * are pinned against a real PostgreSQL in
 * `test/database-timeouts.integration.spec.ts`.
 */
export type DatabaseFailureKind = 'timeout' | 'unavailable';

/** Prisma: server did not answer in time, operation timed out, pool timed out. */
const PRISMA_TIMEOUT_CODES = new Set(['P1002', 'P1008', 'P2024']);

/** Prisma: server unreachable, connection closed by the server. */
const PRISMA_UNAVAILABLE_CODES = new Set(['P1001', 'P1017']);

/** PostgreSQL `query_canceled`: what `statement_timeout` raises. */
const SQLSTATE_QUERY_CANCELED = '57014';

/**
 * PostgreSQL: admin shutdown, crash shutdown, cannot connect now (starting
 * up), too many connections. Class 08 (connection exception) is matched by
 * its prefix.
 */
const SQLSTATE_UNAVAILABLE = new Set(['57P01', '57P02', '57P03', '53300']);

/**
 * The pg driver's errors for a pool without a free connection and for a
 * connection that was not established in `connectionTimeoutMillis`. They are
 * plain `Error`s without a code, so the exact message is all there is.
 */
const DRIVER_TIMEOUT_MESSAGES = new Set([
  'timeout exceeded when trying to connect',
  'Connection terminated due to connection timeout',
]);

function field(value: unknown, key: string): unknown {
  return typeof value === 'object' && value !== null
    ? (value as Record<string, unknown>)[key]
    : undefined;
}

export function databaseFailureKind(error: unknown): DatabaseFailureKind | null {
  if (!(error instanceof Error)) return null;

  const cause = field(field(field(error, 'meta'), 'driverAdapterError'), 'cause');
  const originalCode = field(cause, 'originalCode');
  if (typeof originalCode === 'string') {
    if (originalCode === SQLSTATE_QUERY_CANCELED) return 'timeout';
    if (originalCode.startsWith('08') || SQLSTATE_UNAVAILABLE.has(originalCode)) {
      return 'unavailable';
    }
  }

  const code = field(error, 'code');
  if (typeof code === 'string') {
    if (PRISMA_TIMEOUT_CODES.has(code)) return 'timeout';
    if (PRISMA_UNAVAILABLE_CODES.has(code)) return 'unavailable';
  }

  return DRIVER_TIMEOUT_MESSAGES.has(error.message) ? 'timeout' : null;
}
