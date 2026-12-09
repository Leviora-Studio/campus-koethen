import { z } from 'zod';

/**
 * The parts of anny's public Customer API (JSON:API) this project reads.
 *
 * Only the fields listed in docs/sports.md §3 survive validation: everything
 * else — descriptions, e-mail addresses, images, coordinates — is dropped
 * here and never reaches the database.
 */

/** Largest page anny serves, and the size every list request asks for. */
export const ANNY_PAGE_SIZE = 50;

/**
 * Upper bound on the pages one run will walk. 73 entries fill two pages
 * today; a listing claiming hundreds of pages is not a real one.
 */
export const ANNY_MAX_PAGES = 20;

/** Upper bound on the services of a single entry. Real entries have one or two. */
export const ANNY_MAX_SERVICES_PER_RESOURCE = 50;

/**
 * A slug becomes a path segment of the services URL and of the booking link,
 * so it has to be a plain slug — nothing that could leave the segment.
 */
export const annySlugSchema = z.string().regex(/^[a-z0-9][a-z0-9-]{0,199}$/i, 'must be a slug');

const annyIdSchema = z.union([
  z.string().regex(/^[A-Za-z0-9-]{1,64}$/),
  z.number().int().nonnegative().transform(String),
]);

/** Names are kept verbatim apart from surrounding whitespace. */
const annyNameSchema = z.string().trim().min(1).max(300);

const resourceSchema = z
  .object({
    id: annyIdSchema,
    attributes: z.object({
      slug: annySlugSchema,
      name: annyNameSchema,
      bookings_enabled: z.boolean(),
    }),
  })
  .transform((resource) => ({
    id: resource.id,
    slug: resource.attributes.slug,
    name: resource.attributes.name,
    bookingsEnabled: resource.attributes.bookings_enabled,
  }));

export type AnnyResource = z.output<typeof resourceSchema>;

export const resourcePageSchema = z.object({
  data: z.array(resourceSchema).max(ANNY_PAGE_SIZE),
  meta: z.object({
    page: z.object({
      'current-page': z.number().int().min(1),
      'last-page': z.number().int().min(1).max(ANNY_MAX_PAGES),
      /**
       * Required: it is the only proof that no entry went missing between
       * two page requests.
       */
      total: z.number().int().min(0),
    }),
  }),
});

export type AnnyResourcePage = z.output<typeof resourcePageSchema>;

const serviceSchema = z
  .object({
    attributes: z.object({
      name: annyNameSchema,
      /** Euro amount as anny publishes it, e.g. `10` for 10 €. */
      price: z.number().finite().min(0).max(100_000),
    }),
  })
  .transform((service) => ({ name: service.attributes.name, price: service.attributes.price }));

export type AnnyService = z.output<typeof serviceSchema>;

export const servicesResponseSchema = z.object({
  data: z.array(serviceSchema).max(ANNY_MAX_SERVICES_PER_RESOURCE),
});
