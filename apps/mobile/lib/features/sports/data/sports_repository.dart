// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/cache/cache_keys.dart';
import '../../../core/cache/cache_providers.dart';
import '../../../core/cache/content_cache.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/cached_endpoint.dart';
import '../../../core/network/loaded.dart';
import '../../../core/network/network_providers.dart';
import 'sports_models.dart';

/// Reads the sports course list from the Campus API, with the offline cache.
///
/// Always the whole list: the screen orders and filters by site itself, so
/// one cached document serves every filter.
class SportsRepository {
  SportsRepository({required ApiClient client, required ContentCache cache})
    : _endpoint = CachedEndpoint(client: client, cache: cache);

  final CachedEndpoint _endpoint;

  Future<Loaded<SportsCatalog>> fetchCatalog({required String locale}) {
    return _endpoint.load<SportsCatalog>(
      path: '/sports',
      cacheKey: CacheKeys.sports(locale),
      locale: locale,
      parse: SportsCatalog.fromJson,
    );
  }
}

final Provider<SportsRepository> sportsRepositoryProvider =
    Provider<SportsRepository>(
      (Ref ref) => SportsRepository(
        client: ref.watch(apiClientProvider),
        cache: ref.watch(contentCacheProvider),
      ),
    );
