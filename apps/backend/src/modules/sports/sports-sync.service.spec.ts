import { PrismaService } from '../../prisma/prisma.service';
import { AnnyCatalog, AnnyClient } from './anny.client';
import * as mapping from './sports-mapping';
import { SportsSyncService } from './sports-sync.service';

describe('SportsSyncService', () => {
  it('closes the run as failed when classifying the listing throws', async () => {
    const update = jest.fn().mockResolvedValue({});
    const transaction = jest.fn();
    const prisma = {
      sportsSyncRun: { create: jest.fn().mockResolvedValue({ id: 'run-id' }), update },
      $transaction: transaction,
    } as unknown as PrismaService;
    const catalog = {
      resources: [{ id: 1, slug: 'demo-sport', name: 'Demo-Sport', bookingsEnabled: true }],
      services: new Map([['demo-sport', []]]),
    } as unknown as AnnyCatalog;
    const service = new SportsSyncService(prisma, {
      fetchCatalog: jest.fn().mockResolvedValue(catalog),
    } as unknown as AnnyClient);
    const classify = jest.spyOn(mapping, 'classifyEntry').mockImplementation(() => {
      throw new Error('unexpected shape');
    });

    let outcome;
    try {
      outcome = await service.sync();
    } finally {
      classify.mockRestore();
    }

    expect(outcome).toMatchObject({ status: 'failed', errorCode: 'mapping' });
    expect(transaction).not.toHaveBeenCalled();
    expect(update).toHaveBeenCalledWith(
      expect.objectContaining({ data: expect.objectContaining({ status: 'failed' }) }),
    );
  });
});
