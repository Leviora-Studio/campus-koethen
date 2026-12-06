// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/talk_api.dart';
import '../domain/talk_capabilities.dart';
import '../domain/talk_user_status.dart';
import '../../nextcloud/domain/nextcloud_account.dart';
import 'community_controllers.dart';
import 'community_providers.dart';

/// The account's own status in Nextcloud's `user_status` app; `null` when
/// the instance has no such app. Held in memory only, never cached: the
/// status lives on the account at the instance (AGENTS.md § 2).
class TalkOwnStatusController extends AsyncNotifier<TalkUserStatus?> {
  @override
  Future<TalkUserStatus?> build() async {
    ref.watch(talkSessionGenerationProvider);
    final TalkCapabilities caps = await ref.read(
      talkCapabilitiesProvider.future,
    );
    if (!caps.hasUserStatus) return null;
    return _run((api, c) => api.ownStatus(c));
  }

  Future<T> _run<T>(
    Future<T> Function(TalkApi api, NextcloudCredential credential) call,
  ) => ref.read(talkServiceProvider).run(call);

  /// Applies [change] and shows its answer; on failure the last status stays
  /// and the failure is thrown for the screen to show.
  Future<void> _change(
    Future<TalkUserStatus> Function(TalkApi api, NextcloudCredential c) change,
  ) async {
    final TalkUserStatus next = await _run(change);
    state = AsyncData<TalkUserStatus?>(next);
  }

  Future<void> setPresence(TalkPresence presence) =>
      _change((api, c) => api.setPresence(c, presence));

  /// Sets an own message; an empty one removes the message instead.
  Future<void> setMessage({
    required String icon,
    required String message,
    required TalkStatusClear clear,
    DateTime? now,
  }) async {
    final String text = message.trim();
    if (text.isEmpty && icon.isEmpty) return clearMessage();
    await _change(
      (api, c) => api.setStatusMessage(
        c,
        message: text,
        icon: icon,
        clearAt: clear.at(now ?? DateTime.now()),
      ),
    );
  }

  Future<void> setPredefined(
    TalkPredefinedStatus status, {
    required TalkStatusClear clear,
    DateTime? now,
  }) => _change(
    (api, c) => api.setPredefinedStatus(
      c,
      status.id,
      clearAt: clear.at(now ?? DateTime.now()),
    ),
  );

  Future<void> clearMessage() async {
    await _run((api, c) => api.clearStatusMessage(c));
    final TalkUserStatus? current = state.value;
    state = AsyncData<TalkUserStatus?>(
      TalkUserStatus(presence: current?.presence ?? TalkPresence.offline),
    );
  }
}

final AsyncNotifierProvider<TalkOwnStatusController, TalkUserStatus?>
talkOwnStatusProvider =
    AsyncNotifierProvider<TalkOwnStatusController, TalkUserStatus?>(
      TalkOwnStatusController.new,
      retry: (_, _) => null,
    );

/// Nextcloud's ready-made messages in the account's language; none without
/// the `user_status` app.
final FutureProvider<List<TalkPredefinedStatus>>
talkPredefinedStatusesProvider = FutureProvider<List<TalkPredefinedStatus>>((
  Ref ref,
) async {
  ref.watch(talkSessionGenerationProvider);
  final TalkCapabilities caps = await ref.read(talkCapabilitiesProvider.future);
  if (!caps.hasUserStatus) return const <TalkPredefinedStatus>[];
  return ref
      .read(talkServiceProvider)
      .run((api, c) => api.predefinedStatuses(c));
}, retry: (_, _) => null);
