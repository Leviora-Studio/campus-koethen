// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import { isSafeLinkUrl, safeHttpsUrl } from './safe-url';

describe('safeHttpsUrl', () => {
  it('accepts clean https URLs', () => {
    expect(safeHttpsUrl('https://example.org')).toBe('https://example.org');
    expect(safeHttpsUrl('https://example.org/path?a=1#frag')).toBe(
      'https://example.org/path?a=1#frag',
    );
  });

  it('rejects non-https schemes, userinfo phishing, control chars and BiDi overrides', () => {
    expect(safeHttpsUrl('http://example.org')).toBeNull();
    expect(safeHttpsUrl('javascript:alert(1)')).toBeNull();
    expect(safeHttpsUrl('https://moodle.hs-anhalt.de@evil.example/login')).toBeNull();
    expect(safeHttpsUrl('https://user:pass@evil.example/')).toBeNull();
    expect(safeHttpsUrl('https://example.org/\r\nfoo')).toBeNull();
    expect(safeHttpsUrl('https://example.org/\u202Egpj.exe')).toBeNull();
    expect(safeHttpsUrl('https://example.org/\u2066spoof')).toBeNull();
    expect(safeHttpsUrl('https://')).toBeNull();
    expect(safeHttpsUrl('https:evil.example')).toBeNull();
    expect(safeHttpsUrl('https:/evil.example')).toBeNull();
    expect(safeHttpsUrl('https:\\\\evil.example')).toBeNull();
    expect(safeHttpsUrl('https://@evil.example/')).toBeNull();
    expect(safeHttpsUrl('https://:@evil.example/')).toBeNull();
    expect(safeHttpsUrl('https://trusted.example\\@evil.example/')).toBeNull();
    expect(safeHttpsUrl(' https://example.org ')).toBeNull();
    expect(safeHttpsUrl(`https://example.org/${'a'.repeat(3000)}`)).toBeNull();
    expect(safeHttpsUrl('')).toBeNull();
    expect(safeHttpsUrl(null)).toBeNull();
  });
});

describe('isSafeLinkUrl', () => {
  it('accepts clean https, mailto and tel links', () => {
    expect(isSafeLinkUrl('https://example.org/docs')).toBe(true);
    expect(isSafeLinkUrl('mailto:info@example.org')).toBe(true);
    expect(isSafeLinkUrl('mailto:info@example.org?subject=Hallo')).toBe(true);
    expect(isSafeLinkUrl('tel:+493496670')).toBe(true);
    expect(isSafeLinkUrl('tel:+49 (3496) 67-0')).toBe(true);
  });

  it('rejects userinfo phishing, MMI/DTMF tel codes, unsafe mailto params and BiDi chars', () => {
    expect(isSafeLinkUrl('https://moodle.hs-anhalt.de@evil.example/')).toBe(false);
    expect(isSafeLinkUrl('https://example.org/\u202Efoo')).toBe(false);
    expect(isSafeLinkUrl('tel:*#06#')).toBe(false);
    expect(isSafeLinkUrl('tel:*21*0123456#')).toBe(false);
    expect(isSafeLinkUrl('tel:+49123,1234#')).toBe(false);
    expect(isSafeLinkUrl('tel://evil.example/123')).toBe(false);
    expect(isSafeLinkUrl('tel:')).toBe(false);
    expect(isSafeLinkUrl('mailto:')).toBe(false);
    expect(isSafeLinkUrl('mailto:info@example.org?attach=/etc/passwd')).toBe(false);
    expect(isSafeLinkUrl('mailto:info@example.org?bcc=spy@evil.example')).toBe(false);
    expect(isSafeLinkUrl('mailto:info@example.org\r\nBcc:x@y.de')).toBe(false);
    expect(isSafeLinkUrl(' mailto:info@example.org ')).toBe(false);
    expect(isSafeLinkUrl(' tel:+493496670 ')).toBe(false);
    expect(isSafeLinkUrl(`mailto:info@example.org?body=${'a'.repeat(3000)}`)).toBe(false);
    expect(isSafeLinkUrl(`tel:+${'4'.repeat(3000)}`)).toBe(false);
    expect(isSafeLinkUrl('mailto:info@example.org,victim@evil.example')).toBe(false);
    expect(isSafeLinkUrl('mailto:info@example.org;victim@evil.example')).toBe(false);
    expect(isSafeLinkUrl('mailto:info%2Cvictim@evil.example')).toBe(false);
    expect(isSafeLinkUrl('mailto:info@example.org%3fattach=/etc/passwd')).toBe(false);
    expect(isSafeLinkUrl('mailto:info@example.org%26bcc=spy@evil.example')).toBe(false);
    expect(isSafeLinkUrl('mailto:<info@example.org>')).toBe(false);
  });
});
