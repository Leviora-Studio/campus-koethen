// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:campus_koethen/core/documents/document_share_service.dart';
import 'package:campus_koethen/features/community/application/community_providers.dart';
import 'package:campus_koethen/features/settings/application/sign_out_everywhere_controller.dart';
import 'package:campus_koethen/features/settings/domain/direct_service.dart';
import 'package:campus_koethen/features/grades/application/grade_account_controller.dart';
import 'package:campus_koethen/features/grades/application/grades_controller.dart';
import 'package:campus_koethen/features/grades/application/grades_providers.dart';
import 'package:campus_koethen/features/grades/domain/grade_credentials.dart';
import 'package:campus_koethen/features/grades/domain/grade_failure.dart';
import 'package:campus_koethen/features/grades/domain/grade_portal.dart';
import 'package:campus_koethen/features/mail/application/mail_providers.dart';
import 'package:campus_koethen/features/moodle/application/moodle_providers.dart';
import 'package:campus_koethen/features/university_account/application/university_account_controller.dart';
import 'package:campus_koethen/features/university_account/application/university_service_connector.dart';
import 'package:campus_koethen/features/university_account/domain/university_identity.dart';
import 'package:campus_koethen/features/university_account/domain/university_identity_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_grades.dart' as grades;
import '../../support/fake_mail.dart';
import '../../support/fake_nextcloud.dart';
import '../../support/fake_talk.dart';
import '../../support/fake_moodle.dart' as moodle;

const UniversityIdentity _identity = UniversityIdentity(
  email: 'student@hs-anhalt.de',
  username: 'student',
  password: 'secret',
);
const UniversityIdentity _replacementIdentity = UniversityIdentity(
  email: 'replacement@hs-anhalt.de',
  username: 'replacement',
  password: 'new-secret',
);

class _MemoryIdentityStore implements UniversityIdentityStore {
  UniversityIdentity? value;
  Object? writeError;
  Object? nextWriteError;
  int writes = 0;
  int clears = 0;

  @override
  Future<UniversityIdentity?> read() async => value;
  @override
  Future<void> write(UniversityIdentity identity) async {
    writes++;
    if (nextWriteError case final Object error) {
      nextWriteError = null;
      throw error;
    }
    if (writeError != null) throw writeError!;
    value = identity;
  }

  @override
  Future<void> clear() async {
    clears++;
    value = null;
  }
}

class _RecordingAdapter implements UniversityServiceAdapter {
  String? passwordIdentifier;
  final List<String> passwordUpdates = [];
  UniversityIdentity? connectedWith;
  String? connectedWithDisplayName;
  final List<UniversityIdentity> connections = <UniversityIdentity>[];
  int disconnects = 0;
  Object? connectError;
  Object? disconnectError;
  final Set<String> rejectedIdentifiers = <String>{};
  Completer<void>? connectStarted;
  Completer<void>? connectGate;

  @override
  Future<void> connect(
    UniversityIdentity identity, {
    String? displayName,
  }) async {
    connectStarted?.complete();
    final Future<void>? pending = connectGate?.future;
    if (pending != null) await pending;
    if (connectError != null ||
        (rejectedIdentifiers.contains(identity.username) ||
            rejectedIdentifiers.contains(identity.email))) {
      throw connectError ?? StateError('rejected');
    }
    connections.add(identity);
    connectedWith = identity;
    connectedWithDisplayName = displayName;
  }

  @override
  Future<String> updatePassword(
    String password, {
    String? fallbackUsername,
  }) async {
    passwordUpdates.add(password);
    if (connectError case final error?) throw error;
    return passwordIdentifier!;
  }

  @override
  Future<void> disconnect() async {
    if (disconnectError != null) throw disconnectError!;
    disconnects++;
    connectedWith = null;
    connectedWithDisplayName = null;
  }
}

ProviderContainer _container(
  _MemoryIdentityStore store,
  Map<DirectService, _RecordingAdapter> adapters, {
  UniversityServiceConnectionSnapshot? snapshot,
  List<Override> extraOverrides = const <Override>[],
}) => ProviderContainer(
  overrides: <Override>[
    // Complete deletion signs Talk out too; keep it off the real keychain.
    talkCredentialStoreProvider.overrideWithValue(
      InMemoryNextcloudCredentialStore(),
    ),
    talkLoginGatewayProvider.overrideWithValue(FakeNextcloudGateway()),
    talkLocalStoreProvider.overrideWithValue(InMemoryTalkLocalStore()),
    talkPhotoStoreProvider.overrideWithValue(InMemoryTalkPhotoStore()),
    ...extraOverrides,
    universityIdentityStoreProvider.overrideWithValue(store),
    if (snapshot != null)
      universityServiceConnectionSnapshotProvider.overrideWithValue(snapshot),
    for (final MapEntry<DirectService, _RecordingAdapter> entry
        in adapters.entries)
      universityServiceAdapterProvider(entry.key)
          .overrideWithValue(entry.value),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('password update saves only verified credentials and reports a partial failure', () async {
    final store = _MemoryIdentityStore()..value = _identity;
    final mail = _RecordingAdapter()..passwordIdentifier = _identity.email;
    final grades = _RecordingAdapter()..passwordIdentifier = _identity.username;
    final moodle = _RecordingAdapter()
      ..connectError = StateError('unavailable');
    final nextcloud = _RecordingAdapter();
    final container = _container(
      store,
      {
        DirectService.mail: mail,
        DirectService.grades: grades,
        DirectService.moodle: moodle,
        DirectService.nextcloud: nextcloud,
      },
      snapshot: UniversityServiceConnectionSnapshot(
        connected: DirectService.values.toSet(),
      ),
    );
    addTearDown(container.dispose);
    final connector = container.read(universityServiceConnectorProvider);

    final result = await connector.updatePassword('new-demo-password');

    expect(result.updated, {DirectService.mail, DirectService.grades});
    expect(result.failed, {DirectService.moodle});
    expect(nextcloud.passwordUpdates, isEmpty);
    expect(store.value?.password, 'new-demo-password');

    mail.connectError = grades.connectError = StateError('rejected');
    final rejected = await connector.updatePassword('rejected-demo-password');
    expect(rejected.updated, isEmpty);
    expect(store.value?.password, 'new-demo-password');
    expect(store.writes, 1);
  });

  test(
    'operation gate deterministically drains work and blocks the deletion race',
    () async {
      final UniversityServiceOperationGate gate =
          UniversityServiceOperationGate();
      final Completer<void> operationStarted = Completer<void>();
      final Completer<void> releaseOperation = Completer<void>();
      final Completer<void> deletionAcquired = Completer<void>();
      final List<String> events = <String>[];

      final Future<void> operation = gate.run<void>(() async {
        events.add('operation-started');
        operationStarted.complete();
        await releaseOperation.future;
        events.add('operation-finished');
      });
      await operationStarted.future;

      final Future<void> deletion = gate.beginCompleteDeletion().then((_) {
        events.add('deletion-acquired');
        deletionAcquired.complete();
      });

      var blockedOperationInvoked = false;
      await expectLater(
        gate.run<void>(() async {
          blockedOperationInvoked = true;
        }),
        throwsA(
          isA<UniversityAccountFailure>().having(
            (UniversityAccountFailure failure) => failure.kind,
            'kind',
            UniversityAccountFailureKind.operationBlocked,
          ),
        ),
      );
      expect(blockedOperationInvoked, isFalse);
      expect(deletionAcquired.isCompleted, isFalse);

      releaseOperation.complete();
      await operation;
      await deletion;
      expect(events, <String>[
        'operation-started',
        'operation-finished',
        'deletion-acquired',
      ]);

      await expectLater(
        gate.run<void>(() async {
          blockedOperationInvoked = true;
        }),
        throwsA(
          isA<UniversityAccountFailure>().having(
            (UniversityAccountFailure failure) => failure.kind,
            'kind',
            UniversityAccountFailureKind.operationBlocked,
          ),
        ),
      );
      expect(blockedOperationInvoked, isFalse);

      gate.finishCompleteDeletion();
      await gate.run<void>(() async {
        events.add('post-deletion-operation');
      });
      expect(events.last, 'post-deletion-operation');
    },
  );

  test(
    'first connection validates before retaining the shared identity',
    () async {
      final _MemoryIdentityStore store = _MemoryIdentityStore();
      final _RecordingAdapter mail = _RecordingAdapter();
      final ProviderContainer container = _container(
        store,
        <DirectService, _RecordingAdapter>{DirectService.mail: mail},
      );
      addTearDown(container.dispose);

      await container
          .read(universityServiceConnectorProvider)
          .connectAndRetain(DirectService.mail, _identity);

      expect(mail.connectedWith, _identity);
      expect(store.value, _identity);
      expect(store.writes, 1);
    },
  );

  test('a supplied identity can connect without being retained', () async {
    final _MemoryIdentityStore store = _MemoryIdentityStore();
    final _RecordingAdapter mail = _RecordingAdapter();
    final ProviderContainer container = _container(
      store,
      <DirectService, _RecordingAdapter>{DirectService.mail: mail},
    );
    addTearDown(container.dispose);

    await container
        .read(universityServiceConnectorProvider)
        .connectWithIdentity(DirectService.mail, _identity);

    expect(mail.connectedWith, _identity);
    expect(store.value, isNull);
    expect(store.writes, 0);
  });

  test(
    'changing to another account wipes every other service and connects none '
    'of them to the new account without the user',
    () async {
      final _MemoryIdentityStore store = _MemoryIdentityStore()
        ..value = _identity;
      final Map<DirectService, _RecordingAdapter> adapters =
          <DirectService, _RecordingAdapter>{
            for (final DirectService service in DirectService.values)
              service: _RecordingAdapter(),
          };
      final ProviderContainer container = _container(
        store,
        adapters,
        snapshot: const UniversityServiceConnectionSnapshot(
          connected: <DirectService>{DirectService.mail, DirectService.moodle},
          mailDisplayName: 'Max Mustermensch',
        ),
      );
      addTearDown(container.dispose);

      final UniversityServiceConnectionResult result = await container
          .read(universityServiceConnectorProvider)
          .replaceIdentityAndReconnect(
            DirectService.grades,
            _replacementIdentity,
          );

      expect(store.value, _replacementIdentity);
      expect(result.identityChanged, isTrue);
      expect(result.failedReconnections, isEmpty);
      expect(result.reconnectedServices, isEmpty);
      expect(result.awaitingConsent, <DirectService>{
        DirectService.mail,
        DirectService.moodle,
      });
      expect(adapters[DirectService.mail]!.disconnects, 1);
      expect(adapters[DirectService.moodle]!.disconnects, 1);
      expect(adapters[DirectService.grades]!.disconnects, 0);
      // Only the service the user validated the new account with is linked.
      expect(adapters[DirectService.grades]!.connections, <UniversityIdentity>[
        _replacementIdentity,
      ]);
      expect(adapters[DirectService.mail]!.connections, isEmpty);
      expect(adapters[DirectService.moodle]!.connections, isEmpty);
    },
  );

  test('an account change validated with mail never sends the previous '
      'account\'s display name as the new From name', () async {
    final _MemoryIdentityStore store = _MemoryIdentityStore()
      ..value = _identity;
    final Map<DirectService, _RecordingAdapter> adapters =
        <DirectService, _RecordingAdapter>{
          for (final DirectService service in DirectService.values)
            service: _RecordingAdapter(),
        };
    final ProviderContainer container = _container(
      store,
      adapters,
      snapshot: const UniversityServiceConnectionSnapshot(
        connected: <DirectService>{DirectService.mail},
        mailDisplayName: 'Max Mustermensch',
      ),
    );
    addTearDown(container.dispose);

    await container
        .read(universityServiceConnectorProvider)
        .replaceIdentityAndReconnect(DirectService.mail, _replacementIdentity);

    expect(adapters[DirectService.mail]!.connectedWith, _replacementIdentity);
    expect(adapters[DirectService.mail]!.connectedWithDisplayName, isNull);
  });

  test('a password change of the same account keeps the mail display name '
      'when mail validates it', () async {
    final _MemoryIdentityStore store = _MemoryIdentityStore()
      ..value = _identity;
    final Map<DirectService, _RecordingAdapter> adapters =
        <DirectService, _RecordingAdapter>{
          for (final DirectService service in DirectService.values)
            service: _RecordingAdapter(),
        };
    final ProviderContainer container = _container(
      store,
      adapters,
      snapshot: const UniversityServiceConnectionSnapshot(
        connected: <DirectService>{DirectService.mail},
        mailDisplayName: 'Max Mustermensch',
      ),
    );
    addTearDown(container.dispose);

    await container
        .read(universityServiceConnectorProvider)
        .replaceIdentityAndReconnect(
          DirectService.mail,
          UniversityIdentity(
            email: _identity.email,
            username: _identity.username,
            password: 'another-demo-password',
          ),
        );

    expect(
      adapters[DirectService.mail]!.connectedWithDisplayName,
      'Max Mustermensch',
    );
  });

  test(
    'revalidating the unchanged identity never wipes other services',
    () async {
      final _MemoryIdentityStore store = _MemoryIdentityStore()
        ..value = _identity;
      final Map<DirectService, _RecordingAdapter> adapters =
          <DirectService, _RecordingAdapter>{
            for (final DirectService service in DirectService.values)
              service: _RecordingAdapter(),
          };
      final ProviderContainer container = _container(
        store,
        adapters,
        snapshot: const UniversityServiceConnectionSnapshot(
          connected: <DirectService>{DirectService.mail, DirectService.moodle},
        ),
      );
      addTearDown(container.dispose);

      final UniversityServiceConnectionResult result = await container
          .read(universityServiceConnectorProvider)
          .replaceIdentityAndReconnect(DirectService.grades, _identity);

      expect(result.identityChanged, isFalse);
      expect(store.writes, 0);
      expect(adapters[DirectService.grades]!.connectedWith, _identity);
      for (final _RecordingAdapter adapter in adapters.values) {
        expect(adapter.disconnects, 0);
      }
    },
  );

  group('password-only change (C-09)', () {
    const UniversityIdentity newPassword = UniversityIdentity(
      email: 'student@hs-anhalt.de',
      username: 'student',
      password: 'changed-secret',
    );

    Map<DirectService, _RecordingAdapter> allAdapters() =>
        <DirectService, _RecordingAdapter>{
          for (final DirectService service in DirectService.values)
            service: _RecordingAdapter(),
        };

    test(
      'keeps every linked service and reconnects it without a wipe',
      () async {
        final _MemoryIdentityStore store = _MemoryIdentityStore()
          ..value = _identity;
        final Map<DirectService, _RecordingAdapter> adapters = allAdapters();
        final ProviderContainer container = _container(
          store,
          adapters,
          snapshot: const UniversityServiceConnectionSnapshot(
            connected: <DirectService>{
              DirectService.mail,
              DirectService.moodle,
            },
            mailDisplayName: 'Max Mustermensch',
          ),
        );
        addTearDown(container.dispose);

        final UniversityServiceConnectionResult result = await container
            .read(universityServiceConnectorProvider)
            .replaceIdentityAndReconnect(DirectService.grades, newPassword);

        for (final _RecordingAdapter adapter in adapters.values) {
          expect(adapter.disconnects, 0);
        }
        expect(store.value, newPassword);
        expect(result.failedReconnections, isEmpty);
        expect(result.reconnectedServices, <DirectService>{
          DirectService.mail,
          DirectService.moodle,
        });
        expect(adapters[DirectService.grades]!.connectedWith, newPassword);
        expect(adapters[DirectService.mail]!.connectedWith, newPassword);
        expect(
          adapters[DirectService.mail]!.connectedWithDisplayName,
          'Max Mustermensch',
        );
        expect(adapters[DirectService.moodle]!.connectedWith, newPassword);
      },
    );

    test('compares the identifier case-insensitively', () async {
      final _MemoryIdentityStore store = _MemoryIdentityStore()
        ..value = _identity;
      final Map<DirectService, _RecordingAdapter> adapters = allAdapters();
      final ProviderContainer container = _container(
        store,
        adapters,
        snapshot: const UniversityServiceConnectionSnapshot(
          connected: <DirectService>{DirectService.mail},
        ),
      );
      addTearDown(container.dispose);

      await container
          .read(universityServiceConnectorProvider)
          .replaceIdentityAndReconnect(
            DirectService.grades,
            const UniversityIdentity(
              username: ' Student ',
              password: 'changed-secret',
            ),
          );

      for (final _RecordingAdapter adapter in adapters.values) {
        expect(adapter.disconnects, 0);
      }
    });

    test('a different username counts as an account change', () async {
      final _MemoryIdentityStore store = _MemoryIdentityStore()
        ..value = _identity;
      final Map<DirectService, _RecordingAdapter> adapters = allAdapters();
      final ProviderContainer container = _container(
        store,
        adapters,
        snapshot: const UniversityServiceConnectionSnapshot(
          connected: <DirectService>{DirectService.mail},
        ),
      );
      addTearDown(container.dispose);

      await container
          .read(universityServiceConnectorProvider)
          .replaceIdentityAndReconnect(
            DirectService.grades,
            const UniversityIdentity(
              username: 'different-student',
              password: 'changed-secret',
            ),
          );

      expect(adapters[DirectService.mail]!.disconnects, 1);
      expect(adapters[DirectService.moodle]!.disconnects, 1);
    });

    test(
      'two non-overlapping partial identities sharing a password count as an '
      'account change',
      () async {
        final _MemoryIdentityStore store = _MemoryIdentityStore()
          ..value = const UniversityIdentity(
            email: 'alice@hs-anhalt.de',
            password: 'shared-demo-password',
          );
        final Map<DirectService, _RecordingAdapter> adapters = allAdapters();
        final ProviderContainer container = _container(
          store,
          adapters,
          snapshot: const UniversityServiceConnectionSnapshot(
            connected: <DirectService>{DirectService.mail},
          ),
        );
        addTearDown(container.dispose);

        final UniversityServiceConnectionResult result = await container
            .read(universityServiceConnectorProvider)
            .replaceIdentityAndReconnect(
              DirectService.grades,
              const UniversityIdentity(
                username: 'bob',
                password: 'shared-demo-password',
              ),
            );

        expect(result.identityChanged, isTrue);
        expect(adapters[DirectService.mail]!.disconnects, 1);
        expect(adapters[DirectService.mail]!.connections, isEmpty);
      },
    );

    test('completing a missing identifier with matching password retains both '
        'identifiers without wiping linked services', () async {
      final _MemoryIdentityStore store = _MemoryIdentityStore()
        ..value = const UniversityIdentity(
          email: 'alice@hs-anhalt.de',
          password: 'secret',
        );
      final Map<DirectService, _RecordingAdapter> adapters = allAdapters();
      final ProviderContainer container = _container(
        store,
        adapters,
        snapshot: const UniversityServiceConnectionSnapshot(
          connected: <DirectService>{DirectService.mail},
        ),
      );
      addTearDown(container.dispose);

      final UniversityServiceConnectionResult result = await container
          .read(universityServiceConnectorProvider)
          .replaceIdentityAndReconnect(
            DirectService.moodle,
            const UniversityIdentity(username: 'alice', password: 'secret'),
            allowCompletingMissingIdentifier: true,
          );

      expect(result.identityChanged, isTrue);
      expect(adapters[DirectService.mail]!.disconnects, 0);
      expect(adapters[DirectService.mail]!.connections, isEmpty);
      expect(
        store.value,
        const UniversityIdentity(
          email: 'alice@hs-anhalt.de',
          username: 'alice',
          password: 'secret',
        ),
      );
    });

    test(
      'completing a missing identifier with a different password still wipes '
      'linked services as an account change',
      () async {
        final _MemoryIdentityStore store = _MemoryIdentityStore()
          ..value = const UniversityIdentity(
            email: 'alice@hs-anhalt.de',
            password: 'alice-password',
          );
        final Map<DirectService, _RecordingAdapter> adapters = allAdapters();
        final ProviderContainer container = _container(
          store,
          adapters,
          snapshot: const UniversityServiceConnectionSnapshot(
            connected: <DirectService>{DirectService.mail},
          ),
        );
        addTearDown(container.dispose);

        final UniversityServiceConnectionResult result = await container
            .read(universityServiceConnectorProvider)
            .replaceIdentityAndReconnect(
              DirectService.moodle,
              const UniversityIdentity(
                username: 'bob',
                password: 'bob-password',
              ),
              allowCompletingMissingIdentifier: true,
            );

        expect(result.identityChanged, isTrue);
        expect(adapters[DirectService.mail]!.disconnects, 1);
        expect(
          store.value,
          const UniversityIdentity(username: 'bob', password: 'bob-password'),
        );
      },
    );

    test(
      'a failed reconnect is reported per service and never wipes it',
      () async {
        final _MemoryIdentityStore store = _MemoryIdentityStore()
          ..value = _identity;
        final Map<DirectService, _RecordingAdapter> adapters = allAdapters();
        adapters[DirectService.moodle]!.connectError = StateError('offline');
        final ProviderContainer container = _container(
          store,
          adapters,
          snapshot: const UniversityServiceConnectionSnapshot(
            connected: <DirectService>{
              DirectService.mail,
              DirectService.moodle,
            },
          ),
        );
        addTearDown(container.dispose);

        final UniversityServiceConnectionResult result = await container
            .read(universityServiceConnectorProvider)
            .replaceIdentityAndReconnect(DirectService.grades, newPassword);

        expect(store.value, newPassword);
        expect(result.reconnectedServices, <DirectService>{DirectService.mail});
        expect(result.failedReconnections, <DirectService>{
          DirectService.moodle,
        });
        expect(adapters[DirectService.moodle]!.disconnects, 0);
      },
    );

    test('a failed central write restores the previous identity without '
        'touching any service', () async {
      final StateError retentionError = StateError('transient');
      final _MemoryIdentityStore store = _MemoryIdentityStore()
        ..value = _identity
        ..nextWriteError = retentionError;
      final Map<DirectService, _RecordingAdapter> adapters = allAdapters();
      final ProviderContainer container = _container(
        store,
        adapters,
        snapshot: const UniversityServiceConnectionSnapshot(
          connected: <DirectService>{DirectService.mail},
        ),
      );
      addTearDown(container.dispose);

      await expectLater(
        container
            .read(universityServiceConnectorProvider)
            .replaceIdentityAndReconnect(DirectService.grades, newPassword),
        throwsA(same(retentionError)),
      );

      expect(store.value, _identity);
      for (final _RecordingAdapter adapter in adapters.values) {
        expect(adapter.disconnects, 0);
      }
      expect(adapters[DirectService.mail]!.connections, isEmpty);
    });
  });

  test('rejected replacement credentials leave the old identity and services untouched', () async {
    final _MemoryIdentityStore store = _MemoryIdentityStore()
      ..value = _identity;
    final Map<DirectService, _RecordingAdapter> adapters =
        <DirectService, _RecordingAdapter>{
          for (final DirectService service in DirectService.values)
            service: _RecordingAdapter(),
        };
    adapters[DirectService.grades]!.rejectedIdentifiers.add(
      _replacementIdentity.username,
    );
    final ProviderContainer container = _container(
      store,
      adapters,
      snapshot: const UniversityServiceConnectionSnapshot(
        connected: <DirectService>{DirectService.mail, DirectService.moodle},
      ),
    );
    addTearDown(container.dispose);

    await expectLater(
      container
          .read(universityServiceConnectorProvider)
          .replaceIdentityAndReconnect(
            DirectService.grades,
            _replacementIdentity,
          ),
      throwsStateError,
    );

    expect(store.value, _identity);
    expect(store.writes, 0);
    for (final _RecordingAdapter adapter in adapters.values) {
      expect(adapter.disconnects, 0);
    }
  });

  test('a cleanup failure restores the old service snapshot and keeps the old identity', () async {
    final _MemoryIdentityStore store = _MemoryIdentityStore()
      ..value = _identity;
    final Map<DirectService, _RecordingAdapter> adapters =
        <DirectService, _RecordingAdapter>{
          for (final DirectService service in DirectService.values)
            service: _RecordingAdapter(),
        };
    adapters[DirectService.moodle]!.disconnectError = StateError('wipe failed');
    final ProviderContainer container = _container(
      store,
      adapters,
      snapshot: const UniversityServiceConnectionSnapshot(
        connected: <DirectService>{DirectService.mail, DirectService.moodle},
      ),
    );
    addTearDown(container.dispose);

    await expectLater(
      container
          .read(universityServiceConnectorProvider)
          .replaceIdentityAndReconnect(
            DirectService.grades,
            _replacementIdentity,
          ),
      throwsA(
        isA<UniversityAccountFailure>().having(
          (UniversityAccountFailure failure) => failure.kind,
          'kind',
          UniversityAccountFailureKind.accountChangeCleanupIncomplete,
        ),
      ),
    );

    expect(store.value, _identity);
    expect(adapters[DirectService.grades]!.disconnects, 1);
    expect(adapters[DirectService.mail]!.connectedWith, _identity);
    expect(adapters[DirectService.moodle]!.connectedWith, _identity);
  });

  test('a failed central replacement restores both central identity and old services', () async {
    final StateError retentionError = StateError('transient write failure');
    final _MemoryIdentityStore store = _MemoryIdentityStore()
      ..value = _identity
      ..nextWriteError = retentionError;
    final Map<DirectService, _RecordingAdapter> adapters =
        <DirectService, _RecordingAdapter>{
          for (final DirectService service in DirectService.values)
            service: _RecordingAdapter(),
        };
    final ProviderContainer container = _container(
      store,
      adapters,
      snapshot: const UniversityServiceConnectionSnapshot(
        connected: <DirectService>{DirectService.mail},
      ),
    );
    addTearDown(container.dispose);

    await expectLater(
      container
          .read(universityServiceConnectorProvider)
          .replaceIdentityAndReconnect(
            DirectService.grades,
            _replacementIdentity,
          ),
      throwsA(same(retentionError)),
    );

    expect(store.value, _identity);
    expect(store.writes, 2, reason: 'failed replacement plus old restore');
    expect(adapters[DirectService.grades]!.disconnects, 1);
    expect(adapters[DirectService.mail]!.connectedWith, _identity);
  });

  test(
    'failed central retention compensates through the canonical disconnect',
    () async {
      final StateError retentionError = StateError('secure store unavailable');
      final _MemoryIdentityStore store = _MemoryIdentityStore()
        ..writeError = retentionError;
      final _RecordingAdapter mail = _RecordingAdapter();
      final ProviderContainer container = _container(
        store,
        <DirectService, _RecordingAdapter>{DirectService.mail: mail},
      );
      addTearDown(container.dispose);

      await expectLater(
        container
            .read(universityServiceConnectorProvider)
            .connectAndRetain(DirectService.mail, _identity),
        throwsA(same(retentionError)),
      );

      expect(mail.disconnects, 1);
      expect(store.value, isNull);
    },
  );

  test('a failed compensation is reported as an incomplete rollback', () async {
    final _MemoryIdentityStore store = _MemoryIdentityStore()
      ..writeError = StateError('secure store unavailable');
    final _RecordingAdapter mail = _RecordingAdapter()
      ..disconnectError = StateError('wipe failed');
    final ProviderContainer container = _container(
      store,
      <DirectService, _RecordingAdapter>{DirectService.mail: mail},
    );
    addTearDown(container.dispose);

    await expectLater(
      container
          .read(universityServiceConnectorProvider)
          .connectAndRetain(DirectService.mail, _identity),
      throwsA(
        isA<UniversityAccountFailure>().having(
          (UniversityAccountFailure failure) => failure.kind,
          'kind',
          UniversityAccountFailureKind.connectionRollbackIncomplete,
        ),
      ),
    );
  });

  for (final DirectService service
      in DirectService.universityIdentityServices) {
    test(
      'complete deletion waits for manual ${service.name} setup and wipes every service',
      () async {
        final Completer<void> connectStarted = Completer<void>();
        final Completer<void> releaseConnect = Completer<void>();
        final _MemoryIdentityStore store = _MemoryIdentityStore();
        final Map<DirectService, _RecordingAdapter> adapters =
            <DirectService, _RecordingAdapter>{
              for (final DirectService candidate in DirectService.values)
                candidate: _RecordingAdapter(),
            };
        adapters[service]!
          ..connectStarted = connectStarted
          ..connectGate = releaseConnect;
        final ProviderContainer container = _container(store, adapters);
        addTearDown(container.dispose);

        final Future<void> connecting = container
            .read(universityServiceConnectorProvider)
            .connectAndRetain(service, _identity);
        await connectStarted.future;
        final Future<SignOutEverywhereResult> deleting = container
            .read(signOutEverywhereServiceProvider)
            .signOutAll();

        releaseConnect.complete();
        await connecting;
        final SignOutEverywhereResult result = await deleting;

        expect(result.isFullSuccess, isTrue);
        expect(store.value, isNull);
        for (final _RecordingAdapter adapter in adapters.values) {
          expect(adapter.disconnects, 1);
        }
      },
    );
  }

  test('failed validation never stores the central password', () async {
    final _MemoryIdentityStore store = _MemoryIdentityStore();
    final _RecordingAdapter grades = _RecordingAdapter()
      ..connectError = StateError('rejected');
    final ProviderContainer container = _container(
      store,
      <DirectService, _RecordingAdapter>{DirectService.grades: grades},
    );
    addTearDown(container.dispose);

    await expectLater(
      container
          .read(universityServiceConnectorProvider)
          .connectAndRetain(DirectService.grades, _identity),
      throwsStateError,
    );
    expect(store.value, isNull);
    expect(store.writes, 0);
  });

  test(
    '+ reads the password just in time and creates only that service session',
    () async {
      final _MemoryIdentityStore store = _MemoryIdentityStore()
        ..value = _identity;
      final _RecordingAdapter moodle = _RecordingAdapter();
      final ProviderContainer container = _container(
        store,
        <DirectService, _RecordingAdapter>{DirectService.moodle: moodle},
      );
      addTearDown(container.dispose);

      await container
          .read(universityServiceConnectorProvider)
          .connect(DirectService.moodle);

      expect(moodle.connectedWith, _identity);
      expect(store.value, _identity);
    },
  );

  test(
    '− disconnects only the selected service and retains central identity',
    () async {
      final _MemoryIdentityStore store = _MemoryIdentityStore()
        ..value = _identity;
      final _RecordingAdapter mail = _RecordingAdapter();
      final _RecordingAdapter grades = _RecordingAdapter();
      final ProviderContainer container = _container(
        store,
        <DirectService, _RecordingAdapter>{
          DirectService.mail: mail,
          DirectService.grades: grades,
        },
      );
      addTearDown(container.dispose);

      await container
          .read(universityServiceConnectorProvider)
          .disconnect(DirectService.mail);

      expect(mail.disconnects, 1);
      expect(grades.disconnects, 0);
      expect(store.value, _identity);
      expect(store.clears, 0);
    },
  );

  // A grade report or an attachment shared from the app is a plaintext copy
  // outside the encrypted stores. It stayed until the next share or start.
  for (final bool wipeFails in <bool>[false, true]) {
    test(
      '− removes the copies of shared documents (wipe fails: $wipeFails)',
      () async {
        final _RecordingAdapter grades = _RecordingAdapter()
          ..disconnectError = wipeFails ? StateError('demo') : null;
        int cleanups = 0;
        final ProviderContainer container = _container(
          _MemoryIdentityStore()..value = _identity,
          <DirectService, _RecordingAdapter>{DirectService.grades: grades},
          extraOverrides: <Override>[
            sharedDocumentCopiesCleanerProvider.overrideWithValue(
              () async => cleanups++,
            ),
          ],
        );
        addTearDown(container.dispose);

        final Future<void> disconnect = container
            .read(universityServiceConnectorProvider)
            .disconnect(DirectService.grades);
        if (wipeFails) {
          await expectLater(disconnect, throwsStateError);
        } else {
          await disconnect;
        }
        expect(cleanups, 1);
      },
    );
  }

  test(
    'production adapters map the identity to all three canonical login paths',
    () async {
      final _MemoryIdentityStore identityStore = _MemoryIdentityStore()
        ..value = _identity;
      final InMemoryMailCredentialStore mailStore =
          InMemoryMailCredentialStore();
      final FakeMailGateway mailGateway = FakeMailGateway();
      final moodle.InMemoryMoodleTokenStore moodleTokens =
          moodle.InMemoryMoodleTokenStore();
      final moodleApi = moodle.FakeMoodleApiClient();
      final grades.InMemoryGradeCredentialStore gradeStore =
          grades.InMemoryGradeCredentialStore();
      final grades.InMemoryGradePortalStore portalStore =
          grades.InMemoryGradePortalStore();
      final grades.FakeGradesGateway gradeGateway = grades.FakeGradesGateway(
        report: grades.sampleReport(),
      );
      final gradeCache = grades.InMemoryGradeCacheStore();
      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[
          universityIdentityStoreProvider.overrideWithValue(identityStore),
          mailCredentialStoreProvider.overrideWithValue(mailStore),
          mailGatewayProvider.overrideWithValue(mailGateway),
          moodleApiClientProvider.overrideWithValue(moodleApi),
          moodleTokenStoreProvider.overrideWithValue(moodleTokens),
          moodleCacheStoreProvider.overrideWithValue(
            moodle.InMemoryMoodleCacheStore(),
          ),
          legacyQisGatewayProvider.overrideWithValue(gradeGateway),
          hisInOneGatewayProvider.overrideWithValue(gradeGateway),
          gradeCredentialStoreProvider.overrideWithValue(gradeStore),
          gradePortalStoreProvider.overrideWithValue(portalStore),
          gradeCacheStoreProvider.overrideWithValue(gradeCache),
          gradeClockProvider.overrideWithValue(
            grades.MutableClock(DateTime.utc(2026, 10, 1)),
          ),
        ],
      );
      addTearDown(container.dispose);
      final UniversityServiceConnector connector = container.read(
        universityServiceConnectorProvider,
      );

      await connector.connect(DirectService.mail);
      await connector.connect(DirectService.moodle);
      await connector.connect(DirectService.grades);

      expect(mailGateway.verifyCalls, 1);
      expect(mailStore.lastWritten?.emailAddress, _identity.email);
      expect(mailStore.lastWritten?.password, _identity.password);
      expect(moodleTokens.token, isNotNull);
      expect(gradeStore.lastWritten?.username, _identity.username);
      expect(gradeStore.lastWritten?.password, _identity.password);
      expect(portalStore.lastWritten, GradePortal.hisInOne);
      expect(identityStore.value, _identity);

      final gradeCacheClears = gradeCache.clears;
      final portalWrites = portalStore.writes;
      moodleApi.tokenToReturn = 'updated-demo-token';
      final updated = await connector.updatePassword('new-demo-password');

      expect(updated.updated, DirectService.universityIdentityServices.toSet());
      expect(updated.failed, isEmpty);
      expect(mailStore.lastWritten?.password, 'new-demo-password');
      expect(gradeStore.lastWritten?.password, 'new-demo-password');
      expect(moodleTokens.token?.value, 'updated-demo-token');
      expect(identityStore.value?.password, 'new-demo-password');
      expect(portalStore.writes, portalWrites);
      expect(gradeCache.clears, gradeCacheClears);
    },
  );

  test(
    'connect forwards an optional display name to the adapter, unmodified',
    () async {
      final _MemoryIdentityStore store = _MemoryIdentityStore()
        ..value = _identity;
      final _RecordingAdapter mail = _RecordingAdapter();
      final ProviderContainer container = _container(
        store,
        <DirectService, _RecordingAdapter>{DirectService.mail: mail},
      );
      addTearDown(container.dispose);

      await container
          .read(universityServiceConnectorProvider)
          .connect(DirectService.mail, displayName: 'Max Mustermensch');

      expect(mail.connectedWithDisplayName, 'Max Mustermensch');
    },
  );

  test(
    'connectAndRetain forwards an optional display name to the adapter',
    () async {
      final _MemoryIdentityStore store = _MemoryIdentityStore();
      final _RecordingAdapter mail = _RecordingAdapter();
      final ProviderContainer container = _container(
        store,
        <DirectService, _RecordingAdapter>{DirectService.mail: mail},
      );
      addTearDown(container.dispose);

      await container
          .read(universityServiceConnectorProvider)
          .connectAndRetain(
            DirectService.mail,
            _identity,
            displayName: 'Max Mustermensch',
          );

      expect(mail.connectedWithDisplayName, 'Max Mustermensch');
      expect(store.value, _identity);
    },
  );

  test('the mail adapter passes a supplied display name through to its own sign-in', () async {
    final _MemoryIdentityStore identityStore = _MemoryIdentityStore()
      ..value = _identity;
    final InMemoryMailCredentialStore mailStore = InMemoryMailCredentialStore();
    final FakeMailGateway mailGateway = FakeMailGateway();
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        universityIdentityStoreProvider.overrideWithValue(identityStore),
        mailCredentialStoreProvider.overrideWithValue(mailStore),
        mailGatewayProvider.overrideWithValue(mailGateway),
      ],
    );
    addTearDown(container.dispose);

    await container
        .read(universityServiceConnectorProvider)
        .connect(DirectService.mail, displayName: 'Max Mustermensch');

    expect(mailStore.lastWritten?.displayName, 'Max Mustermensch');
  });

  group('a password change of a grades account on the legacy portal', () {
    // HISinOne is tried first only while an account is set up. A changed
    // password for an account that already exists must neither look for a
    // portal again nor throw away the grades already on the device.
    const UniversityIdentity newPassword = UniversityIdentity(
      email: 'student@hs-anhalt.de',
      username: 'student',
      password: 'changed-secret',
    );

    late grades.InMemoryGradeCredentialStore gradeStore;
    late grades.InMemoryGradePortalStore portalStore;
    late grades.InMemoryGradeCacheStore gradeCache;
    late grades.FakeGradesGateway legacy;
    late grades.FakeGradesGateway hisInOne;

    Future<ProviderContainer> legacyAccount(
      Map<DirectService, _RecordingAdapter> adapters, {
      required Set<DirectService> connected,
    }) async {
      gradeStore = grades.InMemoryGradeCredentialStore();
      portalStore = grades.InMemoryGradePortalStore();
      gradeCache = grades.InMemoryGradeCacheStore();
      legacy = grades.FakeGradesGateway(report: grades.sampleReport());
      hisInOne = grades.FakeGradesGateway(report: grades.sampleReport('Neu'));
      await gradeStore.write(
        GradeCredentials(username: _identity.username, password: 'secret'),
      );
      await portalStore.write(GradePortal.hisQisLegacy);
      await gradeCache.writeReport(grades.sampleReport());
      final ProviderContainer container = _container(
        _MemoryIdentityStore()..value = _identity,
        adapters,
        snapshot: UniversityServiceConnectionSnapshot(connected: connected),
        extraOverrides: <Override>[
          legacyQisGatewayProvider.overrideWithValue(legacy),
          hisInOneGatewayProvider.overrideWithValue(hisInOne),
          gradeCredentialStoreProvider.overrideWithValue(gradeStore),
          gradePortalStoreProvider.overrideWithValue(portalStore),
          gradeCacheStoreProvider.overrideWithValue(gradeCache),
          gradeClockProvider.overrideWithValue(
            grades.MutableClock(DateTime.utc(2026, 10, 1)),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(gradeAccountControllerProvider.future);
      return container;
    }

    void expectPortalAndReportKept(ProviderContainer container) {
      expect(hisInOne.fetchCalls, 0);
      expect(legacy.fetchCalls, greaterThan(0));
      expect(portalStore.writes, 1);
      expect(gradeCache.clears, 0);
      expect(gradeStore.lastWritten?.password, newPassword.password);
      expect(
        container.read(gradeAccountControllerProvider).value?.activePortal,
        GradePortal.hisQisLegacy,
      );
    }

    test('validated by the grades service itself', () async {
      final ProviderContainer container = await legacyAccount(
        <DirectService, _RecordingAdapter>{},
        connected: <DirectService>{DirectService.grades},
      );

      await container
          .read(universityServiceConnectorProvider)
          .replaceIdentityAndReconnect(DirectService.grades, newPassword);

      expectPortalAndReportKept(container);
    });

    test('validated by mail, with grades reconnected afterwards', () async {
      final _RecordingAdapter mail = _RecordingAdapter();
      final ProviderContainer container = await legacyAccount(
        <DirectService, _RecordingAdapter>{DirectService.mail: mail},
        connected: <DirectService>{DirectService.mail, DirectService.grades},
      );

      final UniversityServiceConnectionResult result = await container
          .read(universityServiceConnectorProvider)
          .replaceIdentityAndReconnect(DirectService.mail, newPassword);

      expect(result.reconnectedServices, <DirectService>{DirectService.grades});
      expectPortalAndReportKept(container);
    });

    test('an open grades list no longer shows the rejected password', () async {
      final ProviderContainer container = await legacyAccount(
        <DirectService, _RecordingAdapter>{},
        connected: <DirectService>{DirectService.grades},
      );
      container.listen(gradesControllerProvider, (_, _) {});
      await container.read(gradesControllerProvider.future);
      legacy.error = const GradeFailure(GradeFailureKind.invalidCredentials);
      await container.read(gradesControllerProvider.notifier).refresh();
      expect(container.read(gradesControllerProvider).value?.error, isNotNull);
      legacy.error = null;

      await container
          .read(universityServiceConnectorProvider)
          .replaceIdentityAndReconnect(DirectService.grades, newPassword);
      await pumpEventQueue();

      expect(container.read(gradesControllerProvider).value?.error, isNull);
    });

    // A keychain hiccup when the state was first read left the error in the
    // provider. The password change then set the account up again, which
    // looked for a portal anew and threw the grades on the device away.
    test('a state read that failed once is read again first', () async {
      final ProviderContainer container = await legacyAccount(
        <DirectService, _RecordingAdapter>{},
        connected: <DirectService>{DirectService.grades},
      );
      gradeStore.readError = StateError('demo keystore failure');
      container.invalidate(gradeAccountControllerProvider);
      await expectLater(
        container.read(gradeAccountControllerProvider.future),
        throwsA(anything),
      );
      gradeStore.readError = null;

      await container
          .read(universityServiceConnectorProvider)
          .replaceIdentityAndReconnect(DirectService.grades, newPassword);

      expectPortalAndReportKept(container);
    });

    test('an account whose state could not be read is set up again', () async {
      final ProviderContainer container = await legacyAccount(
        <DirectService, _RecordingAdapter>{},
        connected: <DirectService>{DirectService.grades},
      );
      gradeStore.readError = StateError('demo keystore failure');
      container.invalidate(gradeAccountControllerProvider);
      await expectLater(
        container.read(gradeAccountControllerProvider.future),
        throwsA(anything),
      );
      gradeStore.readError = null;

      await container
          .read(universityServiceConnectorProvider)
          .replaceIdentityAndReconnect(DirectService.grades, newPassword);

      expect(gradeStore.lastWritten?.password, newPassword.password);
      expect(
        container.read(gradeAccountControllerProvider).value?.isSignedIn,
        isTrue,
      );
    });
  });
}
