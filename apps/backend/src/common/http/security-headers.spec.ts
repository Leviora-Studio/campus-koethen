import type { NextFunction, Request, Response } from 'express';
import {
  API_CONTENT_SECURITY_POLICY,
  DOCS_CONTENT_SECURITY_POLICY,
  HSTS_VALUE,
  createSecurityHeaders,
} from './security-headers';

/**
 * The headers every response carries.
 *
 * The middleware reads nothing but the request path and one boolean, so every
 * decision it makes can be stated here without a server or a socket.
 */
describe('createSecurityHeaders', () => {
  const run = (
    path: string,
    options: { production: boolean; docsEnabled?: boolean } = { production: false },
  ): { headers: Record<string, string>; nextCalled: boolean } => {
    const headers: Record<string, string> = {};
    const response = {
      setHeader: (name: string, value: string) => {
        headers[name] = value;
      },
    } as unknown as Response;
    let nextCalled = false;
    const next: NextFunction = () => {
      nextCalled = true;
    };
    createSecurityHeaders(options)({ path } as unknown as Request, response, next);
    return { headers, nextCalled };
  };

  it('sets the sniffing, framing and referrer guards on an API route', () => {
    const { headers, nextCalled } = run('/v1/posts');
    expect(headers['X-Content-Type-Options']).toBe('nosniff');
    expect(headers['X-Frame-Options']).toBe('DENY');
    expect(headers['Referrer-Policy']).toBe('no-referrer');
    expect(nextCalled).toBe(true);
  });

  // The media endpoint is the one that answers with bytes from an upload
  // directory, so it is the one that most needs `nosniff`.
  it('covers the media endpoint and the health probes as well', () => {
    for (const path of [
      '/v1/media/uploads/foto_5a141d3978.jpeg',
      '/health/live',
      '/health/ready',
    ]) {
      expect(run(path).headers['X-Content-Type-Options']).toBe('nosniff');
    }
  });

  it('gives the JSON API a policy that permits nothing at all', () => {
    expect(run('/v1/posts').headers['Content-Security-Policy']).toBe(API_CONTENT_SECURITY_POLICY);
    expect(API_CONTENT_SECURITY_POLICY).toContain("default-src 'none'");
  });

  // Swagger UI loads same-origin scripts and styles only. Pinning default-src,
  // script-src, connect-src and object-src prevents external loading or inline
  // script execution on the API origin while keeping the bundled UI working.
  it.each(['/docs', '/docs/', '/DOCS/', '/docs/swagger-ui-bundle.js'])(
    'gives %s the tightened docs policy only when docs are enabled',
    (path) => {
      const enabled = run(path, { production: false, docsEnabled: true }).headers[
        'Content-Security-Policy'
      ];
      expect(enabled).toBe(DOCS_CONTENT_SECURITY_POLICY);
      expect(enabled).toContain("default-src 'none'");
      expect(enabled).toContain("script-src 'self'");
      expect(enabled).toContain("connect-src 'self'");
      expect(enabled).toContain("object-src 'none'");
      expect(enabled).not.toContain("'unsafe-eval'");

      const disabled = run(path, { production: true, docsEnabled: false }).headers[
        'Content-Security-Policy'
      ];
      expect(disabled).toBe(API_CONTENT_SECURITY_POLICY);
    },
  );

  it('keeps the strict API policy on /docs-json because it serves JSON, not HTML', () => {
    expect(
      run('/docs-json', { production: false, docsEnabled: true }).headers[
        'Content-Security-Policy'
      ],
    ).toBe(API_CONTENT_SECURITY_POLICY);
  });

  // `/docsomething` is not the docs page; a prefix test would have said it was.
  it('does not mistake a route that merely begins with docs for the docs page', () => {
    expect(run('/docs-internal').headers['Content-Security-Policy']).toBe(
      API_CONTENT_SECURITY_POLICY,
    );
  });

  it('advertises HSTS only in production', () => {
    expect(run('/v1/posts', { production: false }).headers['Strict-Transport-Security']).toBe(
      undefined,
    );
    expect(run('/v1/posts', { production: true }).headers['Strict-Transport-Security']).toBe(
      HSTS_VALUE,
    );
  });

  it('sets Vary: Accept-Language on localised API routes and omits it on media/health/docs', () => {
    expect(run('/v1/posts').headers['Vary']).toBe('Accept-Language');
    expect(run('/v1/contact-areas').headers['Vary']).toBe('Accept-Language');
    expect(run('/v1/media/uploads/photo_123.png').headers['Vary']).toBeUndefined();
    expect(run('/v1/media/files/doc_123.pdf').headers['Vary']).toBeUndefined();
    expect(run('/health/live').headers['Vary']).toBeUndefined();
    expect(run('/docs', { production: false, docsEnabled: true }).headers['Vary']).toBeUndefined();
  });
});
