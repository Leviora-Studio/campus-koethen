import { EventEmitter } from 'node:events';
import { handleSignalsOnce, WorkerRuntime } from './worker-runtime';

/** A promise and the function that settles it, for work held in flight. */
function deferred(): { promise: Promise<void>; resolve: () => void } {
  let resolve!: () => void;
  const promise = new Promise<void>((settle) => {
    resolve = settle;
  });
  return { promise, resolve };
}

describe('WorkerRuntime', () => {
  afterEach(() => {
    jest.useRealTimers();
  });

  // The worker used to close the database connection the moment a stop
  // arrived. A sync in flight then failed half-written and its run stayed
  // 'running' for good.
  it('lets a running job finish before it closes', async () => {
    const events: string[] = [];
    const run = deferred();
    const runtime = new WorkerRuntime('UTC', async () => {
      events.push('closed');
    });
    const job = runtime.job('0 * * * *', async () => {
      await run.promise;
      events.push('job finished');
    });

    const triggered = job.trigger();
    const stopped = runtime.shutdown();
    await Promise.resolve();
    expect(events).toEqual([]);

    run.resolve();
    await triggered;
    await stopped;
    expect(events).toEqual(['job finished', 'closed']);
  });

  it('closes after the grace period when a job does not finish', async () => {
    jest.useFakeTimers();
    const close = jest.fn(async () => undefined);
    const runtime = new WorkerRuntime('UTC', close, 25_000);
    void runtime.job('0 * * * *', () => new Promise<void>(() => undefined)).trigger();

    const stopped = runtime.shutdown();
    await jest.advanceTimersByTimeAsync(24_999);
    expect(close).not.toHaveBeenCalled();
    await jest.advanceTimersByTimeAsync(1);
    await stopped;
    expect(close).toHaveBeenCalledTimes(1);
  });

  it('starts no further run once it is stopping', async () => {
    const run = jest.fn(async () => undefined);
    const runtime = new WorkerRuntime('UTC', async () => undefined);
    const job = runtime.job('0 * * * *', run);

    await runtime.shutdown();
    await job.trigger();
    // A job built during the stop (the boot sequence goes on) is stopped too.
    await runtime.job('0 * * * *', run).trigger();
    expect(run).not.toHaveBeenCalled();
  });

  it('waits for tracked boot work as well', async () => {
    const events: string[] = [];
    const seed = deferred();
    const runtime = new WorkerRuntime('UTC', async () => {
      events.push('closed');
    });
    const booting = runtime.track(
      seed.promise.then(() => {
        events.push('seeded');
      }),
    );

    const stopped = runtime.shutdown();
    await Promise.resolve();
    seed.resolve();
    await booting;
    await stopped;
    expect(events).toEqual(['seeded', 'closed']);
  });

  it('closes once however often it is asked to stop', async () => {
    const close = jest.fn(async () => undefined);
    const runtime = new WorkerRuntime('UTC', close);

    await Promise.all([runtime.shutdown(), runtime.shutdown()]);
    await runtime.shutdown();
    expect(close).toHaveBeenCalledTimes(1);
  });

  it('keeps a failing job from blocking the stop', async () => {
    const close = jest.fn(async () => undefined);
    const runtime = new WorkerRuntime('UTC', close);
    await runtime
      .job('0 * * * *', () => {
        throw new Error('synchronous failure');
      })
      .trigger();

    await runtime.shutdown();
    expect(close).toHaveBeenCalledTimes(1);
  });

  it('runs a job only once at a time', async () => {
    const run = deferred();
    const body = jest.fn(() => run.promise);
    const runtime = new WorkerRuntime('UTC', async () => undefined);
    const job = runtime.job('0 * * * *', body);

    const first = job.trigger();
    await job.trigger();
    expect(body).toHaveBeenCalledTimes(1);
    run.resolve();
    await first;
    await job.trigger();
    expect(body).toHaveBeenCalledTimes(2);
  });
});

describe('handleSignalsOnce', () => {
  // Nest's shutdown hooks and the worker's own handler both closed the
  // application on the same SIGTERM, and a second Ctrl+C closed it again.
  it('hands the first of several signals on, and only that one', () => {
    const target = new EventEmitter();
    const handler = jest.fn();
    handleSignalsOnce(['SIGTERM', 'SIGINT'], handler, target);

    target.emit('SIGTERM');
    target.emit('SIGINT');
    target.emit('SIGTERM');
    expect(handler).toHaveBeenCalledTimes(1);
    expect(handler).toHaveBeenCalledWith('SIGTERM');
  });
});
