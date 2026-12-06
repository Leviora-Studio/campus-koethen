-- CreateTable
CREATE TABLE "sports_offers" (
    "id" TEXT NOT NULL,
    "sourceResourceId" TEXT NOT NULL,
    "sourceSlug" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "kind" TEXT NOT NULL,
    "site" TEXT,
    "card" TEXT,
    "audience" TEXT NOT NULL DEFAULT 'all',
    "priceStudents" DECIMAL(8,2),
    "priceStaff" DECIMAL(8,2),
    "active" BOOLEAN NOT NULL DEFAULT true,
    "lastSeenAt" TIMESTAMP(3) NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "sports_offers_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "sports_cards" (
    "id" TEXT NOT NULL,
    "type" TEXT NOT NULL,
    "sourceResourceId" TEXT NOT NULL,
    "sourceSlug" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "priceStudents" DECIMAL(8,2),
    "priceStaff" DECIMAL(8,2),
    "active" BOOLEAN NOT NULL DEFAULT true,
    "lastSeenAt" TIMESTAMP(3) NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "sports_cards_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "sports_sync_runs" (
    "id" TEXT NOT NULL,
    "startedAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "finishedAt" TIMESTAMP(3),
    "status" TEXT NOT NULL,
    "recordsReceived" INTEGER NOT NULL DEFAULT 0,
    "recordsUpserted" INTEGER NOT NULL DEFAULT 0,
    "recordsDeactivated" INTEGER NOT NULL DEFAULT 0,
    "errorCode" TEXT,

    CONSTRAINT "sports_sync_runs_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "sports_offers_sourceResourceId_key" ON "sports_offers"("sourceResourceId");

-- CreateIndex
CREATE INDEX "sports_offers_active_name_idx" ON "sports_offers"("active", "name");

-- CreateIndex
CREATE UNIQUE INDEX "sports_cards_sourceResourceId_key" ON "sports_cards"("sourceResourceId");

-- CreateIndex
CREATE INDEX "sports_cards_active_type_idx" ON "sports_cards"("active", "type");

-- CreateIndex
CREATE INDEX "sports_sync_runs_status_startedAt_idx" ON "sports_sync_runs"("status", "startedAt");

-- CreateIndex
CREATE INDEX "sports_sync_runs_status_finishedAt_idx" ON "sports_sync_runs"("status", "finishedAt");

