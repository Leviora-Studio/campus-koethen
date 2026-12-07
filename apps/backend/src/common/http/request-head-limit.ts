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

/** The Express adapter, with {@link MAX_REQUEST_HEAD_BYTES} as the server's head limit. */
export class RequestHeadLimitedExpressAdapter extends ExpressAdapter {
  override initHttpServer(options: NestApplicationOptions): void {
    if (options?.httpsOptions || options?.forceCloseConnections) {
      // Neither is used here; the stock server keeps those paths correct.
      super.initHttpServer(options);
      return;
    }
    this.httpServer = createServer({ maxHeaderSize: MAX_REQUEST_HEAD_BYTES }, this.getInstance());
  }
}
