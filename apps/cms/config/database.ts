import type { Core } from '@strapi/strapi';

/**
 * PostgreSQL, and nothing else.
 *
 * `pg` is the only database driver this package installs, and the editorial
 * guards serialise their checks with a PostgreSQL advisory lock
 * (`pg_advisory_xact_lock`, src/editorial). The Strapi template's SQLite
 * default could therefore never start here — and on a database without that
 * lock every channel and calendar save would fail. Any other client is
 * refused before Strapi starts, with a message that says so.
 */
const config = ({ env }: Core.Config.Shared.ConfigParams): Core.Config.Database => {
  const client = env('DATABASE_CLIENT', 'postgres');

  if (client !== 'postgres') {
    throw new Error(
      `Unsupported DATABASE_CLIENT: ${client}. The CMS runs on PostgreSQL only; use "postgres".`,
    );
  }

  return {
    connection: {
      client: 'postgres',
      connection: {
        connectionString: env('DATABASE_URL'),
        host: env('DATABASE_HOST', 'localhost'),
        port: env.int('DATABASE_PORT', 5432),
        database: env('DATABASE_NAME', 'strapi'),
        user: env('DATABASE_USERNAME', 'strapi'),
        password: env('DATABASE_PASSWORD', 'strapi'),
        ssl: env.bool('DATABASE_SSL', false) && {
          key: env('DATABASE_SSL_KEY', undefined),
          cert: env('DATABASE_SSL_CERT', undefined),
          ca: env('DATABASE_SSL_CA', undefined),
          capath: env('DATABASE_SSL_CAPATH', undefined),
          cipher: env('DATABASE_SSL_CIPHER', undefined),
          rejectUnauthorized: env.bool('DATABASE_SSL_REJECT_UNAUTHORIZED', true),
        },
        schema: env('DATABASE_SCHEMA', 'public'),
      },
      pool: { min: env.int('DATABASE_POOL_MIN', 2), max: env.int('DATABASE_POOL_MAX', 10) },
      acquireConnectionTimeout: env.int('DATABASE_CONNECTION_TIMEOUT', 60000),
    },
  } as Core.Config.Database;
};

export default config;
