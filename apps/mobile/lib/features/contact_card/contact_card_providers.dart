// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/cache/encrypted_box.dart';
import '../../core/prefs/key_value_store.dart';
import '../../core/prefs/preference_keys.dart';
import '../../core/prefs/settings_controller.dart';
import '../community/application/community_controllers.dart';
import '../community/application/community_providers.dart';
import '../community/application/talk_account_controller.dart';
import '../nextcloud/application/nextcloud_account_controller.dart';
import '../nextcloud/application/nextcloud_providers.dart';
import 'contact_card_store.dart';
import 'contact_chat.dart';
import 'contact_image_service.dart';

final contactCardStoreProvider = Provider<ContactCardStore>(
  (_) => ContactCardStore(
    EncryptedBox(
      boxName: 'contact_cards_v1',
      keyStorageKey: 'contactCards.aesKey.v1',
      discardUnreadable: false,
    ),
  ),
);

/// The order of the saved cards, kept as a small scalar setting.
class ContactSortController extends Notifier<ContactSort> {
  KeyValueStore get _store => ref.read(keyValueStoreProvider);

  @override
  ContactSort build() {
    ref.watch(keyValueStoreProvider);
    ref.watch(preferencesResetGenerationProvider);
    return ContactSort.fromStorage(
      _store.getString(PreferenceKeys.contactsSort),
    );
  }

  Future<void> choose(ContactSort sort) async {
    state = sort;
    await _store.setString(PreferenceKeys.contactsSort, sort.storageValue);
  }
}

final contactSortProvider =
    NotifierProvider<ContactSortController, ContactSort>(
      ContactSortController.new,
    );

final contactProfileProvider = FutureProvider.autoDispose<ContactProfile>(
  (ref) => ref.watch(contactCardStoreProvider).readProfile(),
);

final savedContactsProvider = FutureProvider.autoDispose<List<SavedContact>>(
  (ref) => ref.watch(contactCardStoreProvider).readContacts(),
);

final savedContactPictureProvider = FutureProvider.autoDispose
    .family<Uint8List?, String>(
      (ref, id) => ref.watch(contactCardStoreProvider).readPicture(id),
    );

final contactImagePublicationsProvider =
    FutureProvider.autoDispose<List<ContactImageRecord>>((ref) async {
      final owner = ref
          .watch(nextcloudAccountControllerProvider)
          .asData
          ?.value
          ?.userId;
      if (owner == null) return [];
      final entries = await ref.watch(contactCardStoreProvider).readImages();
      return entries
          .where((entry) => entry.owner == owner)
          .toList()
          .reversed
          .toList();
    });

final contactImageServiceProvider = Provider<ContactImageService>((ref) {
  final store = ref.read(nextcloudCredentialStoreProvider);
  return ContactImageService(
    cloud: ref.watch(nextcloudContactImagesProvider),
    journal: ref.watch(contactCardStoreProvider),
    readCredential: () async {
      final account = await ref.read(nextcloudAccountControllerProvider.future);
      if (account == null) return null;
      final credential = await store.read();
      final current = ref
          .read(nextcloudAccountControllerProvider)
          .asData
          ?.value;
      return current?.userId == credential?.userId ? credential : null;
    },
    sessionGeneration: () => ref.read(nextcloudSessionGenerationProvider),
    isSessionCurrent: (int generation) => ref
        .read(nextcloudSessionGenerationProvider.notifier)
        .isCurrent(generation),
  );
});

final contactTalkSessionProvider = Provider<TalkContactSession?>((ref) {
  final generation = ref.watch(talkSessionGenerationProvider);
  final account = ref.watch(talkAccountControllerProvider).asData?.value;
  return account == null
      ? null
      : (userId: account.userId, generation: generation);
});

final contactChatActionProvider =
    Provider<Future<ContactChatResult> Function(String)>((ref) {
      return (id) => openContactChat(
        id,
        readSession: () async {
          await ref.read(talkAccountControllerProvider.future);
          return ref.read(contactTalkSessionProvider);
        },
        startDirectChat: (userId) async {
          final room = await ref
              .read(talkRoomsControllerProvider.notifier)
              .startDirectChat(userId);
          return room.token;
        },
      );
    });
