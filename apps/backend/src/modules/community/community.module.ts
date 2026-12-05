// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import { Module } from '@nestjs/common';
import { StrapiModule } from '../strapi/strapi.module';
import { CommunityController } from './community.controller';
import { CommunityService } from './community.service';

@Module({
  imports: [StrapiModule],
  controllers: [CommunityController],
  providers: [CommunityService],
})
export class CommunityModule {}
