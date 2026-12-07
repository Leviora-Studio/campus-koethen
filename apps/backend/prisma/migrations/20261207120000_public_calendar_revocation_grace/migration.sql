-- Start of a run of refused downloads (403/404/410); NULL while the feed works.
ALTER TABLE "public_calendars" ADD COLUMN "revocationSuspectedAt" TIMESTAMP(3);
