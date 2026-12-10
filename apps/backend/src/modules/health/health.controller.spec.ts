import type { Response } from 'express';
import { PrismaService } from '../../prisma/prisma.service';
import { StrapiClient } from '../strapi/strapi.client';
import { HealthController } from './health.controller';

describe('HealthController', () => {
  it('coalesces and briefly caches /health/ready probes to prevent dependency amplification', async () => {
    const ping = jest.fn(async () => {
      await new Promise((resolve) => setTimeout(resolve, 15));
    });
    const probe = jest.fn(async () => {
      await new Promise((resolve) => setTimeout(resolve, 15));
    });
    const controller = new HealthController(
      { ping } as unknown as PrismaService,
      { isConfigured: true, probe } as unknown as StrapiClient,
    );
    const makeRes = () => ({ status: jest.fn() }) as unknown as Response;

    const results = await Promise.all([
      controller.ready(makeRes()),
      controller.ready(makeRes()),
      controller.ready(makeRes()),
    ]);
    await controller.ready(makeRes());

    expect(ping).toHaveBeenCalledTimes(1);
    expect(probe).toHaveBeenCalledTimes(1);
    for (const result of results) {
      expect(result.status).toBe('ok');
    }
  });
});
