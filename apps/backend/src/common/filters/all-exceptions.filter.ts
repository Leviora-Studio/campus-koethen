import { ArgumentsHost, Catch, ExceptionFilter, HttpException, HttpStatus } from '@nestjs/common';
import { randomUUID } from 'node:crypto';
import type { Request, Response } from 'express';
import { databaseFailureKind } from '../../prisma/database-failure';
import { ApiError, ApiErrorCode, messageFor } from '../errors/api-error';
import { DEFAULT_LOCALE, Locale, parseAcceptLanguage, resolveLocale } from '../locale/locale';

/**
 * Translates every escaping error into the documented public error shape.
 */
@Catch()
export class AllExceptionsFilter implements ExceptionFilter {
  catch(exception: unknown, host: ArgumentsHost): void {
    const ctx = host.switchToHttp();
    const response = ctx.getResponse<Response>();
    const request = ctx.getRequest<Request>();
    const requestId = randomUUID();

    const locale = AllExceptionsFilter.localeOf(request);

    // An error answer is never worth keeping — not by a client, not by the
    // edge cache. This also overrides a long-lived Cache-Control a route set
    // before it failed: Nest applies @Header() decorators BEFORE the handler
    // runs, so a 404 or 503 would otherwise leave with the success header.
    response.setHeader('Cache-Control', 'no-store');

    if (exception instanceof ApiError) {
      const body = exception.getResponse() as { error: Record<string, unknown> };
      // The message is written HERE, in the language of the request
      // (docs/api.md §3). Most services raise an ApiError without knowing the
      // request; whatever language it was built with is replaced.
      response.status(exception.getStatus()).json({
        error: { ...body.error, message: messageFor(exception.code, locale), requestId },
      });
      return;
    }

    if (exception instanceof HttpException) {
      const status = exception.getStatus();
      const original = exception.getResponse();
      // Nest's built-in validation errors carry a useful `message` array.
      const details =
        typeof original === 'object' && original !== null && 'message' in original
          ? original.message
          : undefined;

      // The code follows the STATUS. Reporting a 503 from a framework guard as
      // VALIDATION_FAILED tells a client the request was wrong.
      const code = AllExceptionsFilter.codeForStatus(status);

      response.status(status).json({
        error: {
          status,
          code,
          message: messageFor(code, locale),
          ...(Array.isArray(details) ? { details } : {}),
          requestId,
        },
      });
      return;
    }

    // Express body-parser raises http-errors (e.g. 413 PayloadTooLargeError or
    // 400 SyntaxError) that are not Nest HttpExceptions. Answer with the real
    // 4xx status and a generic localised message rather than an opaque 500.
    const rawStatus = AllExceptionsFilter.clientErrorStatus(exception);
    if (rawStatus !== null) {
      response.status(rawStatus).json({
        error: {
          status: rawStatus,
          code: 'VALIDATION_FAILED',
          message: messageFor('VALIDATION_FAILED', locale),
          requestId,
        },
      });
      return;
    }

    // A database that cannot answer right now is a temporary state, not a
    // bug: the same two answers every Strapi-backed route gives.
    const databaseFailure = databaseFailureKind(exception);
    if (databaseFailure !== null) {
      const code: ApiErrorCode =
        databaseFailure === 'timeout' ? 'UPSTREAM_TIMEOUT' : 'UPSTREAM_UNAVAILABLE';
      const status =
        databaseFailure === 'timeout' ? HttpStatus.GATEWAY_TIMEOUT : HttpStatus.SERVICE_UNAVAILABLE;
      response.status(status).json({
        error: { status, code, message: messageFor(code, locale), requestId },
      });
      return;
    }

    response.status(HttpStatus.INTERNAL_SERVER_ERROR).json({
      error: {
        status: HttpStatus.INTERNAL_SERVER_ERROR,
        code: 'INTERNAL_ERROR',
        message: messageFor('INTERNAL_ERROR', locale),
        requestId,
      },
    });
  }

  /**
   * The locale of the request, by the rule every successful answer follows
   * (`resolveLocale`): the `locale` parameter, then `Accept-Language`, then
   * German. An error must be answered whatever the request looked like, so an
   * unsupported or malformed parameter — the very thing `UNSUPPORTED_LOCALE`
   * reports — falls back to the header instead of failing again.
   */
  private static localeOf(request: Request): Locale {
    const header = request.headers?.['accept-language'];
    const acceptLanguage = typeof header === 'string' ? header : undefined;
    try {
      return resolveLocale({ queryLocale: request.query?.['locale'], acceptLanguage })
        .resolvedLocale;
    } catch {
      return parseAcceptLanguage(acceptLanguage) ?? DEFAULT_LOCALE;
    }
  }

  /**
   * The published code for a framework-raised status.
   *
   * A 404 is answered NEUTRALLY: whether a route, an image or a slug was
   * missing is not a statement about posts, and the resource-specific codes are
   * raised deliberately by the handlers that know what was looked up.
   */
  private static clientErrorStatus(exception: unknown): number | null {
    if (typeof exception !== 'object' || exception === null) return null;
    const candidate =
      'status' in exception
        ? exception.status
        : 'statusCode' in exception
          ? exception.statusCode
          : undefined;
    if (candidate === 400 || candidate === 413 || candidate === 415) {
      return candidate;
    }
    return null;
  }

  private static codeForStatus(status: number): ApiErrorCode {
    if (status === Number(HttpStatus.NOT_FOUND)) return 'NOT_FOUND';
    if (status >= 500) return 'INTERNAL_ERROR';
    return 'VALIDATION_FAILED';
  }
}
