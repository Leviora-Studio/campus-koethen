import { HttpException, HttpStatus, Logger } from '@nestjs/common';
import type { ArgumentsHost } from '@nestjs/common';
import { ApiError } from '../errors/api-error';
import { AllExceptionsFilter } from './all-exceptions.filter';

interface Captured {
  status: number;
  body: { error: Record<string, unknown> };
  headers: Record<string, string>;
}

function hostFor(
  query: Record<string, unknown> = {},
  presetHeaders: Record<string, string> = {},
  requestHeaders: Record<string, string> = {},
): {
  host: ArgumentsHost;
  captured: () => Captured;
} {
  let status = 0;
  let body: { error: Record<string, unknown> } = { error: {} };
  const headers: Record<string, string> = { ...presetHeaders };
  const response = {
    status(code: number) {
      status = code;
      return this;
    },
    json(payload: { error: Record<string, unknown> }) {
      body = payload;
    },
    setHeader(name: string, value: string) {
      headers[name.toLowerCase()] = value;
      return this;
    },
  };
  const request = { method: 'GET', path: '/v1/x', query, headers: requestHeaders };
  const host = {
    switchToHttp: () => ({
      getResponse: () => response,
      getRequest: () => request,
    }),
  } as unknown as ArgumentsHost;
  return { host, captured: () => ({ status, body, headers }) };
}

describe('AllExceptionsFilter', () => {
  afterEach(() => {
    jest.restoreAllMocks();
  });

  it('passes an ApiError through unchanged, plus a correlation id', () => {
    const { host, captured } = hostFor();
    new AllExceptionsFilter().catch(new ApiError('ROOM_NOT_FOUND', 'de'), host);

    const { status, body } = captured();
    expect(status).toBe(404);
    expect(body.error).toMatchObject({ code: 'ROOM_NOT_FOUND' });
    expect(typeof body.error.requestId).toBe('string');
  });

  it('answers an unknown route with a neutral NOT_FOUND, not a post-specific text', () => {
    const { host, captured } = hostFor();
    new AllExceptionsFilter().catch(new HttpException('Not Found', HttpStatus.NOT_FOUND), host);

    const { status, body } = captured();
    expect(status).toBe(404);
    expect(body.error.code).toBe('NOT_FOUND');
    // Asking for an image or a missing route is not a statement about posts.
    expect(String(body.error.message)).not.toContain('Beitrag');
  });

  it('does not label a server-side HttpException as a validation problem', () => {
    const { host, captured } = hostFor();
    new AllExceptionsFilter().catch(
      new HttpException('upstream said no', HttpStatus.SERVICE_UNAVAILABLE),
      host,
    );

    const { status, body } = captured();
    expect(status).toBe(503);
    expect(body.error.code).not.toBe('VALIDATION_FAILED');
    expect(body.error.code).toBe('INTERNAL_ERROR');
  });

  it('still reports a 4xx below 404 as a validation problem, with its details', () => {
    const { host, captured } = hostFor();
    new AllExceptionsFilter().catch(
      new HttpException({ message: ['pageSize must be <= 50'] }, HttpStatus.BAD_REQUEST),
      host,
    );

    const { status, body } = captured();
    expect(status).toBe(400);
    expect(body.error.code).toBe('VALIDATION_FAILED');
    expect(body.error.details).toEqual(['pageSize must be <= 50']);
  });

  it.each([
    ['an ApiError', new ApiError('MEDIA_NOT_FOUND', 'de')],
    ['an HttpException', new HttpException('Not Found', HttpStatus.NOT_FOUND)],
    ['an unexpected exception', new Error('boom')],
  ])('marks %s no-store, whatever the route set before', (_label, exception) => {
    // A handler may have set a long-lived Cache-Control before it failed (the
    // media route did, through a decorator Nest applies before the handler
    // runs). An error answer must never be kept by a client or the edge cache.
    const { host, captured } = hostFor({}, { 'cache-control': 'public, max-age=86400' });
    jest.spyOn(Logger.prototype, 'error').mockImplementation(() => undefined);

    new AllExceptionsFilter().catch(exception, host);

    expect(captured().headers['cache-control']).toBe('no-store');
  });

  it('does not log unexpected exceptions', () => {
    const error = jest.spyOn(Logger.prototype, 'error');
    const { host } = hostFor();

    new AllExceptionsFilter().catch(new Error('demo failure'), host);

    expect(error).not.toHaveBeenCalled();
  });

  it('answers an unexpected exception generically and never leaks the cause', () => {
    const { host, captured } = hostFor();
    new AllExceptionsFilter().catch(new Error('connection string user:pw@db'), host);

    const { status, body } = captured();
    expect(status).toBe(500);
    expect(body.error.code).toBe('INTERNAL_ERROR');
    expect(JSON.stringify(body.error)).not.toContain('user:pw@db');
  });

  it('answers a body-parser 413 PayloadTooLargeError with 413 VALIDATION_FAILED and no-store', () => {
    const { host, captured } = hostFor();
    const tooLarge = Object.assign(new Error('request entity too large'), {
      status: 413,
      type: 'entity.too.large',
    });

    new AllExceptionsFilter().catch(tooLarge, host);

    const { status, body, headers } = captured();
    expect(status).toBe(413);
    expect(body.error.code).toBe('VALIDATION_FAILED');
    expect(headers['cache-control']).toBe('no-store');
    expect(JSON.stringify(body.error)).not.toContain('entity too large');
  });

  describe('the language of the message', () => {
    // docs/api.md §3: `message` is in the resolved locale. Most services
    // raise an ApiError without knowing the request, and it used to leave in
    // German whatever the client had asked for.
    it.each([
      ['the locale parameter', { locale: 'en' }, {}],
      ['Accept-Language', {}, { 'accept-language': 'en-GB,en;q=0.9,de;q=0.5' }],
    ])('answers an ApiError raised without a locale by %s', (_label, query, headers) => {
      const { host, captured } = hostFor(query, {}, headers);
      new AllExceptionsFilter().catch(new ApiError('UPSTREAM_UNAVAILABLE'), host);

      expect(captured().body.error).toMatchObject({
        code: 'UPSTREAM_UNAVAILABLE',
        message: 'Content is currently unavailable. Please try again later.',
      });
    });

    it('stays German without a stated preference and keeps the details', () => {
      const { host, captured } = hostFor();
      new AllExceptionsFilter().catch(
        new ApiError('VALIDATION_FAILED', 'de', ['pageSize: too large']),
        host,
      );

      expect(captured().body.error).toMatchObject({
        status: 400,
        code: 'VALIDATION_FAILED',
        message: 'Die Anfrage enthält ungültige Parameter.',
        details: ['pageSize: too large'],
      });
    });

    it('lets the parameter win over the header, as for every other answer', () => {
      const { host, captured } = hostFor({ locale: 'de' }, {}, { 'accept-language': 'en' });
      new AllExceptionsFilter().catch(new ApiError('ROOM_NOT_FOUND'), host);

      expect(captured().body.error.message).toBe('Der angeforderte Raum wurde nicht gefunden.');
    });

    it('reads Accept-Language for a framework error and an unexpected one too', () => {
      const first = hostFor({}, {}, { 'accept-language': 'en' });
      new AllExceptionsFilter().catch(
        new HttpException('Not Found', HttpStatus.NOT_FOUND),
        first.host,
      );
      expect(first.captured().body.error.message).toBe('The requested resource was not found.');

      const second = hostFor({}, {}, { 'accept-language': 'en' });
      new AllExceptionsFilter().catch(new Error('boom'), second.host);
      expect(second.captured().body.error.message).toBe('An unexpected error occurred.');
    });

    it('falls back to the header when the parameter names no supported locale', () => {
      const { host, captured } = hostFor({ locale: 'fr' }, {}, { 'accept-language': 'en' });
      new AllExceptionsFilter().catch(new ApiError('UNSUPPORTED_LOCALE'), host);

      expect(captured().body.error).toMatchObject({
        status: 400,
        code: 'UNSUPPORTED_LOCALE',
        message: 'The requested locale is not supported. Supported locales are "de" and "en".',
      });
    });
  });

  describe('a database that cannot answer', () => {
    // The shapes are the ones Prisma 7 with the pg adapter raises; they are
    // pinned against a real PostgreSQL in test/database-timeouts.integration.
    const statementTimeout = Object.assign(new Error('Raw query failed. Code: `57014`.'), {
      name: 'PrismaClientKnownRequestError',
      code: 'P2010',
      meta: { driverAdapterError: { cause: { originalCode: '57014' } } },
    });
    const poolExhausted = Object.assign(new Error('timeout exceeded when trying to connect'), {
      clientVersion: '7.0.0',
    });
    const unreachable = Object.assign(new Error("Can't reach database server at db:5432"), {
      name: 'PrismaClientKnownRequestError',
      code: 'P1001',
      meta: { driverAdapterError: { cause: { kind: 'DatabaseNotReachable' } } },
    });

    it.each([
      ['a cancelled statement', statementTimeout, 504, 'UPSTREAM_TIMEOUT'],
      ['a pool without a free connection', poolExhausted, 504, 'UPSTREAM_TIMEOUT'],
      ['an unreachable server', unreachable, 503, 'UPSTREAM_UNAVAILABLE'],
    ])('answers %s as a temporary failure, not as a bug', (_label, exception, status, code) => {
      const { host, captured } = hostFor();
      new AllExceptionsFilter().catch(exception, host);

      const answer = captured();
      expect(answer.status).toBe(status);
      expect(answer.body.error).toMatchObject({ status, code });
      expect(answer.headers['cache-control']).toBe('no-store');
      expect(JSON.stringify(answer.body.error)).not.toContain('db:5432');
      expect(JSON.stringify(answer.body.error)).not.toContain('57014');
    });

    it('still answers any other database error as INTERNAL_ERROR', () => {
      const missingTable = Object.assign(new Error('Raw query failed. Code: `42P01`.'), {
        name: 'PrismaClientKnownRequestError',
        code: 'P2010',
        meta: { driverAdapterError: { cause: { originalCode: '42P01' } } },
      });
      const { host, captured } = hostFor();
      new AllExceptionsFilter().catch(missingTable, host);

      expect(captured().status).toBe(500);
      expect(captured().body.error.code).toBe('INTERNAL_ERROR');
    });
  });
});
