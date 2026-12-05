// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/hsa_ki/data/secure_hsa_ki_credential_store.dart';
import 'package:campus_koethen/features/hsa_ki/domain/hsa_ki_account.dart';
import 'package:campus_koethen/features/hsa_ki/domain/hsa_ki_chat.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const FlutterSecureStorage storage = FlutterSecureStorage();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  test('keeps the model list from connect next to the token', () async {
    final SecureHsaKiCredentialStore store = SecureHsaKiCredentialStore(
      storage,
    );
    await store.write(
      const HsaKiCredential(
        token: 'tok',
        tokenId: '7',
        username: 'x',
        models: <HsaKiModel>[
          HsaKiModel(modelId: 'qwen3', label: 'Qwen 3', active: true),
          HsaKiModel(modelId: 'llama', label: 'Llama', active: false),
        ],
      ),
    );

    final HsaKiCredential? read = await store.read();

    expect(read, isNotNull);
    expect(read!.token, 'tok');
    expect(
      read.models.map((HsaKiModel m) => (m.modelId, m.label, m.active)),
      <(String, String, bool)>[
        ('qwen3', 'Qwen 3', true),
        ('llama', 'Llama', false),
      ],
    );
  });

  test('a credential stored before model lists existed stays connected with an '
      'empty list', () async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      SecureHsaKiCredentialStore.tokenKey: 'tok',
      SecureHsaKiCredentialStore.tokenIdKey: '7',
      SecureHsaKiCredentialStore.usernameKey: 'x',
    });

    final HsaKiCredential? read = await SecureHsaKiCredentialStore(
      storage,
    ).read();

    expect(read?.token, 'tok');
    expect(read?.models, isEmpty);
  });

  test('an unreadable model list is dropped, never guessed', () async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      SecureHsaKiCredentialStore.tokenKey: 'tok',
      SecureHsaKiCredentialStore.tokenIdKey: '7',
      SecureHsaKiCredentialStore.usernameKey: 'x',
      SecureHsaKiCredentialStore.modelsKey: '{broken',
    });

    final HsaKiCredential? read = await SecureHsaKiCredentialStore(
      storage,
    ).read();

    expect(read?.token, 'tok');
    expect(read?.models, isEmpty);
  });

  test('clear also removes the model list', () async {
    final SecureHsaKiCredentialStore store = SecureHsaKiCredentialStore(
      storage,
    );
    await store.write(
      const HsaKiCredential(
        token: 'tok',
        tokenId: '7',
        username: 'x',
        models: <HsaKiModel>[
          HsaKiModel(modelId: 'qwen3', label: 'Qwen 3', active: true),
        ],
      ),
    );

    await store.clear();

    expect(await storage.readAll(), isEmpty);
    expect(await store.read(), isNull);
  });
}
