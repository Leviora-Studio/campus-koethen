const MAX_DECODE_PASSES = 5;
// Reject backslashes, ASCII/C1 control chars, and Unicode whitespace/BiDi.
// eslint-disable-next-line no-control-regex
const UNSAFE_REDIRECT_CHARS =
  /[\\\u0000-\u0020\u007f-\u009f\u00a0\ufeff\u2028-\u202e\u2066-\u2069]/;

function isSafeLocalTarget(raw: string): boolean {
  if (/\s/.test(raw)) return false;
  let current = raw;
  for (let pass = 0; pass <= MAX_DECODE_PASSES; pass += 1) {
    const pathPart = current.split(/[?#]/, 1)[0] ?? '';
    if (
      !pathPart.startsWith('/') ||
      pathPart.startsWith('//') ||
      pathPart.includes('//') ||
      /\s/.test(pathPart) ||
      UNSAFE_REDIRECT_CHARS.test(current) ||
      pathPart.includes('://')
    ) {
      return false;
    }
    const segments = pathPart.split('/');
    if (segments.some((segment) => segment === '.' || segment === '..')) {
      return false;
    }
    try {
      const resolved = new URL(current, 'https://cms.invalid');
      if (resolved.origin !== 'https://cms.invalid') {
        return false;
      }
      const lowerPath = resolved.pathname.toLowerCase();
      if (lowerPath === '/uploads' || lowerPath.startsWith('/uploads/')) {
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
  // Reject duplicate parameters (HTTP Parameter Pollution) and multi-encoded,
  // traversal, upload-origin, backslash, or control/BiDi payloads.
  if (targets.length === 1 && isSafeLocalTarget(targets[0]!)) {
    return search;
  }

  params.delete('redirectTo');
  const remaining = params.toString();
  return remaining ? `?${remaining}` : '';
}
