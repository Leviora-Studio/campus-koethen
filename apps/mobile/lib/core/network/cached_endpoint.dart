// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import '../cache/cache_keys.dart';
import '../cache/content_cache.dart';
import 'api_client.dart';
import 'api_failure.dart';
import 'api_meta.dart';
import 'json.dart';
import 'loaded.dart';

/// Fetches an endpoint and keeps its raw envelope in the content cache.
///
/// The cache stores the untouched `{ data, meta }` envelope, so a cached read
/// goes through exactly the same parser as a live read. Cache access is
/// wrapped in [SafeContentCache] by construction, therefore a broken cache
/// degrades this call to a plain network fetch instead of failing.
class CachedEndpoint {
  const CachedEndpoint({required this.client, required this.cache});

  final ApiClient client;
  final ContentCache cache;
  static final Expando<_CacheRequestOrder> _cacheOrders =
      Expando<_CacheRequestOrder>();

  Future<Loaded<T>> load<T>({
    required String path,
    required String cacheKey,
    required T Function(Object? data) parse,
    Map<String, Object?> query = const <String, Object?>{},
    String? locale,

    /// Whether a network failure may read the document stored at [cacheKey].
    bool allowCacheFallback = true,

    /// Whether a successful network response may replace [cacheKey].
    ///
    /// This is intentionally independent from [allowCacheFallback]: callers
    /// such as paginated feeds can disable both for every page after page one.
    bool writeToCache = true,
    Duration? freshFor,

    /// The keys holding the same resource in the other locales
    /// ([CacheKeys.inEveryLocale]). A resource the API says is gone is gone
    /// in every language; its copy in each of them goes with [cacheKey].
    Iterable<String> sameResourceCacheKeys = const <String>[],
  }) async {
    final order = _cacheOrders[cache] ??= _CacheRequestOrder();
    final int revision = ++order.revision;
    final slots = <String, _CacheKeyOrder>{
      for (final String key in <String>{cacheKey, ...sameResourceCacheKeys})
        key: order.retain(key),
    };
    final _CacheKeyOrder primary = slots[cacheKey]!;
    try {
      if (freshFor != null) {
        final Loaded<T>? cached = await primary.serialize(
          () => _readCache(cacheKey, parse, fromCache: false),
        );
        primary.checkWithdrawal(revision);
        final DateTime? cachedAt = cached?.cachedAt;
        if (cached != null &&
            cachedAt != null &&
            DateTime.now().difference(cachedAt) < freshFor) {
          return cached;
        }
      }

      final ApiResponse<Object?> response;
      final T value;
      try {
        response = await client.get<Object?>(
          path,
          parse: (Object? data) => data,
          query: query,
          locale: locale,
        );
        value = _parseChecked(parse, response.data);
      } catch (error) {
        if (error is ApiFailure && _isGone(error)) {
          // A confirmed removal applies to every locale. Record it before
          // waiting for writes already handed off to the cache.
          await Future.wait<void>([
            for (final entry in slots.entries)
              entry.value.withdraw(
                revision,
                error,
                () => _deleteCache(entry.key),
              ),
          ]);
          rethrow;
        }
        primary.checkWithdrawal(revision);
        if (!allowCacheFallback) rethrow;
        final Loaded<T>? cached = await primary.serialize(
          () => _readCache(cacheKey, parse),
        );
        primary.checkWithdrawal(revision);
        if (cached != null) return cached;
        rethrow;
      }

      primary.checkWithdrawal(revision);
      // Storing is best effort and happens *after* the value was parsed, so a
      // failing cache can never turn a good network response into an error.
      if (writeToCache) {
        await primary.store(revision, () => _writeCache(cacheKey, response));
      }
      primary.checkWithdrawal(revision);
      return Loaded<T>(value: value, meta: response.meta);
    } finally {
      for (final String key in slots.keys) {
        order.release(key);
      }
    }
  }

  /// Parses [data] and refuses a list that did not come from a JSON array.
  ///
  /// Every list endpoint of the contract delivers `data` as an array — an
  /// empty one when there is nothing to show. The tolerant per-field readers
  /// turn anything else (`null`, an object, a missing key) into an empty list
  /// as well, and that "list" used to be cached over the last good canteen
  /// list, feed, contact list or room catalogue (G-03). Throwing here — before
  /// anything is written — sends a live response down the cache fallback and
  /// keeps a broken cached envelope from being served as "nothing there".
  static T _parseChecked<T>(T Function(Object? data) parse, Object? data) {
    final T value = parse(data);
    if (value is List && data is! List) {
      throw const FormatException('List payload is not a JSON array');
    }
    return value;
  }

  /// A 404 with a resource-specific code (`CONTACT_AREA_NOT_FOUND`, …). The
  /// generic `NOT_FOUND` of an unknown route — the edge's default deny, an
  /// older API — says nothing about the content and keeps the fallback.
  static bool _isGone(ApiFailure error) =>
      error.kind == ApiFailureKind.notFound &&
      error.code != null &&
      error.code != 'NOT_FOUND' &&
      error.code!.endsWith('_NOT_FOUND');

  Future<void> _deleteCache(String cacheKey) async {
    try {
      await cache.delete(cacheKey);
    } catch (_) {
      // Best effort, like every cache access here.
    }
  }

  Future<void> _writeCache(
    String cacheKey,
    ApiResponse<Object?> response,
  ) async {
    try {
      await cache.write(cacheKey, <String, dynamic>{
        'data': response.data,
        'meta': response.meta.toJson(),
      });
    } catch (_) {
      // A cache that refuses to store is an optimisation that is unavailable,
      // never a user visible error.
    }
  }

  Future<Loaded<T>?> _readCache<T>(
    String cacheKey,
    T Function(Object? data) parse, {
    bool fromCache = true,
  }) async {
    try {
      final CacheEntry? entry = await cache.read(cacheKey);
      if (entry == null) return null;
      return Loaded<T>(
        value: _parseChecked(parse, entry.payload['data']),
        meta: ApiMeta.fromJson(asJsonMap(entry.payload['meta'])),
        // A document inside an explicit freshness window is the current value
        // according to that endpoint's refresh policy, not an offline
        // fallback. Older documents are still marked as cached when the
        // network request fails, so the UI keeps its stale/offline notice.
        fromCache: fromCache,
        cachedAt: entry.cachedAt,
      );
    } catch (_) {
      // An unreadable or no longer parseable cache entry is simply ignored;
      // the caller falls back to the original network error.
      return null;
    }
  }
}

/// Shared by the repositories that use one cache. Once all requests for a
/// key have settled, no older response can still arrive, so its slot can go.
class _CacheRequestOrder {
  int revision = 0;
  final Map<String, _CacheKeyOrder> _slots = {};

  _CacheKeyOrder retain(String key) {
    final _CacheKeyOrder slot = _slots.putIfAbsent(key, _CacheKeyOrder.new);
    slot.users++;
    return slot;
  }

  void release(String key) {
    final _CacheKeyOrder slot = _slots[key]!;
    if (--slot.users == 0) _slots.remove(key);
  }
}

class _CacheKeyOrder {
  int users = 0;
  Future<void> _tail = Future<void>.value();
  int _lastMutation = 0;
  ({int revision, ApiFailure error})? _withdrawal;

  void checkWithdrawal(int revision) {
    final withdrawal = _withdrawal;
    if (withdrawal != null && withdrawal.revision > revision) {
      throw withdrawal.error;
    }
  }

  Future<void> store(int revision, Future<void> Function() write) async {
    if (revision < _lastMutation) return;
    _lastMutation = revision;
    await serialize(write);
  }

  Future<void> withdraw(
    int revision,
    ApiFailure error,
    Future<void> Function() delete,
  ) async {
    if (revision < _lastMutation) return;
    _lastMutation = revision;
    _withdrawal = (revision: revision, error: error);
    await serialize(delete);
  }

  Future<T> serialize<T>(Future<T> Function() operation) {
    final Future<T> result = _tail.then((_) => operation());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}
