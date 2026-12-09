import { DynamicModule, Global, Module } from '@nestjs/common';
import { DATABASE_TIMEOUTS, DatabaseTimeouts } from './database-timeouts';
import { PrismaService } from './prisma.service';

@Global()
@Module({})
export class PrismaModule {
  /**
   * The database for one process, with the limits that process needs. There is
   * deliberately no default: a root module that forgot to choose would give
   * the API the worker's two minutes, or cancel the worker's imports after the
   * API's ten seconds.
   */
  static forRoot(timeouts: DatabaseTimeouts): DynamicModule {
    return {
      module: PrismaModule,
      providers: [{ provide: DATABASE_TIMEOUTS, useValue: timeouts }, PrismaService],
      exports: [PrismaService],
    };
  }
}
