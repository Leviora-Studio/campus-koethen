// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/secure_nextcloud_favourite_store.dart';
import '../domain/nextcloud_account.dart';
import '../domain/nextcloud_failure.dart';
import '../domain/nextcloud_favourite_store.dart';
import 'nextcloud_account_controller.dart';
import 'nextcloud_providers.dart';

/// Favourites of the connected account.
///
/// Every change runs one after the other and plans against the set as it
/// stands when its turn comes. Side by side, two writes would interleave in
/// the store's write-and-verify step, each read back the other's value,
/// delete the key and roll back to a stale set.
class NextcloudFavouritesController extends AsyncNotifier<Set<String>> {
  Future<void> _tail = Future<void>.value();

  /// Queues [change] behind every earlier one. A failure is reported to its
  /// caller and does not block the changes queued after it.
  Future<void> _serialized(Future<void> Function() change) {
    final Future<void> result = _tail.then((_) => change());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  bool _isSessionCurrent(int generation) => ref
      .read(nextcloudSessionGenerationProvider.notifier)
      .isCurrent(generation);

  @override
  Future<Set<String>> build() async {
    ref.watch(nextcloudSessionGenerationProvider);
    final NextcloudAccount? account = await ref.watch(
      nextcloudAccountControllerProvider.future,
    );
    if (account == null) return const <String>{};
    return ref.read(nextcloudFavouriteStoreProvider).read(account);
  }

  Future<void> toggle(String path) => _serialized(() => _toggle(path));

  Future<void> _toggle(String path) async {
    final int generation = ref.read(nextcloudSessionGenerationProvider);
    if (!_isSessionCurrent(generation)) {
      throw const NextcloudFailure(NextcloudFailureKind.notConnected);
    }
    final NextcloudAccount? account = await ref.read(
      nextcloudAccountControllerProvider.future,
    );
    if (account == null || !_isSessionCurrent(generation)) {
      throw const NextcloudFailure(NextcloudFailureKind.notConnected);
    }
    final Set<String> previous = state.value ?? await future;
    if (!_isSessionCurrent(generation)) {
      throw const NextcloudFailure(NextcloudFailureKind.notConnected);
    }
    final Set<String> next = <String>{...previous};
    if (!next.remove(path)) {
      if (next.length >= SecureNextcloudFavouriteStore.maximumFavourites) {
        throw const NextcloudFailure(
          NextcloudFailureKind.favouriteLimitReached,
        );
      }
      next.add(path);
    }
    await _persistChange(
      account: account,
      generation: generation,
      previous: previous,
      next: next,
    );
  }

  Future<void> removeTree(String path) => _serialized(() => _removeTree(path));

  Future<void> _removeTree(String path) async {
    final int generation = ref.read(nextcloudSessionGenerationProvider);
    if (!_isSessionCurrent(generation)) {
      throw const NextcloudFailure(NextcloudFailureKind.notConnected);
    }
    final NextcloudAccount? account = await ref.read(
      nextcloudAccountControllerProvider.future,
    );
    if (account == null || !_isSessionCurrent(generation)) {
      throw const NextcloudFailure(NextcloudFailureKind.notConnected);
    }
    final Set<String> previous = state.value ?? await future;
    if (!_isSessionCurrent(generation)) {
      throw const NextcloudFailure(NextcloudFailureKind.notConnected);
    }
    final String descendantPrefix = path.endsWith('/') ? path : '$path/';
    final Set<String> next = previous
        .where(
          (String favourite) =>
              favourite != path && !favourite.startsWith(descendantPrefix),
        )
        .toSet();
    if (next.length == previous.length) return;
    await _persistChange(
      account: account,
      generation: generation,
      previous: previous,
      next: next,
    );
  }

  Future<void> _persistChange({
    required NextcloudAccount account,
    required int generation,
    required Set<String> previous,
    required Set<String> next,
  }) async {
    state = AsyncData<Set<String>>(Set<String>.unmodifiable(next));
    final NextcloudFavouriteStore store = ref.read(
      nextcloudFavouriteStoreProvider,
    );
    try {
      await store.write(account, next);
    } catch (_) {
      if (ref.mounted && _isSessionCurrent(generation)) {
        state = AsyncData<Set<String>>(previous);
      }
      rethrow;
    }
    if (!_isSessionCurrent(generation)) {
      // A disconnect or account switch ran while the write was in flight: clear
      // the late write so logged-out favourites never persist on the device.
      try {
        await store.clear();
      } catch (_) {}
      if (ref.mounted) {
        state = const AsyncData<Set<String>>(<String>{});
      }
      throw const NextcloudFailure(NextcloudFailureKind.notConnected);
    }
  }
}

final AsyncNotifierProvider<NextcloudFavouritesController, Set<String>>
nextcloudFavouritesControllerProvider =
    AsyncNotifierProvider<NextcloudFavouritesController, Set<String>>(
      NextcloudFavouritesController.new,
      retry: (_, _) => null,
    );
