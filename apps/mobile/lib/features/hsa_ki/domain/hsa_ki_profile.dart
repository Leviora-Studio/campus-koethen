// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// Exact network boundary for the Hochschule Anhalt KI agent (HAWKI,
/// branded "HSA-GPT"), confirmed 2026-10-04 against the real, currently
/// deployed instance.
///
/// `ki.hs-anhalt.de` is HSA's own stated successor to `gpt.hs-anhalt.de`
/// (which HSA has announced it will retire end of May 2026); only the new
/// host is pinned here, matching AGENTS.md's "exakte Origin" requirement —
/// there is no fallback to the old host.
class HsaKiProfile {
  const HsaKiProfile();

  static const String host = 'ki.hs-anhalt.de';

  static final Uri server = Uri.parse('https://$host');

  Uri get loginPageUri => server.resolve('/login');
  Uri get loginUri => server.resolve('/req/login');
  // Only read after login, as the source of the CSRF token Laravel
  // regenerates on sign-in and of the model list HAWKI 2.4 embeds there
  // (allowed by AGENTS.md §2).
  Uri get profilePageUri => server.resolve('/profile');
  Uri get createTokenUri => server.resolve('/req/profile/create-token');
  Uri get revokeTokenUri => server.resolve('/req/profile/revoke-token');
  Uri get logoutUri => server.resolve('/logout');
  // `ai-req` is registered without the later JSON:API `/hawki/v1` prefix.
  // The published 2.4 `routes/api.php` registers it directly in Laravel's
  // `/api` group. The model URI serves a newer compatible server; HSA's 2.4
  // answers 404 there, and the model list kept from `/profile` is used.
  Uri get aiRequestUri => server.resolve('/api/ai-req');
  Uri get aiModelsUri => server.resolve('/api/hawki/v1/ai-models');

  bool allows(Uri uri) =>
      uri.scheme.toLowerCase() == 'https' &&
      uri.host.toLowerCase() == host &&
      uri.port == 443 &&
      uri.userInfo.isEmpty;
}
