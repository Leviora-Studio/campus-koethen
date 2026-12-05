// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import { CommunityController } from './community.controller';
import { CommunityService } from './community.service';

describe('CommunityController', () => {
  const service = {
    categories: jest.fn(async () => ({
      data: [{ slug: 'freizeit', name: 'Leisure' }],
      translationFallback: true,
    })),
    groupFlags: jest.fn(async () => ({ recommended: [], hidden: [] })),
    guidelines: jest.fn(async () => ({
      data: null,
      translationFallback: false,
      droppedBlockTypes: [],
    })),
  };
  const controller = new CommunityController(service as unknown as CommunityService);
  const locale = { requestedLocale: 'en' as const, resolvedLocale: 'en' as const };

  it('serves categories with the usual locale meta', async () => {
    const response = await controller.categories(locale);
    expect(response.data).toEqual([{ slug: 'freizeit', name: 'Leisure' }]);
    expect(response.meta).toMatchObject({
      requestedLocale: 'en',
      resolvedLocale: 'en',
      translationFallback: true,
    });
  });

  it('serves the group flags without translation fallback', async () => {
    const response = await controller.groupFlags(locale);
    expect(response.data).toEqual({ recommended: [], hidden: [] });
    expect(response.meta.translationFallback).toBe(false);
  });

  it('serves data null when no guidelines are published', async () => {
    const response = await controller.guidelines(locale);
    expect(response.data).toBeNull();
  });
});
