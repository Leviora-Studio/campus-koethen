// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import { Controller, Get } from '@nestjs/common';
import { ApiOkResponse, ApiOperation, ApiQuery, ApiTags } from '@nestjs/swagger';
import { ApiResponse, buildMeta } from '../../common/dto/meta.dto';
import { LocaleResolution } from '../../common/locale/locale';
import { RequestLocale } from '../../common/locale/locale.decorator';
import { CommunityService } from './community.service';
import {
  CommunityCategoriesResponseDto,
  CommunityCategoryDto,
  CommunityGroupFlagsDto,
  CommunityGroupFlagsResponseDto,
  CommunityGuidelinesDto,
  CommunityGuidelinesResponseDto,
} from './community.types';

@ApiTags('community')
@Controller({ path: 'community', version: '1' })
export class CommunityController {
  constructor(private readonly community: CommunityService) {}

  @Get('categories')
  @ApiOperation({
    summary: 'List active community group categories.',
    description:
      'The categories a Talk group may name in the "Kategorie:" line of its description. ' +
      'Untranslated names fall back to German.',
  })
  @ApiQuery({ name: 'locale', required: false, enum: ['de', 'en'] })
  @ApiOkResponse({
    description: 'Ordered by sortOrder, then name.',
    type: CommunityCategoriesResponseDto,
  })
  async categories(
    @RequestLocale() locale: LocaleResolution,
  ): Promise<ApiResponse<CommunityCategoryDto[]>> {
    const result = await this.community.categories(locale);
    return {
      data: result.data,
      meta: buildMeta({ ...locale, translationFallback: result.translationFallback }),
    };
  }

  @Get('group-flags')
  @ApiOperation({
    summary: 'Recommended and hidden community groups.',
    description:
      'Published flags only. A join link is the only Talk identifier this API serves. ' +
      'A group that is both recommended and hidden is listed as hidden only.',
  })
  @ApiQuery({ name: 'locale', required: false, enum: ['de', 'en'] })
  @ApiOkResponse({ type: CommunityGroupFlagsResponseDto })
  async groupFlags(
    @RequestLocale() locale: LocaleResolution,
  ): Promise<ApiResponse<CommunityGroupFlagsDto>> {
    const data = await this.community.groupFlags();
    return { data, meta: buildMeta({ ...locale, translationFallback: false }) };
  }

  @Get('guidelines')
  @ApiOperation({
    summary: 'Published community group guidelines, if any.',
    description:
      '`data` is null when no version is published; the app then shows its built-in text.',
  })
  @ApiQuery({ name: 'locale', required: false, enum: ['de', 'en'] })
  @ApiOkResponse({ type: CommunityGuidelinesResponseDto })
  async guidelines(
    @RequestLocale() locale: LocaleResolution,
  ): Promise<ApiResponse<CommunityGuidelinesDto | null>> {
    const result = await this.community.guidelines(locale);
    return {
      data: result.data,
      meta: buildMeta({
        ...locale,
        translationFallback: result.translationFallback,
        ...(result.droppedBlockTypes.length > 0
          ? { droppedBlockTypes: result.droppedBlockTypes }
          : {}),
      }),
    };
  }
}
