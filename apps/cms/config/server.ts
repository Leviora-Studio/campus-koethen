import type { Core } from '@strapi/strapi';

/**
 * `url` and `proxy` come only from the environment (AGENTS.md §2.5).
 *
 * Behind the nginx edge Strapi must know its public HTTPS origin (absolute
 * URLs, admin panel) and must trust `X-Forwarded-Proto`/`X-Forwarded-For`, or
 * Koa sees plain HTTP and Secure cookies break. Strapi 5 reads the Koa proxy
 * flag from `server.proxy.koa` — a bare `proxy: true` is silently ignored.
 *
 * Proxy headers are trusted by default only when PUBLIC_URL is set, i.e. when
 * the CMS is deployed behind the edge. Locally, where clients connect directly,
 * forged forwarding headers are not trusted. IS_PROXIED overrides either way.
 */
const config = ({ env }: Core.Config.Shared.ConfigParams): Core.Config.Server => {
  const publicUrl = env('PUBLIC_URL', '');

  return {
    host: env('HOST', '0.0.0.0'),
    port: env.int('PORT', 1337),
    url: publicUrl,
    logger: {
      config: { silent: true },
      startup: { enabled: false },
      updates: { enabled: false },
    },
    proxy: {
      koa: env.bool('IS_PROXIED', publicUrl !== ''),
      // Exactly one trusted hop: nginx appends the real client address to any
      // X-Forwarded-For the client sent. Without this Koa takes the leftmost,
      // forgeable entry — and the admin login rate limit keys on it.
      maxIpsCount: 1,
    },
    app: {
      keys: env.array('APP_KEYS')!,
    },
    http: {
      serverOptions: {
        // The Campus API forwards feed filters of up to 300 channel and 300 tag
        // slugs as `filters[…][$in][n]=…` pairs, roughly 40 KiB of URL per
        // list. Node's default head limit (16 KiB) would answer them with 431.
        // The CMS port is reached only inside the deployment network and
        // through the edge, whose own request-line limit stays far below this.
        maxHeaderSize: 128 * 1024,
        // The edge keeps idle connections to Strapi for reuse (60 s). Node's
        // default closes them after 5 s, and the edge then answers 502 for a
        // request it sent down a connection that was just being closed.
        keepAliveTimeout: 65_000,
        // Node requires headersTimeout > keepAliveTimeout to avoid keep-alive races.
        headersTimeout: 66_000,
        // Bound full request lifetime to match nginx's 120 s upload read timeout
        // instead of Node's 5-minute default.
        requestTimeout: 120_000,
      },
    },
    transfer: {
      remote: {
        // Remote data transfer is unused; disabling it removes /admin/transfer/runner/*.
        enabled: false,
      },
    },
    webhooks: {
      populateRelations: env.bool('WEBHOOKS_POPULATE_RELATIONS', false),
    },
  };
};

export default config;
