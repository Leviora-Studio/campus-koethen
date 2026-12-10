import { AppModule } from '../app.module';
import { WorkerModule } from '../worker.module';
import {
  API_DATABASE_TIMEOUTS,
  DATABASE_TIMEOUTS,
  DatabaseTimeouts,
  SYNC_DATABASE_TIMEOUTS,
  databasePoolConfig,
} from './database-timeouts';
import { PrismaModule } from './prisma.module';
import { SYNC_TRANSACTION } from './sync-transaction';

/** The budget a root module hands the database module it imports. */
function budgetOf(rootModule: object): DatabaseTimeouts | undefined {
  const imports = Reflect.getMetadata('imports', rootModule) as unknown[];
  for (const entry of imports) {
    if (typeof entry !== 'object' || entry === null || !('module' in entry)) continue;
    if (entry.module !== PrismaModule || !('providers' in entry)) continue;
    for (const provider of entry.providers as unknown[]) {
      if (
        typeof provider === 'object' &&
        provider !== null &&
        'provide' in provider &&
        provider.provide === DATABASE_TIMEOUTS &&
        'useValue' in provider
      ) {
        return provider.useValue as DatabaseTimeouts;
      }
    }
  }
  return undefined;
}

describe('database timeouts', () => {
  it('bound how long a connection and a statement may take', () => {
    expect(
      databasePoolConfig('postgresql://demo@db.example.invalid/demo', API_DATABASE_TIMEOUTS),
    ).toEqual({
      connectionString: 'postgresql://demo@db.example.invalid/demo',
      connectionTimeoutMillis: 5_000,
      statement_timeout: 10_000,
      max: 20,
    });
  });

  it('answer a request before the edge has given up on it', () => {
    // The edge waits 30 s for the API (infrastructure/vps/edge). A request that
    // waited for a connection and then ran into the statement limit has to be
    // answered inside that.
    expect(API_DATABASE_TIMEOUTS.connectMs + API_DATABASE_TIMEOUTS.statementMs).toBeLessThan(
      30_000,
    );
  });

  it('give a sync statement the whole budget of its transaction', () => {
    // Shorter, and an import the transaction would have let finish is
    // cancelled; the source then stays stale until the next tick.
    expect(SYNC_DATABASE_TIMEOUTS.statementMs).toBe(SYNC_TRANSACTION.timeout);
    expect(SYNC_DATABASE_TIMEOUTS.connectMs).toBeLessThanOrEqual(SYNC_TRANSACTION.maxWait);
  });

  it('the API runs on the short budget and the worker on the sync budget', () => {
    expect(budgetOf(AppModule)).toBe(API_DATABASE_TIMEOUTS);
    // The one-off sync and seed commands boot the worker module too.
    expect(budgetOf(WorkerModule)).toBe(SYNC_DATABASE_TIMEOUTS);
  });
});
