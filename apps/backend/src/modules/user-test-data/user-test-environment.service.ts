import { Inject, Injectable } from '@nestjs/common';
import { TtlCache } from '../../common/cache/ttl-cache';
import { ENV } from '../../config/app-config.module';
import { Env } from '../../config/env.schema';
import { PrismaService } from '../../prisma/prisma.service';
import { USER_TEST_SOURCE } from './user-test-data.constants';

const ENVIRONMENT_CACHE_TTL_MS = 30_000;

@Injectable()
export class UserTestEnvironmentService {
  // Briefly caches the synthetic-row check and coalesces concurrent callers so
  // `/v1/environment` cannot amplify parallel DB queries against the pool.
  private readonly cache = new TtlCache<boolean>(ENVIRONMENT_CACHE_TTL_MS, 1);

  constructor(
    private readonly prisma: PrismaService,
    @Inject(ENV) private readonly env: Env,
  ) {}

  /**
   * The row check prevents a deployment from hiding its disclosure merely by
   * flipping the switch before the synthetic rows have been removed.
   */
  async isActive(): Promise<boolean> {
    if (this.env.USER_TEST_DATA_ENABLED) return true;

    return this.cache.getOrSet('active', async () => {
      // Check sequentially with `take: 1` so one call uses at most a single
      // connection and stops immediately upon finding any synthetic row.
      const where = { source: USER_TEST_SOURCE };
      if ((await this.prisma.meal.count({ where, take: 1 })) > 0) return true;
      if ((await this.prisma.timetableEntry.count({ where, take: 1 })) > 0) return true;
      if ((await this.prisma.timetableGroup.count({ where, take: 1 })) > 0) return true;
      if ((await this.prisma.timetableContext.count({ where, take: 1 })) > 0) return true;
      if ((await this.prisma.publicCalendar.count({ where, take: 1 })) > 0) return true;
      return false;
    });
  }
}
