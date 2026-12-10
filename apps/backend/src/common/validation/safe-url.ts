// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

// Control characters, C1 controls, line/paragraph separators and Unicode BiDi
// overrides (which allow visual URL spoofing in client UIs).
// eslint-disable-next-line no-control-regex
export const UNSAFE_URL_CHARS = /[\x00-\x1f\x7f-\x9f\u2028-\u202e\u2066-\u2069]/;

const MAX_URL_LENGTH = 2048;
export const SAFE_EMAIL = /^[a-zA-Z0-9.!#$'*+/^_`{|}~-]+@[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+$/;
export const SAFE_TEL = /^\+?[0-9][0-9\-(). ]*$/;
const ALLOWED_MAILTO_PARAMS = new Set(['subject', 'body', 'cc']);

/**
 * Returns `value` when it is a clean `https://` URL without embedded
 * credentials (`user:pass@host`), backslashes, whitespace padding or
 * control/BiDi characters; otherwise `null`.
 */
export function safeHttpsUrl(value: unknown): string | null {
  if (
    typeof value !== 'string' ||
    value.length === 0 ||
    value.length > MAX_URL_LENGTH ||
    value.trim() !== value ||
    UNSAFE_URL_CHARS.test(value)
  ) {
    return null;
  }
  if (!/^https:\/\//i.test(value)) {
    return null;
  }
  // Reject backslashes and empty/non-empty `@` userinfo in the authority before
  // WHATWG URL normalisation can silently rewrite them.
  const rest = value.slice('https://'.length);
  const authorityEnd = rest.search(/[/?#]/);
  const authority = authorityEnd === -1 ? rest : rest.slice(0, authorityEnd);
  if (authority.length === 0 || authority.includes('@') || authority.includes('\\')) {
    return null;
  }
  try {
    const parsed = new URL(value);
    if (
      parsed.protocol !== 'https:' ||
      parsed.hostname.length === 0 ||
      parsed.username.length > 0 ||
      parsed.password.length > 0
    ) {
      return null;
    }
    return value;
  } catch {
    return null;
  }
}

/**
 * Validates rich-text link targets (`https:`, `mailto:`, `tel:`).
 *
 * Refuses userinfo phishing URLs, MMI/USSD/DTMF dial codes, unsafe `mailto:`
 * parameters (such as `attach` or `bcc`), control characters and BiDi overrides.
 */
export function isSafeLinkUrl(value: unknown): value is string {
  if (
    typeof value !== 'string' ||
    value.length === 0 ||
    value.length > MAX_URL_LENGTH ||
    value.trim() !== value ||
    UNSAFE_URL_CHARS.test(value)
  ) {
    return false;
  }
  if (/^https:/i.test(value)) {
    return safeHttpsUrl(value) !== null;
  }
  if (/^mailto:/i.test(value)) {
    try {
      const parsed = new URL(value);
      if (
        parsed.protocol !== 'mailto:' ||
        parsed.hostname.length > 0 ||
        parsed.username.length > 0 ||
        parsed.password.length > 0 ||
        parsed.hash.length > 0 ||
        parsed.pathname.includes('%')
      ) {
        return false;
      }
      const recipient = parsed.pathname;
      if (!SAFE_EMAIL.test(recipient) || UNSAFE_URL_CHARS.test(recipient)) {
        return false;
      }
      for (const [key, paramValue] of parsed.searchParams.entries()) {
        if (!ALLOWED_MAILTO_PARAMS.has(key.toLowerCase()) || UNSAFE_URL_CHARS.test(paramValue)) {
          return false;
        }
      }
      return true;
    } catch {
      return false;
    }
  }
  if (/^tel:/i.test(value)) {
    try {
      const parsed = new URL(value);
      if (
        parsed.protocol !== 'tel:' ||
        parsed.hostname.length > 0 ||
        parsed.username.length > 0 ||
        parsed.password.length > 0 ||
        parsed.search.length > 0 ||
        parsed.hash.length > 0
      ) {
        return false;
      }
      return SAFE_TEL.test(parsed.pathname);
    } catch {
      return false;
    }
  }
  return false;
}
