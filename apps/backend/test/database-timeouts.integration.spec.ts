import { createServer, Server, Socket } from 'node:net';
import type { AddressInfo } from 'node:net';
import { validateEnv } from '../src/config/env.schema';
import type { Env } from '../src/config/env.schema';
import {
  API_DATABASE_TIMEOUTS,
  DatabaseTimeouts,
  SYNC_DATABASE_TIMEOUTS,
} from '../src/prisma/database-timeouts';
import { databaseFailureKind } from '../src/prisma/database-failure';
import { PrismaService } from '../src/prisma/prisma.service';
import { requireTestDatabaseUrl } from './helpers/database';

// Real PostgreSQL setup and cleanup can exceed Jest's 5s default on shared CI.
jest.setTimeout(60_000);

/**
 * The database timeouts against a REAL PostgreSQL, and against a server that
 * accepts a connection and never answers. Without them a stalled database held
 * every request for as long as it stalled: the edge gave up after 30 s, the
 * process kept waiting.
 */
describe('PrismaService timeouts (integration)', () => {
  const env: Env = { ...validateEnv(process.env), DATABASE_URL: requireTestDatabaseUrl() };
  const open: PrismaService[] = [];

  function service(timeouts: DatabaseTimeouts, overrides: Partial<Env> = {}): PrismaService {
    const prisma = new PrismaService({ ...env, ...overrides }, timeouts);
    open.push(prisma);
    return prisma;
  }

  async function statementTimeout(prisma: PrismaService): Promise<string | undefined> {
    const rows = await prisma.$queryRaw<Array<{ statement_timeout: string }>>`
      SHOW statement_timeout`;
    return rows[0]?.statement_timeout;
  }

  afterEach(async () => {
    await Promise.all(open.splice(0).map((prisma) => prisma.$disconnect().catch(() => undefined)));
  });

  it('hands the statement limit of its process to the database', async () => {
    expect(await statementTimeout(service(API_DATABASE_TIMEOUTS))).toBe('10s');
    expect(await statementTimeout(service(SYNC_DATABASE_TIMEOUTS))).toBe('2min');
  });

  it('has the database cancel a statement that outlasts the limit', async () => {
    const prisma = service({ connectMs: 5_000, statementMs: 200 });

    const started = Date.now();
    // 57014 is PostgreSQL's own "canceling statement due to statement timeout".
    await expect(prisma.$queryRaw`SELECT 1 AS done FROM pg_sleep(5)`).rejects.toThrow(
      /57014|statement timeout/,
    );
    expect(Date.now() - started).toBeLessThan(3_000);

    // The statement was cancelled, not the connection: the next one runs.
    await expect(prisma.ping()).resolves.toBeUndefined();
  });

  /**
   * What the error filter answers 504 or 503 instead of 500. The classes are
   * read off the errors a REAL database produces, so a driver or Prisma
   * upgrade that reshapes them fails here rather than quietly turning every
   * outage back into INTERNAL_ERROR.
   */
  describe('how a failure is classified', () => {
    const failureOf = async (run: () => Promise<unknown>): Promise<unknown> => {
      try {
        await run();
      } catch (error) {
        return error;
      }
      throw new Error('expected the database call to fail');
    };

    it('reads a cancelled statement as a timeout, raw and through a model', async () => {
      const prisma = service({ connectMs: 5_000, statementMs: 200 });

      const raw = await failureOf(() => prisma.$queryRaw`SELECT 1 FROM pg_sleep(5)`);
      expect(databaseFailureKind(raw)).toBe('timeout');

      const inTransaction = await failureOf(() =>
        prisma.$transaction(async (tx) => {
          await tx.$queryRaw`SELECT 1 FROM pg_sleep(5)`;
        }),
      );
      expect(databaseFailureKind(inTransaction)).toBe('timeout');
    });

    it('reads a pool without a free connection as a timeout', async () => {
      const prisma = service({ connectMs: 300, statementMs: 10_000 });
      // Ten is the driver's pool size; every connection is kept busy.
      const busy = Array.from({ length: 10 }, () =>
        prisma.$queryRaw`SELECT 1 FROM pg_sleep(2)`.catch(() => undefined),
      );
      await new Promise((resolve) => setTimeout(resolve, 200));

      const model = await failureOf(() => prisma.canteen.findMany());
      expect(databaseFailureKind(model)).toBe('timeout');

      await Promise.all(busy);
    });

    it('reads a refused connection as unavailable', async () => {
      const prisma = service(
        { connectMs: 300, statementMs: 10_000 },
        // Port 1 is never a database: the connection is refused at once.
        { DATABASE_URL: 'postgresql://demo@127.0.0.1:1/campus_app_test_refused' },
      );

      expect(databaseFailureKind(await failureOf(() => prisma.canteen.findMany()))).toBe(
        'unavailable',
      );
    });

    it('leaves a wrong statement alone', async () => {
      const prisma = service(API_DATABASE_TIMEOUTS);

      const error = await failureOf(
        () => prisma.$queryRaw`SELECT * FROM campus_table_that_does_not_exist`,
      );
      expect(databaseFailureKind(error)).toBeNull();
    });
  });

  describe('a server that accepts the connection and never answers', () => {
    let silent: Server;
    const sockets: Socket[] = [];

    beforeEach(async () => {
      silent = createServer((socket) => {
        sockets.push(socket);
      });
      await new Promise<void>((resolve) => silent.listen(0, '127.0.0.1', resolve));
    });
    afterEach(async () => {
      for (const socket of sockets.splice(0)) socket.destroy();
      await new Promise<void>((resolve) => silent.close(() => resolve()));
    });

    it('fails the query after the connection limit instead of holding it', async () => {
      const { port } = silent.address() as AddressInfo;
      const prisma = service(
        { connectMs: 300, statementMs: 10_000 },
        // Not a database: nothing is ever sent to it beyond the greeting.
        { DATABASE_URL: `postgresql://demo@127.0.0.1:${port}/campus_app_test_silent` },
      );

      const started = Date.now();
      await expect(prisma.ping()).rejects.toThrow();
      expect(Date.now() - started).toBeLessThan(3_000);
    });

    it('is read as a timeout', async () => {
      const { port } = silent.address() as AddressInfo;
      const prisma = service(
        { connectMs: 300, statementMs: 10_000 },
        { DATABASE_URL: `postgresql://demo@127.0.0.1:${port}/campus_app_test_silent` },
      );

      const error: unknown = await prisma.ping().then(
        () => null,
        (failure: unknown) => failure,
      );
      expect(databaseFailureKind(error)).toBe('timeout');
    });
  });
});
