import { VersioningType } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';
import type { NestExpressApplication } from '@nestjs/platform-express';
import { AppModule } from './app.module';
import { exitOnBootFailure, NEST_BOOT_OPTIONS } from './common/boot/boot-failure';
import { AllExceptionsFilter } from './common/filters/all-exceptions.filter';
import { registerJsonBodyParser } from './common/http/request-body';
import { RequestHeadLimitedExpressAdapter } from './common/http/request-head-limit';
import { createResponseCompression } from './common/http/response-compression';
import { createSecurityHeaders } from './common/http/security-headers';
import { ENV } from './config/app-config.module';
import { Env } from './config/env.schema';
import { setupOpenApiDocs } from './openapi';

async function bootstrap(): Promise<void> {
  // Node's 16 KiB head limit is below the longest filter list the API accepts.
  // Default 100 KiB JSON + urlencoded body parsers stay off; the API only takes
  // tiny JSON payloads and enforces the 1 KiB ceiling explicitly below.
  const app = await NestFactory.create<NestExpressApplication>(
    AppModule,
    new RequestHeadLimitedExpressAdapter(),
    {
      ...NEST_BOOT_OPTIONS,
      bodyParser: false,
    },
  );

  const env = app.get<Env>(ENV);

  // Content endpoints are versioned in the URI (/v1/...). Health and docs stay
  // unversioned so probes never break on a version bump.
  app.enableVersioning({ type: VersioningType.URI, prefix: 'v' });

  // Express announces itself by default. The version it runs is nobody's
  // business and knowing it only helps someone pick an exploit.
  app.disable('x-powered-by');
  // Match route casing and trailing slashes strictly so case or slash variants
  // cannot bypass reverse-proxy prefix rules or multiply edge cache keys.
  app.set('case sensitive routing', true);
  app.set('strict routing', true);

  // First in the chain, so the guards are on every response — including the
  // ones the exception filter produces and the bytes the media endpoint sends.
  app.use(
    createSecurityHeaders({
      production: env.NODE_ENV === 'production',
      docsEnabled: env.DOCS_ENABLED,
    }),
  );
  registerJsonBodyParser(app);

  // Ahead of every route, so it also covers /docs and /docs-json. Purely a
  // transport encoding: a client that offers no `Accept-Encoding` gets exactly
  // the response it got before.
  app.use(createResponseCompression());

  app.enableCors({
    // A wildcard is rejected at config validation time when NODE_ENV=production.
    origin: env.CORS_ALLOWED_ORIGINS.includes('*') ? true : env.CORS_ALLOWED_ORIGINS,
    methods: ['GET', 'OPTIONS'],
    credentials: false,
    maxAge: 3600,
  });

  app.useGlobalFilters(new AllExceptionsFilter());
  app.enableShutdownHooks();

  // Off in production unless DOCS_ENABLED says otherwise — see setupOpenApiDocs.
  setupOpenApiDocs(app, env.DOCS_ENABLED);

  await app.listen(env.PORT, env.HOST);
}

void bootstrap().catch(exitOnBootFailure('Campus API'));
