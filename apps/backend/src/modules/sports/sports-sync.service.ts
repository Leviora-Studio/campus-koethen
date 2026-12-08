import { Injectable } from '@nestjs/common';
import { PrismaService } from '../../prisma/prisma.service';
import { SYNC_TRANSACTION } from '../../prisma/sync-transaction';
import { AnnyCatalog, AnnyClient, AnnySourceError } from './anny.client';
import {
  SportsCardRecord,
  SportsOfferRecord,
  SportsSourceEntry,
  classifyEntry,
} from './sports-mapping';

/**
 * Hochschulsport synchronisation (docs/sports.md §5).
 *
 * THE governing rule: an empty, invalid, incomplete or failed answer from anny
 * never changes the stored list. It is recorded as a run and nothing else.
 * Only a complete, successful run writes, and even then it never deletes: an
 * entry that is missing is marked inactive, so a fault at anny cannot empty
 * the list in the app.
 *
 * There are no logs (AGENTS.md §3). `SportsSyncRun` is the only diagnosis, and
 * it holds classified codes only — never upstream text.
 */

export type SportsSyncStatus = 'success' | 'failed' | 'empty' | 'partial';

export interface SportsSyncOutcome {
  status: SportsSyncStatus;
  recordsReceived: number;
  recordsUpserted: number;
  recordsDeactivated: number;
  errorCode: string | null;
}

function toEntries(catalog: AnnyCatalog): SportsSourceEntry[] {
  return catalog.resources.map((resource) => ({
    sourceResourceId: resource.id,
    slug: resource.slug,
    name: resource.name,
    bookingsEnabled: resource.bookingsEnabled,
    // The client guarantees an entry per resource; an absent one is a bug,
    // not "no services", so it is refused below rather than read as empty.
    services: catalog.services.get(resource.slug) ?? [],
  }));
}

@Injectable()
export class SportsSyncService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly client: AnnyClient,
  ) {}

  async sync(): Promise<SportsSyncOutcome> {
    const run = await this.prisma.sportsSyncRun.create({ data: { status: 'running' } });

    const finish = async (outcome: SportsSyncOutcome): Promise<SportsSyncOutcome> => {
      await this.prisma.sportsSyncRun.update({
        where: { id: run.id },
        data: {
          status: outcome.status,
          finishedAt: new Date(),
          recordsReceived: outcome.recordsReceived,
          recordsUpserted: outcome.recordsUpserted,
          recordsDeactivated: outcome.recordsDeactivated,
          errorCode: outcome.errorCode,
        },
      });
      return outcome;
    };

    const unchanged = (
      status: SportsSyncStatus,
      errorCode: string | null,
      recordsReceived = 0,
    ): Promise<SportsSyncOutcome> =>
      finish({ status, recordsReceived, recordsUpserted: 0, recordsDeactivated: 0, errorCode });

    let catalog: AnnyCatalog;
    try {
      catalog = await this.client.fetchCatalog();
    } catch (error) {
      if (error instanceof AnnySourceError) {
        // The first page never arrived: a failed run. Anything after it means
        // a listing that started but did not complete.
        return unchanged(error.phase === 'list' ? 'failed' : 'partial', error.message);
      }
      return unchanged('failed', 'unexpected');
    }

    if (catalog.resources.length === 0) return unchanged('empty', null);
    if (catalog.resources.some((resource) => !catalog.services.has(resource.slug))) {
      return unchanged('partial', 'missing_services', catalog.resources.length);
    }

    const offers: SportsOfferRecord[] = [];
    const cards: SportsCardRecord[] = [];
    try {
      for (const result of toEntries(catalog).map(classifyEntry)) {
        if (result.type === 'card') cards.push(result.card);
        else offers.push(result.offer);
      }
    } catch {
      // Recorded like every other failure; a run must never stay 'running'.
      return unchanged('failed', 'mapping', catalog.resources.length);
    }

    let deactivated: number;
    try {
      deactivated = await this.persist(offers, cards);
    } catch {
      return unchanged('failed', 'persistence', catalog.resources.length);
    }

    return finish({
      status: 'success',
      recordsReceived: catalog.resources.length,
      recordsUpserted: offers.length + cards.length,
      recordsDeactivated: deactivated,
      errorCode: null,
    });
  }

  /**
   * Writes one complete listing in a single transaction: upserts on the stable
   * anny id, then marks everything this listing no longer contains inactive.
   *
   * @returns the number of rows that became inactive.
   */
  private async persist(offers: SportsOfferRecord[], cards: SportsCardRecord[]): Promise<number> {
    const seenAt = new Date();

    return this.prisma.$transaction(
      async (tx) => {
        for (const offer of offers) {
          const data = {
            sourceSlug: offer.sourceSlug,
            name: offer.name,
            kind: offer.kind,
            site: offer.site,
            card: offer.card,
            audience: offer.audience,
            priceStudents: offer.priceStudents,
            priceStaff: offer.priceStaff,
            active: true,
            lastSeenAt: seenAt,
          };
          await tx.sportsOffer.upsert({
            where: { sourceResourceId: offer.sourceResourceId },
            create: { sourceResourceId: offer.sourceResourceId, ...data },
            update: data,
          });
        }

        for (const card of cards) {
          const data = {
            type: card.type,
            sourceSlug: card.sourceSlug,
            name: card.name,
            priceStudents: card.priceStudents,
            priceStaff: card.priceStaff,
            active: true,
            lastSeenAt: seenAt,
          };
          await tx.sportsCard.upsert({
            where: { sourceResourceId: card.sourceResourceId },
            create: { sourceResourceId: card.sourceResourceId, ...data },
            update: data,
          });
        }

        const goneOffers = await tx.sportsOffer.updateMany({
          where: {
            active: true,
            sourceResourceId: { notIn: offers.map((offer) => offer.sourceResourceId) },
          },
          data: { active: false },
        });
        const goneCards = await tx.sportsCard.updateMany({
          where: {
            active: true,
            sourceResourceId: { notIn: cards.map((card) => card.sourceResourceId) },
          },
          data: { active: false },
        });

        return goneOffers.count + goneCards.count;
      },
      // About 75 small upserts.
      SYNC_TRANSACTION,
    );
  }

  /** Most recent successful run, or null if there has never been one. */
  async lastSuccessfulSyncAt(): Promise<Date | null> {
    const run = await this.prisma.sportsSyncRun.findFirst({
      where: { status: 'success' },
      orderBy: { finishedAt: 'desc' },
      select: { finishedAt: true },
    });
    return run?.finishedAt ?? null;
  }
}
