/**
 * Options of every interactive transaction a sync runs.
 *
 * Prisma's default gives an interactive transaction 5 s, and 2 s to start.
 * A busy database (a vacuum, the API's reads, a slow disk) can push a real
 * import past that. The transaction is rolled back, so nothing is lost, but
 * the source stays stale until the next tick. The writes are batched, so the
 * limit only has to cover a slow moment, not a slow design.
 */
export const SYNC_TRANSACTION = { timeout: 120_000, maxWait: 10_000 } as const;
