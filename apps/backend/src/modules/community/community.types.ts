// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import { ApiProperty } from '@nestjs/swagger';
import { ContentBlock } from '../../common/content/content-blocks';
import { ResponseMetaDto } from '../../common/dto/meta.dto';

/**
 * Public shapes for /v1/community/*.
 *
 * Nothing here names a person, a membership or a Talk conversation's content.
 * `joinUrl` is the only field carrying a Talk identifier (AGENTS.md §7), and
 * it is an editorial value an editor pasted into Strapi.
 */

export class CommunityCategoryDto {
  @ApiProperty({ example: 'freizeit', description: 'Stable, never localised.' })
  slug!: string;

  @ApiProperty({ example: 'Freizeit', description: 'Name in the resolved locale.' })
  name!: string;
}

export class RecommendedGroupDto {
  @ApiProperty({ example: 'https://cloud.hs-anhalt.de/call/abcd2345' })
  joinUrl!: string;

  @ApiProperty({ example: 0, description: 'Order of the recommended groups, ascending.' })
  sortOrder!: number;
}

export class HiddenGroupDto {
  @ApiProperty({ example: 'https://cloud.hs-anhalt.de/call/abcd2345' })
  joinUrl!: string;
}

export class CommunityGroupFlagsDto {
  @ApiProperty({ type: [RecommendedGroupDto] })
  recommended!: RecommendedGroupDto[];

  @ApiProperty({ type: [HiddenGroupDto] })
  hidden!: HiddenGroupDto[];
}

export class CommunityGuidelinesDto {
  @ApiProperty({ example: 'Regeln für Community-Gruppen' })
  title!: string;

  @ApiProperty({
    type: 'array',
    items: { type: 'object', additionalProperties: true },
    description: 'Sanitised content blocks, same rules as news content.',
  })
  body!: ContentBlock[];
}

export class CommunityCategoriesResponseDto {
  @ApiProperty({ type: [CommunityCategoryDto] }) data!: CommunityCategoryDto[];
  @ApiProperty({ type: ResponseMetaDto }) meta!: ResponseMetaDto;
}

export class CommunityGroupFlagsResponseDto {
  @ApiProperty({ type: CommunityGroupFlagsDto }) data!: CommunityGroupFlagsDto;
  @ApiProperty({ type: ResponseMetaDto }) meta!: ResponseMetaDto;
}

export class CommunityGuidelinesResponseDto {
  @ApiProperty({
    type: CommunityGuidelinesDto,
    nullable: true,
    description: 'Null when no version is published; the app then shows its built-in text.',
  })
  data!: CommunityGuidelinesDto | null;

  @ApiProperty({ type: ResponseMetaDto }) meta!: ResponseMetaDto;
}
