const MAX_DECODE_PASSES = 5;
const UNSAFE_REDIRECT_CHARS = /[\\\u0000-\u001f\u007f-\u009f]/;

function isSafeLocalTarget(raw: string): boolean {
  if (/\s/.test(raw)) return false;
  let current = raw;
  for (let pass = 0; pass <= MAX_DECODE_PASSES; pass += 1) {
    const pathPart = current.split(/[?#]/, 1)[0] ?? '';
    if (
      !pathPart.startsWith('/') ||
      pathPart.startsWith('//') ||
      /\s/.test(pathPart) ||
      UNSAFE_REDIRECT_CHARS.test(current) ||
      pathPart.includes('://')
    ) {
      return false;
    }
    try {
      if (new URL(current, 'https://cms.invalid').origin !== 'https://cms.invalid') {
        return false;
      }
    } catch {
      return false;
    }
    let next: string;
    try {
      next = decodeURIComponent(current);
    } catch {
      return false;
    }
    if (next === current) {
      return true;
    }
    current = next;
  }
  return false;
}

/** Validate the login redirect before Strapi decodes it a second time. */
export function safeAdminLoginSearch(search: string): string {
  const params = new URLSearchParams(search);
  const targets = params.getAll('redirectTo');
  if (targets.length === 0) return search;
  // React Router 6 must only receive a single local absolute path here.
  // Reject duplicate parameters and multi-encoded/backslash/control payloads.
  if (targets.length === 1 && isSafeLocalTarget(targets[0]!)) {
    return search;
  }
  params.delete('redirectTo');
  const remaining = params.toString();
  return remaining ? `?${remaining}` : '';
}
