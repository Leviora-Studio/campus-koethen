// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/mail_failure.dart';
import '../domain/mail_folder.dart';
import '../domain/mail_folder_order.dart';
import 'mail_account_controller.dart';
import 'mail_providers.dart';
import 'mail_sync_controller.dart';

/// The mailbox currently being browsed. Defaults to the inbox and is switched
/// by the folder picker. The message list watches this and re-fetches on change.
class SelectedMailbox extends Notifier<MailFolder> {
  @override
  MailFolder build() {
    ref.watch(mailSessionGenerationProvider);
    return const MailFolder.inbox();
  }

  void select(MailFolder folder) => state = folder;
}

final NotifierProvider<SelectedMailbox, MailFolder> selectedMailboxProvider =
    NotifierProvider<SelectedMailbox, MailFolder>(SelectedMailbox.new);

/// All mailboxes on the server (IMAP LIST). Empty when signed out. No automatic
/// retry: a failure surfaces so the user can reopen the picker to try again.
final FutureProvider<List<MailFolder>> mailFoldersProvider =
    FutureProvider<List<MailFolder>>((Ref ref) async {
      ref.watch(mailSessionGenerationProvider);
      final MailAccountState? account = ref
          .watch(mailAccountControllerProvider)
          .value;
      if (account == null || !account.isSignedIn) {
        return const <MailFolder>[];
      }
      // No login with a password the server already refused; watched, so a
      // successful manual refresh makes the list loadable again.
      final MailFailure? rejected = ref.watch(mailCredentialsRejectionProvider);
      if (rejected != null) throw rejected;
      final credentials = await ref
          .read(mailAccountControllerProvider.notifier)
          .requireCredentials();
      return ref.read(mailGatewayProvider).fetchMailboxes(credentials);
    }, retry: (_, _) => null);

/// The person's own order of the folder list (IMAP paths), kept in the
/// encrypted mail cache with the account's other data. Empty: the default.
class MailFolderOrderController extends AsyncNotifier<List<String>> {
  @override
  Future<List<String>> build() {
    ref.watch(mailSessionGenerationProvider);
    return ref.read(mailCacheStoreProvider).readFolderOrder();
  }

  /// Stores [folders] as shown, so every folder keeps its place.
  Future<void> arrange(List<MailFolder> folders) async {
    final List<String> paths = <String>[
      for (final MailFolder f in folders) f.path,
    ];
    state = AsyncData<List<String>>(paths);
    await ref.read(mailCacheStoreProvider).saveFolderOrder(paths);
  }

  Future<void> reset() async {
    state = const AsyncData<List<String>>(<String>[]);
    await ref.read(mailCacheStoreProvider).saveFolderOrder(const <String>[]);
  }
}

final AsyncNotifierProvider<MailFolderOrderController, List<String>>
mailFolderOrderProvider =
    AsyncNotifierProvider<MailFolderOrderController, List<String>>(
      MailFolderOrderController.new,
    );

/// The selectable folders in the order the list shows them.
final Provider<AsyncValue<List<MailFolder>>> orderedMailFoldersProvider =
    Provider<AsyncValue<List<MailFolder>>>((Ref ref) {
      final List<String> order =
          ref.watch(mailFolderOrderProvider).value ?? const <String>[];
      return ref
          .watch(mailFoldersProvider)
          .whenData(
            (List<MailFolder> all) => sortMailFolders(
              all.where((MailFolder f) => f.isSelectable).toList(),
              order,
            ),
          );
    });
