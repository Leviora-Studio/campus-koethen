import type { NestApplicationOptions } from '@nestjs/common';
import { ExpressAdapter } from '@nestjs/platform-express';
import { createServer } from 'node:http';

/**
 * Largest request head (request line plus headers) this server reads.
 *
 * Node's default is 16 KiB. A feed filter naming 300 channels by the longest
 * slugs the CMS allows (`MAX_FILTER_LIST_BYTES`, 24 KiB) does not fit in it and
 * would be refused with 431 before any validation runs. This matches the
 * edge's `large_client_header_buffers` (nginx), which caps the request line
 * before it ever reaches this process.
 */
export const MAX_REQUEST_HEAD_BYTES = 32 * 1024;

/**
 * How long this server keeps an idle connection open.
 *
 * The edge keeps its connections to this process for reuse
 * (`keepalive_timeout 60s` in campus-shared-capacity.conf). Node's default is
 * 5 s: the edge then sends a request down a connection this process is closing
 * at that very moment and answers 502. The side that is connected TO must be
 * the more patient one.
 */
export const KEEP_ALIVE_TIMEOUT_MS = 65_000;

/**
 * Node requires `headersTimeout > keepAliveTimeout` to avoid a keep-alive race
 * where idle sockets time out during header parsing.
 */
export const HEADERS_TIMEOUT_MS = 66_000;

/**
 * Bounds total request lifetime (down from Node's 5-minute default) against
 * slow-header/slow-body exhaustion while staying above the edge's 60s media read timeout.
 */
export const REQUEST_TIMEOUT_MS = 66_000;

/**
 * The Express adapter, with {@link MAX_REQUEST_HEAD_BYTES} as the server's
 * head limit and {@link KEEP_ALIVE_TIMEOUT_MS} for idle connections.
 */
export class RequestHeadLimitedExpressAdapter extends ExpressAdapter {
  override initHttpServer(options: NestApplicationOptions): void {
    if (options?.httpsOptions || options?.forceCloseConnections) {
      // Neither is used here; the stock server keeps those paths correct.
      super.initHttpServer(options);
      return;
    }
    this.httpServer = createServer(
      {
        maxHeaderSize: MAX_REQUEST_HEAD_BYTES,
        keepAliveTimeout: KEEP_ALIVE_TIMEOUT_MS,
        headersTimeout: HEADERS_TIMEOUT_MS,
        requestTimeout: REQUEST_TIMEOUT_MS,
      },
      this.getInstance(),
    );
  }
}
