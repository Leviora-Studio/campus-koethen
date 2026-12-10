import { Env } from '../../config/env.schema';
import { MediaError, MediaService } from './media.service';

/**
 * The media endpoint is the one route that answers with bytes. What it will
 * fetch is settled in media.path.spec.ts, what it will FORWARD as a validator
 * in media.conditional.spec.ts; what it will BUFFER is settled here.
 */
const env = {
  STRAPI_BASE_URL: 'http://cms.internal:1337',
  STRAPI_TIMEOUT_MS: 1_000,
} as unknown as Env;

describe('MediaService', () => {
  let fetchMock: jest.SpyInstance;

  afterEach(() => {
    fetchMock?.mockRestore();
  });

  const stubFetch = (impl: (init: RequestInit) => Promise<Response>): void => {
    fetchMock = jest
      .spyOn(globalThis, 'fetch')
      .mockImplementation((_url, init) => impl(init ?? {}));
  };

  it('serves an allowed image below the size limit', async () => {
    stubFetch(
      async () =>
        new Response(new Uint8Array([1, 2, 3]), {
          status: 200,
          headers: { 'content-type': 'image/png', etag: 'W/"abc"' },
        }),
    );

    const file = await new MediaService(env).fetch('/uploads/foto_5a141d3978.png');
    expect(file).toMatchObject({
      kind: 'file',
      contentType: 'image/png',
      body: Buffer.from([1, 2, 3]),
      etag: 'W/"abc"',
    });
  });

  it('refuses a path outside the upload directory without contacting Strapi', async () => {
    const spy = jest.spyOn(globalThis, 'fetch');
    fetchMock = spy;

    await expect(new MediaService(env).fetch('/etc/passwd')).rejects.toMatchObject({
      kind: 'not-found',
    });
    expect(spy).not.toHaveBeenCalled();
  });

  it('refuses a media type that is not a raster image', async () => {
    stubFetch(
      async () =>
        new Response('<svg/>', { status: 200, headers: { 'content-type': 'image/svg+xml' } }),
    );

    await expect(new MediaService(env).fetch('/uploads/x.svg')).rejects.toMatchObject({
      kind: 'unsupported',
    });
  });

  it.each([
    ['a 404', 404, 'image/png', {}],
    ['a server error', 503, 'image/png', {}],
    ['a type it will not serve', 200, 'application/pdf', {}],
    ['a declared size above the limit', 200, 'image/png', { 'content-length': '99999999' }],
  ])('releases the upstream body it refuses on %s', async (_label, status, type, extra) => {
    let cancelled = false;
    const stream = new ReadableStream<Uint8Array>({
      cancel() {
        cancelled = true;
      },
    });
    stubFetch(
      async () => new Response(stream, { status, headers: { 'content-type': type, ...extra } }),
    );

    await expect(new MediaService(env).fetch('/uploads/x.png')).rejects.toBeInstanceOf(MediaError);
    expect(cancelled).toBe(true);
  });

  it('stops the download instead of buffering an oversized image first', async () => {
    // No content-length, so the declared-size pre-check cannot help.
    let pulled = 0;
    const chunk = new Uint8Array(64 * 1024);
    const stream = new ReadableStream<Uint8Array>({
      pull(controller) {
        pulled += 1;
        controller.enqueue(chunk);
      },
    });
    stubFetch(
      async () => new Response(stream, { status: 200, headers: { 'content-type': 'image/png' } }),
    );

    await expect(new MediaService(env).fetch('/uploads/huge.png')).rejects.toMatchObject({
      kind: 'too-large',
    });

    // 12 MiB is 192 chunks. The stream never ends on its own, so anything that
    // finishes at all proves the read was cut short.
    expect(pulled).toBeLessThan(250);
  });

  it('reports a CMS that does not answer in time as a timeout', async () => {
    // The fetch settles only when the service's own timer aborts it.
    stubFetch(
      (init) =>
        new Promise<Response>((_resolve, reject) => {
          init.signal?.addEventListener('abort', () =>
            reject(new DOMException('This operation was aborted', 'AbortError')),
          );
        }),
    );
    const impatient = { ...env, STRAPI_TIMEOUT_MS: 20 } as unknown as Env;

    await expect(
      new MediaService(impatient).fetch('/uploads/foto_5a141d3978.png'),
    ).rejects.toMatchObject({ kind: 'timeout' });
  });

  it('keeps reporting a CMS that cannot be reached as unavailable', async () => {
    stubFetch(async () => {
      throw new TypeError('fetch failed');
    });

    await expect(new MediaService(env).fetch('/uploads/foto_5a141d3978.png')).rejects.toMatchObject(
      { kind: 'unavailable' },
    );
  });

  it('reports a too-large image as too-large, not as unavailable', async () => {
    stubFetch(
      async () =>
        new Response(new Uint8Array(8), {
          status: 200,
          headers: {
            'content-type': 'image/png',
            'content-length': String(MediaService.maxBytes + 1),
          },
        }),
    );

    await expect(new MediaService(env).fetch('/uploads/huge.png')).rejects.toBeInstanceOf(
      MediaError,
    );
    await expect(new MediaService(env).fetch('/uploads/huge.png')).rejects.toMatchObject({
      kind: 'too-large',
    });
  });

  describe('conditional requests', () => {
    /**
     * Captures the headers the service puts on the upstream request.
     *
     * The CMS answers with the image, not a 304: these tests are about what
     * goes OUT, and an upstream that returns 304 to a request that carried no
     * validator is a broken upstream, which the service refuses on purpose.
     */
    const captureHeaders = (): { seen: Record<string, string> | undefined } => {
      const captured: { seen: Record<string, string> | undefined } = { seen: undefined };
      fetchMock = jest
        .spyOn(globalThis, 'fetch')
        .mockImplementation(async (_input, init?: RequestInit) => {
          captured.seen = init?.headers as Record<string, string> | undefined;
          return new Response(new Uint8Array([1, 2, 3]), {
            status: 200,
            headers: { 'content-type': 'image/png', etag: 'W/"abc"' },
          });
        });
      return captured;
    };

    /** Same, but the CMS confirms the client's copy is current. */
    const captureHeadersNotModified = (): { seen: Record<string, string> | undefined } => {
      const captured: { seen: Record<string, string> | undefined } = { seen: undefined };
      fetchMock = jest
        .spyOn(globalThis, 'fetch')
        .mockImplementation(async (_input, init?: RequestInit) => {
          captured.seen = init?.headers as Record<string, string> | undefined;
          return new Response(null, { status: 304, headers: { etag: 'W/"abc"' } });
        });
      return captured;
    };

    it('forwards the client validator and reports a still-current image', async () => {
      const captured = captureHeadersNotModified();

      const result = await new MediaService(env).fetch('/uploads/foto_5a141d3978.png', {
        ifNoneMatch: 'W/"abc"',
      });

      expect(result).toEqual({ kind: 'not-modified', etag: 'W/"abc"' });
      expect(captured.seen).toMatchObject({ 'If-None-Match': 'W/"abc"' });
    });

    it('echoes the client validator when the upstream 304 carries none', async () => {
      fetchMock = jest
        .spyOn(globalThis, 'fetch')
        .mockImplementation(async () => new Response(null, { status: 304 }));

      const result = await new MediaService(env).fetch('/uploads/foto_5a141d3978.png', {
        ifNoneMatch: '"xyz"',
      });

      expect(result).toEqual({ kind: 'not-modified', etag: '"xyz"' });
    });

    it('sends no validator when the client sent none', async () => {
      const captured = captureHeaders();

      await new MediaService(env).fetch('/uploads/foto_5a141d3978.png');

      expect(captured.seen).not.toHaveProperty('If-None-Match');
    });

    for (const [label, value] of [
      ['an unquoted token', 'abc'],
      ['a header-injection attempt', '"a"\r\nX-Injected: 1'],
      // The quotes make this look like one entity-tag, so a grammar that
      // accepts "anything but a quote" between them lets CRLF through into an
      // outgoing header. An entity-tag is visible ASCII only.
      ['a CRLF smuggled INSIDE the quotes', '"a\r\nX-Injected: 1"'],
      ['a NUL byte inside the quotes', '"a\x00b"'],
      ['something far too long', `"${'a'.repeat(300)}"`],
    ] as const) {
      it(`ignores ${label} instead of putting it on an outgoing request`, async () => {
        // Degrading to an unconditional request is the safe direction: the
        // client simply gets the full image, exactly as it did before.
        const captured = captureHeaders();

        await new MediaService(env).fetch('/uploads/foto_5a141d3978.png', { ifNoneMatch: value });

        expect(captured.seen).not.toHaveProperty('If-None-Match');
      });
    }

    it('accepts a list of tags and refuses `*` so disallowed uploads cannot return 304', async () => {
      const capturedList = captureHeaders();
      await new MediaService(env).fetch('/uploads/foto_5a141d3978.png', {
        ifNoneMatch: 'W/"a", "b"',
      });
      expect(capturedList.seen).toMatchObject({ 'If-None-Match': 'W/"a", "b"' });
      fetchMock.mockRestore();

      const capturedWildcard = captureHeaders();
      await new MediaService(env).fetch('/uploads/foto_5a141d3978.png', { ifNoneMatch: '*' });
      expect(capturedWildcard.seen).not.toHaveProperty('If-None-Match');
    });

    it('refuses a 304 when upstream reports a disallowed content type', async () => {
      fetchMock = jest.spyOn(globalThis, 'fetch').mockImplementation(
        async () =>
          new Response(null, {
            status: 304,
            headers: { 'content-type': 'image/svg+xml', etag: 'W/"svg"' },
          }),
      );

      await expect(
        new MediaService(env).fetch('/uploads/foto_5a141d3978.svg', { ifNoneMatch: 'W/"svg"' }),
      ).rejects.toMatchObject({ kind: 'unsupported' });
    });

    it('coalesces concurrent unconditional fetches for the same media asset', async () => {
      let calls = 0;
      fetchMock = jest.spyOn(globalThis, 'fetch').mockImplementation(async () => {
        calls += 1;
        await new Promise((resolve) => setTimeout(resolve, 20));
        return new Response(new Uint8Array([1, 2, 3]), {
          status: 200,
          headers: { 'content-type': 'image/png', etag: 'W/"abc"' },
        });
      });

      const service = new MediaService(env);
      const results = await Promise.all([
        service.fetch('/uploads/foto_5a141d3978.png'),
        service.fetch('/uploads/foto_5a141d3978.png'),
        service.fetch('/uploads/foto_5a141d3978.png'),
      ]);

      expect(calls).toBe(1);
      expect(results).toHaveLength(3);
      for (const r of results) {
        expect(r).toMatchObject({ kind: 'file', contentType: 'image/png' });
      }
    });

    it('does not echo a whole tag list as if it were one entity tag', async () => {
      // The client named several tags and the CMS did not say which one it
      // matched. There is no single validator to publish, so none is invented.
      fetchMock = jest
        .spyOn(globalThis, 'fetch')
        .mockImplementation(async () => new Response(null, { status: 304 }));

      const result = await new MediaService(env).fetch('/uploads/foto_5a141d3978.png', {
        ifNoneMatch: 'W/"a", "b"',
      });

      expect(result).toEqual({ kind: 'not-modified', etag: null });
    });

    it('refuses a 304 to a request that carried no validator', async () => {
      // Nothing was asked conditionally, so there is no client copy this could
      // confirm. Treating it as "still current" would serve an empty answer for
      // an image the client may never have seen.
      fetchMock = jest
        .spyOn(globalThis, 'fetch')
        .mockImplementation(async () => new Response(null, { status: 304 }));

      await expect(
        new MediaService(env).fetch('/uploads/foto_5a141d3978.png'),
      ).rejects.toMatchObject({ kind: 'unavailable' });
    });

    it('normalises contentType to the bare allowlisted MIME type and sends Accept: */* for attachments', async () => {
      let seenAccept: string | undefined;
      fetchMock = jest.spyOn(globalThis, 'fetch').mockImplementation(async (_url, init) => {
        seenAccept = ((init?.headers ?? {}) as Record<string, string>)['Accept'];
        return new Response(new Uint8Array([0x25, 0x50, 0x44, 0x46]), {
          status: 200,
          headers: { 'content-type': 'APPLICATION/PDF; charset=utf-8; x=1', etag: 'W/"pdf"' },
        });
      });

      const file = await new MediaService(env).fetch('/uploads/doc.pdf', { attachment: true });
      expect(seenAccept).toBe('*/*');
      expect(file).toMatchObject({
        kind: 'file',
        contentType: 'application/pdf',
        etag: 'W/"pdf"',
      });
    });

    it('coalesces concurrent conditional fetches that carry the same validator', async () => {
      let calls = 0;
      fetchMock = jest.spyOn(globalThis, 'fetch').mockImplementation(async () => {
        calls += 1;
        await new Promise((resolve) => setTimeout(resolve, 20));
        return new Response(new Uint8Array([1, 2, 3]), {
          status: 200,
          headers: { 'content-type': 'image/png', etag: 'W/"current"' },
        });
      });

      const service = new MediaService(env);
      const results = await Promise.all([
        service.fetch('/uploads/foto_5a141d3978.png', { ifNoneMatch: 'W/"stale"' }),
        service.fetch('/uploads/foto_5a141d3978.png', { ifNoneMatch: 'W/"stale"' }),
        service.fetch('/uploads/foto_5a141d3978.png', { ifNoneMatch: 'W/"stale"' }),
      ]);

      expect(calls).toBe(1);
      expect(results).toHaveLength(3);
      for (const r of results) {
        expect(r).toMatchObject({ kind: 'file', contentType: 'image/png', etag: 'W/"current"' });
      }
    });

    it('refuses a bare 304 without Content-Type when the file extension is not allowed for the route', async () => {
      fetchMock = jest
        .spyOn(globalThis, 'fetch')
        .mockImplementation(
          async () => new Response(null, { status: 304, headers: { etag: 'W/"pdf"' } }),
        );

      const service = new MediaService(env);
      // PDF is allowed as attachment, never on the inline raster image route.
      await expect(
        service.fetch('/uploads/report_123.pdf', { ifNoneMatch: 'W/"pdf"' }),
      ).rejects.toMatchObject({ kind: 'unsupported' });
      // SVG is disallowed on both routes.
      await expect(
        service.fetch('/uploads/diagram_123.svg', { ifNoneMatch: 'W/"pdf"', attachment: true }),
      ).rejects.toMatchObject({ kind: 'unsupported' });
      // Attachment route still honours a bare 304 for an allowlisted PDF.
      await expect(
        service.fetch('/uploads/report_123.pdf', { ifNoneMatch: 'W/"pdf"', attachment: true }),
      ).resolves.toEqual({ kind: 'not-modified', etag: 'W/"pdf"' });
    });

    it('coalesces concurrent fetches for the same asset even with distinct If-None-Match validators and sends Accept-Encoding: identity', async () => {
      let calls = 0;
      const seenAcceptEncodings: Array<string | undefined> = [];
      fetchMock = jest.spyOn(globalThis, 'fetch').mockImplementation(async (_url, init) => {
        calls += 1;
        seenAcceptEncodings.push(
          ((init?.headers ?? {}) as Record<string, string>)['Accept-Encoding'],
        );
        await new Promise((resolve) => setTimeout(resolve, 25));
        return new Response(new Uint8Array([9, 8, 7]), {
          status: 200,
          headers: { 'content-type': 'image/png', etag: 'W/"current"' },
        });
      });

      const service = new MediaService(env);
      // 20 concurrent requests (> maxConcurrentFetches=16) with distinct tags
      // must share one upstream download rather than exhausting slots or heap.
      const tags = Array.from({ length: 19 }, (_, i) => `"bogus-${i}"`).concat(['"current"']);
      const results = await Promise.all(
        tags.map((ifNoneMatch) => service.fetch('/uploads/banner_5a141d3978.png', { ifNoneMatch })),
      );

      expect(calls).toBe(1);
      expect(seenAcceptEncodings).toEqual(['identity']);
      for (const result of results.slice(0, 19)) {
        expect(result).toMatchObject({
          kind: 'file',
          contentType: 'image/png',
          etag: 'W/"current"',
        });
      }
      // Weak comparison per RFC 9110 §8.8.3.2 matches `"current"` against `W/"current"`.
      expect(results[19]).toEqual({ kind: 'not-modified', etag: 'W/"current"' });
    });
  });
});
