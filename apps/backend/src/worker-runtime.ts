import type { CronJob } from 'cron';
import { createWorkerCronJob } from './worker-cron';

/**
 * How long a stop waits for the jobs in flight. Below the 30 s the worker's
 * compose service grants before it kills the container (`stop_grace_period`),
 * so the database connection is still closed in order.
 */
export const WORKER_SHUTDOWN_GRACE_MS = 25_000;

/** One scheduled sync. It never runs twice at once and never after a stop. */
export class WorkerJob {
  private current: Promise<void> | null = null;
  private stopped = false;
  private readonly cron: CronJob;

  constructor(
    cronTime: string,
    timeZone: string,
    private readonly run: () => Promise<unknown>,
  ) {
    this.cron = createWorkerCronJob(cronTime, timeZone, () => {
      void this.trigger();
    });
  }

  /** Runs the job now, unless it is running already or the worker is stopping. */
  trigger(): Promise<void> {
    if (this.stopped || this.current) return Promise.resolve();
    const current = this.execute().finally(() => {
      this.current = null;
    });
    this.current = current;
    return current;
  }

  /** Settles once the run in flight, if any, has ended. */
  idle(): Promise<void> {
    return this.current ?? Promise.resolve();
  }

  start(): void {
    if (!this.stopped) this.cron.start();
  }

  stop(): void {
    this.stopped = true;
    void this.cron.stop();
  }

  private async execute(): Promise<void> {
    try {
      await this.run();
    } catch {
      // A failure in one source must leave the other jobs and the next tick available.
    }
  }
}

/**
 * The worker's jobs and the work at boot, and how they end.
 *
 * A stop used to close the database connection at once. A sync in flight then
 * failed half-way and its run stayed 'running'. Now a stop lets the jobs in
 * flight finish, for up to [graceMs], and closes only then, and only once.
 */
export class WorkerRuntime {
  private readonly jobs: WorkerJob[] = [];
  private readonly tasks = new Set<Promise<void>>();
  private stopping: Promise<void> | null = null;

  constructor(
    private readonly timeZone: string,
    private readonly close: () => Promise<void>,
    private readonly graceMs = WORKER_SHUTDOWN_GRACE_MS,
  ) {}

  job(cronTime: string, run: () => Promise<unknown>): WorkerJob {
    const job = new WorkerJob(cronTime, this.timeZone, run);
    if (this.stopping) job.stop();
    this.jobs.push(job);
    return job;
  }

  /** Work outside the jobs (seeding, the boot sequence) a stop waits for too. */
  async track<T>(work: Promise<T>): Promise<T> {
    const settled = work.then(
      () => undefined,
      () => undefined,
    );
    this.tasks.add(settled);
    try {
      return await work;
    } finally {
      this.tasks.delete(settled);
    }
  }

  start(): void {
    for (const job of this.jobs) job.start();
  }

  shutdown(): Promise<void> {
    this.stopping ??= this.drainAndClose();
    return this.stopping;
  }

  private async drainAndClose(): Promise<void> {
    for (const job of this.jobs) job.stop();
    const idle = Promise.all([...this.jobs.map((job) => job.idle()), ...this.tasks]);
    let timer: NodeJS.Timeout | undefined;
    const grace = new Promise<void>((resolve) => {
      timer = setTimeout(resolve, this.graceMs);
    });
    try {
      await Promise.race([idle, grace]);
    } finally {
      clearTimeout(timer);
    }
    await this.close();
  }
}

/**
 * Calls [handler] for the first of [signals] and ignores every later one.
 *
 * The worker's own handler and Nest's shutdown hooks used to close the
 * application on the same SIGTERM, and a second Ctrl+C closed it again.
 */
export function handleSignalsOnce(
  signals: readonly NodeJS.Signals[],
  handler: (signal: NodeJS.Signals) => void,
  target: Pick<NodeJS.EventEmitter, 'on'> = process,
): void {
  let handled = false;
  for (const signal of signals) {
    target.on(signal, () => {
      if (handled) return;
      handled = true;
      handler(signal);
    });
  }
}
