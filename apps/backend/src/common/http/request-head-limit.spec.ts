import { Controller, Get, INestApplication, Module, Query } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';
import { request } from 'node:http';
import type { AddressInfo } from 'node:net';
import { MAX_FILTER_LIST_BYTES } from '../validation/query';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import {
  KEEP_ALIVE_TIMEOUT_MS,
  MAX_REQUEST_HEAD_BYTES,
  RequestHeadLimitedExpressAdapter,
} from './request-head-limit';

@Controller('probe')
class ProbeController {
  @Get()
  probe(@Query('channels') channels?: string): { length: number } {
    return { length: channels?.length ?? 0 };
  }
}

@Module({ controllers: [ProbeController] })
class ProbeModule {}

function get(port: number, path: string): Promise<number> {
  return new Promise((resolve, reject) => {
    const req = request({ host: '127.0.0.1', port, path, method: 'GET' }, (res) => {
      res.resume();
      resolve(res.statusCode ?? 0);
    });
    req.on('error', reject);
    req.end();
  });
}

describe('RequestHeadLimitedExpressAdapter', () => {
  let app: INestApplication;
  let port: number;

  beforeAll(async () => {
    app = await NestFactory.create(ProbeModule, new RequestHeadLimitedExpressAdapter(), {
      logger: false,
    });
    await app.listen(0, '127.0.0.1');
    port = (app.getHttpServer().address() as AddressInfo).port;
  });

  afterAll(async () => {
    await app.close();
  });

  it('reads a request line carrying the largest filter list the API accepts', async () => {
    const path = `/probe?channels=${'a'.repeat(MAX_FILTER_LIST_BYTES)}`;
    // Node's default (16 KiB) answers this with 431 before any route runs.
    expect(path.length).toBeGreaterThan(16 * 1024);
    await expect(get(port, path)).resolves.toBe(200);
  });

  it('still refuses a head beyond its own limit', async () => {
    await expect(get(port, `/probe?channels=${'a'.repeat(MAX_REQUEST_HEAD_BYTES)}`)).resolves.toBe(
      431,
    );
  });

  // The edge keeps idle connections to this server open for reuse. Node's
  // default closes them after 5 s: the edge then sends a request down a
  // connection this process is closing at that moment and answers 502.
  it('keeps an idle connection longer than the edge does', () => {
    const server = app.getHttpServer() as {
      keepAliveTimeout: number;
      headersTimeout: number;
      requestTimeout: number;
    };
    expect(server.keepAliveTimeout).toBe(KEEP_ALIVE_TIMEOUT_MS);
    expect(server.headersTimeout).toBeGreaterThan(server.keepAliveTimeout);
    expect(server.requestTimeout).toBeGreaterThanOrEqual(server.headersTimeout);
    expect(server.requestTimeout).toBeLessThan(300_000);

    const edge = readFileSync(
      join(__dirname, '../../../../../infrastructure/vps/edge/campus-shared-capacity.conf'),
      'utf8',
    );
    const edgeSeconds = [...edge.matchAll(/^\s*keepalive_timeout (\d+)s;$/gm)].map((match) =>
      Number(match[1]),
    );
    expect(edgeSeconds.length).toBeGreaterThanOrEqual(2);
    for (const seconds of edgeSeconds) {
      expect(seconds * 1000).toBeLessThan(KEEP_ALIVE_TIMEOUT_MS);
    }
  });

  it('sets headersTimeout above keepAliveTimeout and bounds requestTimeout against slowloris', () => {
    const server = app.getHttpServer() as {
      keepAliveTimeout: number;
      headersTimeout: number;
      requestTimeout: number;
    };
    expect(server.headersTimeout).toBeGreaterThan(server.keepAliveTimeout);
    expect(server.requestTimeout).toBeGreaterThanOrEqual(server.headersTimeout);
    expect(server.requestTimeout).toBeLessThanOrEqual(120_000);
  });
});
