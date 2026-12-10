// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:campus_koethen/features/nextcloud/application/nextcloud_account_controller.dart';
import 'package:campus_koethen/features/nextcloud/application/nextcloud_favourites_controller.dart';
import 'package:campus_koethen/features/nextcloud/application/nextcloud_providers.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_account.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_failure.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_favourite_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_nextcloud.dart';

const NextcloudAccount _account = NextcloudAccount(
  loginName: 'demo-student',
  userId: 'demo-student-id',
);

class _ConnectedAccount extends NextcloudAccountController {
  @override
  Future<NextcloudAccount?> build() async => _account;
}

/// Counts writes in flight. The real store verifies each write by reading it
/// back and deletes the key on a mismatch, so overlapping writes destroy it.
class _SlowStore implements NextcloudFavouriteStore {
  Set<String> stored = const <String>{};
  int inFlight = 0;
  int maxInFlight = 0;
  final List<Completer<void>> pending = <Completer<void>>[];

  @override
  Future<Set<String>> read(NextcloudAccount account) async => stored;

  @override
  Future<void> write(NextcloudAccount account, Set<String> paths) async {
    inFlight++;
    if (inFlight > maxInFlight) maxInFlight = inFlight;
    final Completer<void> done = Completer<void>();
    pending.add(done);
    await done.future;
    stored = Set<String>.of(paths);
    inFlight--;
  }

  @override
  Future<void> clear() async => stored = const <String>{};
}

void main() {
  test('two quick toggles write one after the other and keep both', () async {
    final _SlowStore store = _SlowStore();
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        nextcloudAccountControllerProvider.overrideWith(_ConnectedAccount.new),
        nextcloudFavouriteStoreProvider.overrideWithValue(store),
      ],
    );
    addTearDown(container.dispose);
    await container.read(nextcloudFavouritesControllerProvider.future);
    final NextcloudFavouritesController controller = container.read(
      nextcloudFavouritesControllerProvider.notifier,
    );

    final Future<void> first = controller.toggle('/Demo-A.pdf');
    final Future<void> second = controller.toggle('/Demo-B.pdf');
    for (int i = 0; i < 20 && store.pending.length < 2; i++) {
      await Future<void>.delayed(Duration.zero);
      for (final Completer<void> c in store.pending) {
        if (!c.isCompleted) c.complete();
      }
    }
    await Future.wait(<Future<void>>[first, second]);

    expect(store.maxInFlight, 1);
    expect(store.stored, <String>{'/Demo-A.pdf', '/Demo-B.pdf'});
    expect(
      container.read(nextcloudFavouritesControllerProvider).requireValue,
      <String>{'/Demo-A.pdf', '/Demo-B.pdf'},
    );
  });

  test('a favourite write that finishes during or after disconnect is cleared '
      'instead of lingering in secure storage', () async {
    final _SlowStore store = _SlowStore();
    final InMemoryNextcloudCredentialStore credentials =
        InMemoryNextcloudCredentialStore()
          ..value = const NextcloudCredential(
            server: 'https://cloud.hs-anhalt.de',
            loginName: 'demo-student',
            userId: 'demo-student-id',
            appPassword: 'demo-app-password',
          );
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        nextcloudCredentialStoreProvider.overrideWithValue(credentials),
        nextcloudGatewayProvider.overrideWithValue(FakeNextcloudGateway()),
        nextcloudFavouriteStoreProvider.overrideWithValue(store),
      ],
    );
    addTearDown(container.dispose);
    await container.read(nextcloudAccountControllerProvider.future);
    await container.read(nextcloudFavouritesControllerProvider.future);

    final Future<void> toggle = container
        .read(nextcloudFavouritesControllerProvider.notifier)
        .toggle('/Vertraulich.pdf');
    // Wait until toggle has entered store.write().
    for (int i = 0; i < 20 && store.pending.isEmpty; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(store.pending, hasLength(1));

    // Disconnect runs and clears the store BEFORE the slow write completes.
    await container
        .read(nextcloudAccountControllerProvider.notifier)
        .disconnect();
    expect(store.stored, isEmpty);

    // Now let the stale pre-disconnect write finish.
    store.pending.single.complete();
    await expectLater(
      toggle,
      throwsA(
        isA<NextcloudFailure>().having(
          (NextcloudFailure e) => e.kind,
          'kind',
          NextcloudFailureKind.notConnected,
        ),
      ),
    );

    expect(
      store.stored,
      isEmpty,
      reason: 'logged-out favourites must never survive in secure storage',
    );
  });
}
