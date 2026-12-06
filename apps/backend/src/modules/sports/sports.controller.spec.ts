import { ApiError } from '../../common/errors/api-error';
import { SportsController } from './sports.controller';
import { SportsService } from './sports.service';

/**
 * Query and metadata contract of GET /v1/sports (docs/sports.md §6).
 */
describe('SportsController', () => {
  const syncedAt = new Date('2026-12-06T18:00:00.000Z');

  function harness() {
    const list = jest.fn().mockResolvedValue({
      data: { cards: [], offers: [] },
      lastSuccessfulSyncAt: syncedAt,
      dataStale: false,
    });
    const controller = new SportsController({ list } as unknown as SportsService);
    return { controller, list };
  }

  it('loads every site when no site is given', async () => {
    const { controller, list } = harness();

    const response = await controller.list({ requestedLocale: 'de', resolvedLocale: 'de' }, {});

    expect(list).toHaveBeenCalledWith(undefined);
    expect(response.meta).toEqual({
      requestedLocale: 'de',
      resolvedLocale: 'de',
      translationFallback: false,
      lastSuccessfulSyncAt: '2026-12-06T18:00:00.000Z',
      dataStale: false,
    });
  });

  it('serves German source text as a fallback when English is asked for', async () => {
    const { controller } = harness();

    const response = await controller.list({ requestedLocale: 'en', resolvedLocale: 'en' }, {});

    expect(response.meta).toMatchObject({
      requestedLocale: 'en',
      resolvedLocale: 'de',
      translationFallback: true,
    });
  });

  it.each(['koethen', 'bernburg', 'dessau'])('filters by %s', async (site) => {
    const { controller, list } = harness();

    await controller.list({ requestedLocale: 'de', resolvedLocale: 'de' }, { site });

    expect(list).toHaveBeenCalledWith(site);
  });

  it.each(['Köthen', 'berlin', '', 'koethen,dessau'])('rejects the site %p', async (site) => {
    const { controller, list } = harness();

    await expect(
      controller.list({ requestedLocale: 'de', resolvedLocale: 'de' }, { site }),
    ).rejects.toBeInstanceOf(ApiError);
    expect(list).not.toHaveBeenCalled();
  });

  it('rejects a repeated site parameter', async () => {
    const { controller } = harness();

    await expect(
      controller.list(
        { requestedLocale: 'de', resolvedLocale: 'de' },
        { site: ['koethen', 'dessau'] },
      ),
    ).rejects.toBeInstanceOf(ApiError);
  });

  it('reports a never synchronised list as such', async () => {
    const { controller, list } = harness();
    list.mockResolvedValue({
      data: { cards: [], offers: [] },
      lastSuccessfulSyncAt: null,
      dataStale: true,
    });

    const response = await controller.list({ requestedLocale: 'de', resolvedLocale: 'de' }, {});

    expect(response.meta).toMatchObject({ lastSuccessfulSyncAt: null, dataStale: true });
  });
});
