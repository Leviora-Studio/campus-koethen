import type { Core } from '@strapi/strapi';

const config = ({ env }: Core.Config.Shared.ConfigParams): Core.Config.Admin => ({
  auth: {
    secret: env('ADMIN_JWT_SECRET')!,
  },
  apiToken: {
    salt: env('API_TOKEN_SALT')!,
  },
  transfer: {
    token: {
      salt: env('TRANSFER_TOKEN_SALT')!,
    },
  },
  secrets: {
    encryptionKey: env('ENCRYPTION_KEY')!,
  },
  // Strapi AI sends content to a provider outside this deployment (AGENTS.md
  // §3), and its upload dialog puts several files into one request, which the
  // per-request body limit in config/middlewares.ts would refuse. Strapi's
  // default is on; a license alone would switch it on.
  ai: {
    enabled: false,
  },
  flags: {
    // The survey reports answers to Strapi's analytics service (AGENTS.md §3).
    nps: env.bool('FLAG_NPS', false),
    promoteEE: env.bool('FLAG_PROMOTE_EE', true),
    docLinks: env.bool('FLAG_DOC_LINKS', true),
  },
});

export default config;
