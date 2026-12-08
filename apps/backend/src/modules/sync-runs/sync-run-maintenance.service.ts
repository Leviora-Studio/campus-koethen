import { Inject, Injectable } from '@nestjs/common';
import { ENV } from '../../config/app-config.module';
import { Env } from '../../config/env.schema';
import { PrismaService } from '../../prisma/prisma.service';

const DAY_MS = 86_400_000;

/** The error classification of a run the worker did not get to finish. */
export const INTERRUPTED = 'interrupted';

/**
 * Upkeep of the four sync-run tables, the only diagnostics there are (no logs).
 */
@Injectable()
export class SyncRunMaintenanceService {
  constructor(
    private readonly prisma: PrismaService,
    @Inject(ENV) private readonly env: Env,
  ) {}

  /**
   * Closes the runs a stopped worker left open: called at boot, before any
   * job starts, so whatever is 'running' then was cut off (a crash, a kill
   * past the stop grace period). A manual CLI sync that is still alive in that
   * moment writes its real outcome over this when it ends.
   */
  async markInterrupted(now = new Date()): Promise<number> {
    const where = { status: 'running' };
    const closed = { status: 'failed', finishedAt: now };
    const counts = await this.prisma.$transaction([
      this.prisma.syncRun.updateMany({ where, data: { ...closed, errorMessage: INTERRUPTED } }),
      this.prisma.timetableSyncRun.updateMany({
        where,
        data: { ...closed, errorCode: INTERRUPTED },
      }),
      this.prisma.publicCalendarSyncRun.updateMany({
        where,
        data: { ...closed, errorCode: INTERRUPTED },
      }),
      this.prisma.sportsSyncRun.updateMany({ where, data: { ...closed, errorCode: INTERRUPTED } }),
    ]);
    return counts.reduce((sum, { count }) => sum + count, 0);
  }

  /**
   * Deletes the runs older than `SYNC_RUN_RETENTION_DAYS`.
   *
   * The newest successful run of each source stays, however old: the API reads
   * "last successful sync" from it (and the timetable its confirmed window), so
   * deleting it would show a source that has not synced for a month as never
   * synced. "Newest" follows the reader: the canteen reads by start, the
   * others by end.
   */
  async prune(now = new Date()): Promise<number> {
    const cutoff = new Date(now.getTime() - this.env.SYNC_RUN_RETENTION_DAYS * DAY_MS);
    const success = 'success';

    const canteens = await this.prisma.syncRun.groupBy({
      by: ['canteenId'],
      where: { status: success },
      _max: { startedAt: true },
    });
    const canteenKeep = canteens.flatMap(({ canteenId, _max }) =>
      _max.startedAt ? [{ canteenId, status: success, startedAt: _max.startedAt }] : [],
    );

    const timetable = await this.prisma.timetableSyncRun.groupBy({
      by: ['kind'],
      where: { status: success, finishedAt: { not: null } },
      _max: { finishedAt: true },
    });
    const timetableKeep = timetable.flatMap(({ kind, _max }) =>
      _max.finishedAt ? [{ kind, status: success, finishedAt: _max.finishedAt }] : [],
    );

    const calendars = await this.prisma.publicCalendarSyncRun.groupBy({
      by: ['kind', 'calendarSlug'],
      where: { status: success, finishedAt: { not: null } },
      _max: { finishedAt: true },
    });
    const calendarKeep = calendars.flatMap(({ kind, calendarSlug, _max }) =>
      _max.finishedAt ? [{ kind, calendarSlug, status: success, finishedAt: _max.finishedAt }] : [],
    );

    const sports = await this.prisma.sportsSyncRun.aggregate({
      where: { status: success, finishedAt: { not: null } },
      _max: { finishedAt: true },
    });
    const sportsKeep = sports._max.finishedAt
      ? [{ status: success, finishedAt: sports._max.finishedAt }]
      : [];

    const old = { startedAt: { lt: cutoff } };
    const except = <T>(keep: T[]) => (keep.length > 0 ? { NOT: { OR: keep } } : {});
    const counts = await this.prisma.$transaction([
      this.prisma.syncRun.deleteMany({ where: { ...old, ...except(canteenKeep) } }),
      this.prisma.timetableSyncRun.deleteMany({ where: { ...old, ...except(timetableKeep) } }),
      this.prisma.publicCalendarSyncRun.deleteMany({ where: { ...old, ...except(calendarKeep) } }),
      this.prisma.sportsSyncRun.deleteMany({ where: { ...old, ...except(sportsKeep) } }),
    ]);
    return counts.reduce((sum, { count }) => sum + count, 0);
  }
}
