// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import { Module } from '@nestjs/common';
import { PostEngagementCleanupService } from './post-engagement-cleanup.service';

/**
 * The worker's half of post engagement: no controller, only the nightly
 * cleanup. PrismaService and StrapiClient come from the global modules the
 * worker composes.
 */
@Module({
  providers: [PostEngagementCleanupService],
  exports: [PostEngagementCleanupService],
})
export class PostEngagementCleanupModule {}
