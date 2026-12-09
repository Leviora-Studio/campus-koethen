# Campi Anhalt — Strapi 5 CMS image
#
# Build context is the REPOSITORY ROOT (pnpm workspace):
#   docker build -f apps/cms/Dockerfile -t campus-app-cms:local .
#
# Contains the pre-built admin UI, listens on 0.0.0.0:1337 and exposes
# Strapi's /_health. Published only for linux/amd64. Runs as non-root.
#
# Base image: Debian slim rather than Alpine. Strapi's image pipeline (sharp)
# ships prebuilt glibc binaries; on musl it tries to compile from source and
# fails. Slim keeps the toolchain out of the runtime layer anyway.

# Base images are pinned by the digest of their multi-platform index, not only
# by tag: a tag can be re-pushed, a digest cannot. To move to a new Node patch,
# change tag and digest together; the digest is the index digest
# (`docker buildx imagetools inspect node:<tag>` → "Digest").

# ---------------------------------------------------------------------------
# Stage 1 — install workspace dependencies
# ---------------------------------------------------------------------------
FROM node:26.14.0-bookworm-slim@sha256:c54438ba7af5c051f986abcbd084d07111a0c442343f3c27941806a4dddcb57c AS deps

# pnpm by version AND by content. The version names it; the hash says which
# bytes that is, as the digest does for the base image. To move to another
# pnpm, change both together with `packageManager` in package.json; the hash
# is what `npm view pnpm@<version> dist.integrity` prints.
ARG PNPM_VERSION=11.29.0
ARG PNPM_INTEGRITY=sha512-2RP5s3zV/meABS6Al3Ttq7e9z2mm5tm4/Ts4vAUvqKfYkbbCAaOPtQSgf/zi5ejCYu9U+49X22LyLTU6MLyKlg==
RUN cd /tmp \
 && npm pack --silent "pnpm@${PNPM_VERSION}" > /dev/null \
 && node -e "const [file, want] = process.argv.slice(1); const got = 'sha512-' + require('node:crypto').createHash('sha512').update(require('node:fs').readFileSync(file)).digest('base64'); if (got !== want) { console.error('pnpm tarball does not match its pinned integrity'); process.exit(1); }" "pnpm-${PNPM_VERSION}.tgz" "${PNPM_INTEGRITY}" \
 && npm install --global --no-audit --no-fund "./pnpm-${PNPM_VERSION}.tgz" \
 && rm "pnpm-${PNPM_VERSION}.tgz"
WORKDIR /repo

# Only the manifests, so a source-only change does not bust the install cache.
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./
COPY .node-version ./
COPY scripts/check-node-version.mjs scripts/
# All patches are part of the locked dependency graph, including future additions.
COPY patches/ patches/
COPY apps/cms/package.json apps/cms/
COPY apps/backend/package.json apps/backend/
COPY packages/openapi/package.json packages/openapi/
COPY packages/campus-map/package.json packages/campus-map/

RUN pnpm install --frozen-lockfile --filter @campus/cms...

# ---------------------------------------------------------------------------
# Stage 2 — build the admin panel
# ---------------------------------------------------------------------------
FROM deps AS build

COPY apps/cms apps/cms
# The room sync imports @campus/map, and `strapi build` type-checks scripts/ —
# so the package content (not just its manifest) has to be present. It is a
# devDependency, so `pnpm deploy --prod` below keeps it out of the runtime image.
COPY packages/campus-map packages/campus-map

# `strapi build` compiles the admin UI. It reads configuration but needs no
# database and no real secret.
#
# The placeholders are passed INLINE to this one command rather than via ENV:
# that keeps them out of the image metadata entirely and avoids teaching anyone
# that secrets belong in a Dockerfile. Real values arrive from the environment
# at run time.
RUN NODE_ENV=production STRAPI_TELEMETRY_DISABLED=true \
    APP_KEYS=build-only-placeholder-1,build-only-placeholder-2 \
    API_TOKEN_SALT=build-only-placeholder \
    ADMIN_JWT_SECRET=build-only-placeholder \
    TRANSFER_TOKEN_SALT=build-only-placeholder \
    ENCRYPTION_KEY=build-only-placeholder \
    pnpm --filter @campus/cms run build
# NOTE: the package script, not `exec strapi build` directly — the script also
# runs scripts/inject-prism-shim.mjs, without which the admin serves a blank page.

# `pnpm deploy` resolves workspace links into a self-contained directory with
# production dependencies only.
RUN pnpm --filter @campus/cms deploy --prod --legacy /opt/deploy

# ---------------------------------------------------------------------------
# Stage 3 — runtime
# ---------------------------------------------------------------------------
FROM node:26.14.0-bookworm-slim@sha256:c54438ba7af5c051f986abcbd084d07111a0c442343f3c27941806a4dddcb57c AS runtime

# tini gives correct signal handling so Strapi shuts down cleanly.
# Apply available security fixes to packages inherited from the pinned Node image.
RUN apt-get update \
 && apt-get upgrade -y --no-install-recommends \
 && apt-get install -y --no-install-recommends tini \
 && apt-get install -y --no-install-recommends --only-upgrade perl-base \
 && rm -rf /var/lib/apt/lists/*

# Remove npm, npx and corepack from the RUNTIME image.
#
# Nothing here runs them: the container starts with `node dist/...` (or Strapi's
# JS entry) and any local CLI is a plain node script. npm ships its own bundled
# dependency tree, which is where every HIGH/CRITICAL finding in the first Trivy
# scan came from (tar, sigstore, picomatch, brace-expansion) — none of them our
# code, none of them reachable, all of them real scanner noise we cannot patch
# from our lockfile. Deleting the package manager removes the whole class and
# shrinks the image.
RUN rm -rf /usr/local/lib/node_modules/npm \
           /usr/local/lib/node_modules/corepack \
           /usr/local/bin/npm /usr/local/bin/npx /usr/local/bin/corepack \
           /opt/yarn-* /usr/local/bin/yarn /usr/local/bin/yarnpkg

ENV NODE_ENV=production \
    HOST=0.0.0.0 \
    PORT=1337

WORKDIR /opt/app

# The node:* images already ship an unprivileged `node` user (uid 1000).
#
# Code, dependencies and the admin bundle are copied ROOT-owned (world-readable,
# not writable by `node`): the running process must not be able to rewrite its
# own code. Only the directories Strapi really writes at runtime are handed to
# `node` below.
COPY --from=build /opt/deploy ./

# `pnpm deploy` packs the package the way `npm pack` would, so it skips
# git-ignored paths — which is exactly where `strapi build` puts its output.
# The compiled server (dist/, including the admin bundle in dist/build) and the
# Vite client entry (.strapi/client) are therefore copied explicitly. Without
# these the container would have no admin UI and would try to rebuild at
# startup.
COPY --from=build /repo/apps/cms/dist ./dist
COPY --from=build /repo/apps/cms/.strapi ./.strapi

# The ONLY runtime-writable paths inside /opt/app:
#
#  - public/uploads: media uploads, on a persistent volume. The directory must
#    exist and be owned by the runtime user before the volume is mounted over
#    it. The rest of public/ (robots.txt) stays root-owned.
#  - .tmp: Strapi's scratch directory when it boots programmatically — which is
#    exactly how `rooms-sync` starts it. Without it the documented production
#    command dies with EACCES.
#
# Everything else Strapi writes at runtime goes outside /opt/app: upload
# processing uses os.tmpdir() (/tmp) and the update notifier keeps its state in
# the `node` user's home. database/migrations ships with the image, so Strapi's
# ensureDir on it does not need to create anything.
RUN mkdir -p /opt/app/public/uploads /opt/app/.tmp \
 && chown -R node:node /opt/app/public/uploads /opt/app/.tmp

# Room-sync runtime contract.
#
# `node dist/scripts/rooms-sync.js --dry-run` is the documented production
# command, so the image has to be able to run it. Two things went wrong before
# and are therefore asserted here rather than trusted:
#
#  1. @campus/map sat in devDependencies, so `pnpm deploy --prod` dropped it and
#     the sync would have died with MODULE_NOT_FOUND on the target host.
#  2. The compiled script reaches the package through require(), which also
#     needs the catalogue and the SVG to be part of the deployed files — a
#     manifest-only copy resolves but cannot load.
#
# Asserting it in the image build means a broken runtime contract fails here,
# before publishing, instead of on the server.
#
# What is asserted is that the catalogue LOADS and VALIDATES, not how large it
# happens to be. An exact room count once stood here and made every catalogue
# change — a new room, a new floor — fail the image build for a reason that had
# nothing to do with the packaging this check is about. How many rooms there
# are is the catalogue's business, and the package's own tests own that number.
USER node

# Run the room-sync runtime contract check as the unprivileged runtime user.
RUN test -f dist/scripts/rooms-sync.js \
 && node -e "const m=require('@campus/map');const{catalog,problems}=m.loadCanonical();if(problems.length)throw new Error('catalogue invalid: '+problems.join('; '));if(!catalog.rooms.length)throw new Error('catalogue loaded but carries no rooms — the deployed copy is manifest-only');console.log('rooms-sync runtime contract ok: '+catalog.rooms.length+' rooms, mapVersion '+catalog.mapVersion)"

EXPOSE 1337

VOLUME ["/opt/app/public/uploads"]

HEALTHCHECK --interval=30s --timeout=10s --start-period=90s --retries=5 \
  CMD node -e "fetch('http://127.0.0.1:'+(process.env.PORT||1337)+'/_health').then(r=>process.exit(r.status<400?0:1)).catch(()=>process.exit(1))"

ENTRYPOINT ["/usr/bin/tini", "--"]

# Invoke the package's real JS entry directly. `node_modules/.bin/strapi` is a
# shell wrapper, so `node node_modules/.bin/strapi` fails with a SyntaxError.
CMD ["node", "node_modules/@strapi/strapi/bin/strapi.js", "start"]
