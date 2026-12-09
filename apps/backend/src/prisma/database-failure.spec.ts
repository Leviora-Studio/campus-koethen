import { databaseFailureKind } from './database-failure';

const prismaError = (code: string, cause?: Record<string, unknown>): Error =>
  Object.assign(new Error('demo'), {
    name: 'PrismaClientKnownRequestError',
    code,
    ...(cause ? { meta: { driverAdapterError: { cause } } } : {}),
  });

describe('databaseFailureKind', () => {
  it.each([
    ['a statement PostgreSQL cancelled', prismaError('P2010', { originalCode: '57014' })],
    ['the same on a model query', prismaError('P2034', { originalCode: '57014' })],
    ['a pool without a free connection', new Error('timeout exceeded when trying to connect')],
    [
      'a connection that never got its greeting',
      new Error('Connection terminated due to connection timeout'),
    ],
    ['an operation Prisma timed out', prismaError('P1008')],
    ['a server that did not answer in time', prismaError('P1002')],
    ['a pool Prisma reports as timed out', prismaError('P2024')],
  ])('reads %s as a timeout', (_label, error) => {
    expect(databaseFailureKind(error)).toBe('timeout');
  });

  it.each([
    ['an unreachable server', prismaError('P1001', { kind: 'DatabaseNotReachable' })],
    ['a connection the server closed', prismaError('P1017')],
    ['a broken connection', prismaError('P2010', { originalCode: '08006' })],
    ['a server that is shutting down', prismaError('P2010', { originalCode: '57P01' })],
    ['a server that is starting up', prismaError('P2010', { originalCode: '57P03' })],
    ['a server out of connections', prismaError('P2010', { originalCode: '53300' })],
  ])('reads %s as unavailable', (_label, error) => {
    expect(databaseFailureKind(error)).toBe('unavailable');
  });

  it.each([
    ['a missing table', prismaError('P2010', { originalCode: '42P01' })],
    ['a unique violation', prismaError('P2002')],
    ['a record that is not there', prismaError('P2025')],
    ['any other error', new Error('boom')],
    ['an error that merely mentions a timeout', new Error('the import timeout exceeded 3 s')],
    ['a string', 'timeout exceeded when trying to connect'],
    ['nothing', undefined],
  ])('leaves %s alone', (_label, error) => {
    expect(databaseFailureKind(error)).toBeNull();
  });
});
