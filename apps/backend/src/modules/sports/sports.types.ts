import { ApiProperty } from '@nestjs/swagger';
import { ResponseMetaDto } from '../../common/dto/meta.dto';
import { CAMPUS_SITES, CampusSite } from '../../common/site/campus-site';

/**
 * Public shapes of GET /v1/sports (docs/sports.md §6).
 *
 * No anny id and no anny slug as a field of its own: the slug only travels
 * inside the finished `bookingUrl`, the same way `googleOpenUrl` carries a
 * calendar id (AGENTS.md §7). Names are German source text.
 */

export class SportsCardDto {
  @ApiProperty({ enum: ['gym', 'flex', 'special'], example: 'gym' })
  type!: 'gym' | 'flex' | 'special';

  @ApiProperty({ example: 'GYM-CARD - WiSe26/27', description: 'German source text.' })
  name!: string;

  @ApiProperty({
    type: String,
    nullable: true,
    example: '35.00',
    description: 'Price for students as a decimal string, never a float. Null when unknown.',
  })
  priceStudents!: string | null;

  @ApiProperty({
    type: String,
    nullable: true,
    example: '70.00',
    description: 'Price for staff as a decimal string. Null when unknown.',
  })
  priceStaff!: string | null;

  @ApiProperty({
    example: 'https://anny.co/b/book/hs-gym-card',
    description: 'Finished HTTPS link to the booking page on anny. Opened in the browser.',
  })
  bookingUrl!: string;
}

export class SportsOfferDto {
  @ApiProperty({ description: 'Own stable id. Not the anny id.' })
  id!: string;

  @ApiProperty({ example: 'Bogenschießen Köthen', description: 'German source text.' })
  name!: string;

  @ApiProperty({
    enum: ['course', 'action', 'info'],
    description:
      'course = regular course; action = one-off event; info = no recognisable card ("Infos auf anny").',
  })
  kind!: 'course' | 'action' | 'info';

  @ApiProperty({
    enum: CAMPUS_SITES,
    nullable: true,
    type: String,
    description: 'Campus site; null means across sites.',
  })
  site!: CampusSite | null;

  @ApiProperty({
    enum: ['flex', 'gym', 'special', 'none'],
    nullable: true,
    type: String,
    description: 'Card the course needs; null for actions and info entries.',
  })
  card!: 'flex' | 'gym' | 'special' | 'none' | null;

  @ApiProperty({ enum: ['all', 'staff'], description: 'staff = only for university staff.' })
  audience!: 'all' | 'staff';

  @ApiProperty({
    type: String,
    nullable: true,
    example: '10.00',
    description: 'SPECIAL fee for students as a decimal string; null when not given.',
  })
  priceStudents!: string | null;

  @ApiProperty({
    type: String,
    nullable: true,
    example: '20.00',
    description: 'SPECIAL fee for staff as a decimal string; null when not given.',
  })
  priceStaff!: string | null;

  @ApiProperty({ example: 'https://anny.co/b/book/bogenschiessen' })
  bookingUrl!: string;
}

export class SportsDataDto {
  @ApiProperty({ type: [SportsCardDto] }) cards!: SportsCardDto[];
  @ApiProperty({ type: [SportsOfferDto], description: 'Active entries, sorted by name.' })
  offers!: SportsOfferDto[];
}

export class SportsResponseDto {
  @ApiProperty({ type: SportsDataDto }) data!: SportsDataDto;
  @ApiProperty({ type: ResponseMetaDto }) meta!: ResponseMetaDto;
}
