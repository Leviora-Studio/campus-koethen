// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

const LOOPBACK_HOSTS = new Set(['localhost', '127.0.0.1', '::1', '[::1]']);

function isPublicDeploymentUrl(rawUrl: string | undefined): boolean {
  const trimmed = (rawUrl ?? '').trim();
  if (trimmed.length === 0) {
    return false;
  }
  try {
    const parsed = new URL(trimmed);
    return !LOOPBACK_HOSTS.has(parsed.hostname.toLowerCase());
  } catch {
    // An unparseable non-empty PUBLIC_URL is treated defensively as public.
    return true;
  }
}

/**
 * Guards `SEED_DEMO_CONTENT=true` against accidental activation on a live
 * production CMS deployment, where `seedDemoContent()` would overwrite and
 * publish real editorial records with demo placeholders.
 */
export function shouldRunDemoSeed(env: NodeJS.ProcessEnv): boolean {
  if (env.SEED_DEMO_CONTENT !== 'true') {
    return false;
  }
  if (env.NODE_ENV === 'production' && isPublicDeploymentUrl(env.PUBLIC_URL)) {
    throw new Error(
      'Refusing to run SEED_DEMO_CONTENT=true on a production deployment with a non-loopback PUBLIC_URL.',
    );
  }
  return true;
}
