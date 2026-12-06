import { Inject, Injectable } from '@nestjs/common';
import { CampusSite, isCampusSite } from '../../common/site/campus-site';
import { ENV } from '../../config/app-config.module';
import { Env } from '../../config/env.schema';
import type { Prisma } from '../../generated/prisma/client';
import { PrismaService } from '../../prisma/prisma.service';
import { SportsSyncService } from './sports-sync.service';
import { SportsCardDto, SportsDataDto, SportsOfferDto } from './sports.types';

/** Read model of GET /v1/sports. Only active rows, nothing the API must not expose. */

const CARD_ORDER: Record<SportsCardDto['type'], number> = { gym: 0, flex: 1, special: 2 };

function money(value: Prisma.Decimal | null): string | null {
  return value === null ? null : value.toFixed(2);
}

function oneOf<T extends string>(value: string | null, allowed: readonly T[]): T | null {
  return value !== null && (allowed as readonly string[]).includes(value) ? (value as T) : null;
}

export interface SportsListResult {
  data: SportsDataDto;
  lastSuccessfulSyncAt: Date | null;
  dataStale: boolean;
}

@Injectable()
export class SportsService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly sync: SportsSyncService,
    @Inject(ENV) private readonly env: Env,
  ) {}

  /** The booking page on anny. The slug was validated as a plain slug on import. */
  private bookingUrl(slug: string): string {
    return `${this.env.SPORTS_BOOKING_BASE_URL.replace(/\/+$/, '')}/${encodeURIComponent(slug)}`;
  }

  async list(site?: CampusSite): Promise<SportsListResult> {
    const [cards, offers, lastSuccessfulSyncAt] = await Promise.all([
      this.prisma.sportsCard.findMany({
        where: { active: true },
        orderBy: [{ name: 'asc' }, { id: 'asc' }],
      }),
      this.prisma.sportsOffer.findMany({
        where: { active: true, ...(site ? { site } : {}) },
        orderBy: [{ name: 'asc' }, { id: 'asc' }],
      }),
      this.sync.lastSuccessfulSyncAt(),
    ]);

    const cardDtos = cards
      .flatMap((card): SportsCardDto[] => {
        const type = oneOf(card.type, ['gym', 'flex', 'special'] as const);
        return type
          ? [
              {
                type,
                name: card.name,
                priceStudents: money(card.priceStudents),
                priceStaff: money(card.priceStaff),
                bookingUrl: this.bookingUrl(card.sourceSlug),
              },
            ]
          : [];
      })
      .sort((a, b) => CARD_ORDER[a.type] - CARD_ORDER[b.type]);

    const offerDtos = offers.flatMap((offer): SportsOfferDto[] => {
      const kind = oneOf(offer.kind, ['course', 'action', 'info'] as const);
      if (!kind) return [];
      return [
        {
          id: offer.id,
          name: offer.name,
          kind,
          site: isCampusSite(offer.site) ? offer.site : null,
          card: oneOf(offer.card, ['flex', 'gym', 'special', 'none'] as const),
          audience: offer.audience === 'staff' ? 'staff' : 'all',
          priceStudents: money(offer.priceStudents),
          priceStaff: money(offer.priceStaff),
          bookingUrl: this.bookingUrl(offer.sourceSlug),
        },
      ];
    });

    return {
      data: { cards: cardDtos, offers: offerDtos },
      lastSuccessfulSyncAt,
      dataStale: this.isStale(lastSuccessfulSyncAt),
    };
  }

  private isStale(lastSuccessfulSyncAt: Date | null): boolean {
    if (!lastSuccessfulSyncAt) return true;
    return (
      (Date.now() - lastSuccessfulSyncAt.getTime()) / 60_000 > this.env.SPORTS_STALE_AFTER_MINUTES
    );
  }
}
