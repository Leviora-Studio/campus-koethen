-- Covering indexes for engagement GROUP BY / distinct-emoji checks and
-- synthetic-row source probes so read/write bursts avoid table heap scans.
CREATE INDEX "public_calendars_source_idx" ON "public_calendars"("source");
CREATE INDEX "post_reactions_postSlug_emoji_idx" ON "post_reactions"("postSlug", "emoji");
CREATE INDEX "post_poll_votes_postSlug_pollKey_optionKey_idx" ON "post_poll_votes"("postSlug", "pollKey", "optionKey");
