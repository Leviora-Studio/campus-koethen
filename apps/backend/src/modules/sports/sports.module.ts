import { Module } from '@nestjs/common';
import { AnnyClient } from './anny.client';
import { SportsSyncService } from './sports-sync.service';
import { SportsController } from './sports.controller';
import { SportsService } from './sports.service';

@Module({
  controllers: [SportsController],
  providers: [AnnyClient, SportsSyncService, SportsService],
  exports: [SportsSyncService],
})
export class SportsModule {}
