// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import { gzipSync } from 'node:zlib';
import { Controller, Post, Body, Put } from '@nestjs/common';
import type { NestExpressApplication } from '@nestjs/platform-express';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AllExceptionsFilter } from '../filters/all-exceptions.filter';
import { MAX_REQUEST_BODY_BYTES, registerJsonBodyParser } from './request-body';

@Controller('probe')
class ProbeController {
  @Put('json')
  echo(@Body() body: unknown) {
    return { received: body ?? null };
  }

  @Post('form')
  form(@Body() body: unknown) {
    return { received: body ?? null };
  }
}

describe('registerJsonBodyParser', () => {
  async function boot() {
    const moduleRef = await Test.createTestingModule({
      controllers: [ProbeController],
    }).compile();
    const app = moduleRef.createNestApplication<NestExpressApplication>({
      logger: false,
      bodyParser: false,
    });
    registerJsonBodyParser(app);
    app.useGlobalFilters(new AllExceptionsFilter());
    await app.init();
    return app;
  }

  it('accepts a small JSON object within the 1 KiB cap', async () => {
    const app = await boot();
    try {
      const res = await request(app.getHttpServer())
        .put('/probe/json')
        .set('Content-Type', 'application/json')
        .send({ emoji: '👍' })
        .expect(200);
      expect(res.body).toEqual({ received: { emoji: '👍' } });
    } finally {
      await app.close();
    }
  });

  it('rejects a JSON body over 1 KiB with 413 and no-store instead of 500', async () => {
    const app = await boot();
    try {
      const res = await request(app.getHttpServer())
        .put('/probe/json')
        .set('Content-Type', 'application/json')
        .send(JSON.stringify({ emoji: 'a'.repeat(MAX_REQUEST_BODY_BYTES + 64) }))
        .expect(413);
      expect(res.headers['cache-control']).toBe('no-store');
      expect((res.body as { error: { status: number; code: string } }).error).toMatchObject({
        status: 413,
        code: 'VALIDATION_FAILED',
      });
    } finally {
      await app.close();
    }
  });

  it('refuses compressed JSON request bodies (inflate: false) with 415', async () => {
    const app = await boot();
    try {
      const res = await request(app.getHttpServer())
        .put('/probe/json')
        .set('Content-Type', 'application/json')
        .set('Content-Encoding', 'gzip')
        .send(gzipSync(Buffer.from(JSON.stringify({ emoji: '👍' }))))
        .expect(415);
      expect(res.headers['cache-control']).toBe('no-store');
    } finally {
      await app.close();
    }
  });

  it('does not parse urlencoded form bodies', async () => {
    const app = await boot();
    try {
      const res = await request(app.getHttpServer())
        .post('/probe/form')
        .set('Content-Type', 'application/x-www-form-urlencoded')
        .send('emoji=%F0%9F%91%8D')
        .expect(201);
      expect(res.body).toEqual({ received: null });
    } finally {
      await app.close();
    }
  });
});
