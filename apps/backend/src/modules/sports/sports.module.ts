import { Module } from '@nestjs/common';
import { AnnyClient } from './anny.client';
import { SportsSyncService } from './sports-sync.service';

@Module({
  providers: [AnnyClient, SportsSyncService],
  exports: [SportsSyncService],
})
export class SportsModule {}
