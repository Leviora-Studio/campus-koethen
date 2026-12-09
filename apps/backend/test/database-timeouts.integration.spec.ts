import { createServer, Server, Socket } from 'node:net';
import type { AddressInfo } from 'node:net';
import { validateEnv } from '../src/config/env.schema';
import type { Env } from '../src/config/env.schema';
import {
  API_DATABASE_TIMEOUTS,
  DatabaseTimeouts,
  SYNC_DATABASE_TIMEOUTS,
} from '../src/prisma/database-timeouts';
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
  });
});
