import { Controller, Get, Query } from '@nestjs/common';
import { ApiOkResponse, ApiOperation, ApiQuery, ApiTags } from '@nestjs/swagger';
import { z } from 'zod';
import { ApiResponse, buildMeta } from '../../common/dto/meta.dto';
import { LocaleResolution } from '../../common/locale/locale';
import { RequestLocale } from '../../common/locale/locale.decorator';
import { CAMPUS_SITES } from '../../common/site/campus-site';
import { parseWith } from '../../common/validation/query';
import { SportsService } from './sports.service';
import { SportsDataDto, SportsResponseDto } from './sports.types';

const querySchema = z.object({ site: z.enum(CAMPUS_SITES).optional() });

@ApiTags('sports')
@Controller({ path: 'sports', version: '1' })
export class SportsController {
  constructor(private readonly sports: SportsService) {}

  @Get()
  @ApiOperation({
    summary: 'The course list of the university sports programme.',
    description:
      'Courses, one-off actions, info entries and the card products, read from the public ' +
      'booking system by the worker. Booking happens only on anny, through `bookingUrl`. ' +
      'Names are German source text and never machine-translated; prices are decimal strings.',
  })
  @ApiQuery({ name: 'locale', required: false, enum: ['de', 'en'] })
  @ApiQuery({
    name: 'site',
    required: false,
    enum: CAMPUS_SITES,
    description: 'Only offers of this site. Cards are always included.',
  })
  @ApiOkResponse({ type: SportsResponseDto })
  async list(
    @RequestLocale() locale: LocaleResolution,
    @Query() query: Record<string, unknown>,
  ): Promise<ApiResponse<SportsDataDto>> {
    const { site } = parseWith(querySchema, query, locale.requestedLocale);
    const result = await this.sports.list(site);

    return {
      data: result.data,
      meta: buildMeta({
        requestedLocale: locale.requestedLocale,
        // Every delivered text is the German source; the labels for kind,
        // card, audience and site come from the app.
        resolvedLocale: 'de',
        translationFallback: locale.requestedLocale !== 'de',
        lastSuccessfulSyncAt: result.lastSuccessfulSyncAt?.toISOString() ?? null,
        dataStale: result.dataStale,
      }),
    };
  }
}
