import { Env } from '../../config/env.schema';
import { PrismaService } from '../../prisma/prisma.service';
import { UserTestEnvironmentService } from './user-test-environment.service';

describe('UserTestEnvironmentService', () => {
  function makeService(options: {
    enabled: boolean;
    meals?: number;
    timetableEntries?: number;
    timetableGroups?: number;
    timetableContexts?: number;
    publicCalendars?: number;
  }): {
    service: UserTestEnvironmentService;
    prisma: {
      meal: { count: jest.Mock };
      timetableEntry: { count: jest.Mock };
      timetableGroup: { count: jest.Mock };
      timetableContext: { count: jest.Mock };
      publicCalendar: { count: jest.Mock };
    };
  } {
    const prisma = {
      meal: { count: jest.fn().mockResolvedValue(options.meals ?? 0) },
      timetableEntry: {
        count: jest.fn().mockResolvedValue(options.timetableEntries ?? 0),
      },
      timetableGroup: {
        count: jest.fn().mockResolvedValue(options.timetableGroups ?? 0),
      },
      timetableContext: {
        count: jest.fn().mockResolvedValue(options.timetableContexts ?? 0),
      },
      publicCalendar: {
        count: jest.fn().mockResolvedValue(options.publicCalendars ?? 0),
      },
    };
    const env = { USER_TEST_DATA_ENABLED: options.enabled } as Env;
    return {
      service: new UserTestEnvironmentService(prisma as unknown as PrismaService, env),
      prisma,
    };
  }

  it('is active whenever the deployment explicitly enables user-test data', async () => {
    const { service, prisma } = makeService({ enabled: true });

    await expect(service.isActive()).resolves.toBe(true);
    expect(prisma.meal.count).not.toHaveBeenCalled();
  });

  it.each([
    ['meals', { meals: 1 }],
    ['timetable entries', { timetableEntries: 1 }],
    ['timetable groups', { timetableGroups: 1 }],
    ['timetable contexts', { timetableContexts: 1 }],
    ['public calendars', { publicCalendars: 1 }],
  ])(
    'stays active while seeded %s remain even if the switch was turned off too early',
    async (_label, counts) => {
      const { service } = makeService({ enabled: false, ...counts });
      await expect(service.isActive()).resolves.toBe(true);
    },
  );

  it('is inactive only when both the switch and all seeded rows are absent', async () => {
    const { service } = makeService({ enabled: false });
    await expect(service.isActive()).resolves.toBe(false);
  });

  it('caches the database check and uses bounded single-row sequential probes', async () => {
    const { service, prisma } = makeService({ enabled: false, meals: 1 });

    await expect(service.isActive()).resolves.toBe(true);
    await expect(service.isActive()).resolves.toBe(true);

    expect(prisma.meal.count).toHaveBeenCalledTimes(1);
    expect(prisma.meal.count).toHaveBeenCalledWith({
      where: { source: 'user-test' },
      take: 1,
    });
    // Short-circuits on the first hit without opening 4 additional pool queries.
    expect(prisma.timetableEntry.count).not.toHaveBeenCalled();
  });
});
