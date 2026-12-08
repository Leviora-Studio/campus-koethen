// Campi Anhalt App · AGPL-3.0-only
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
  /// Forgets the status before another Talk session begins, see
  /// `TalkAccountController`.
  void forgetSession() {
    state = const AsyncData<TalkUserStatus?>(null);
  }

  @override
  Future<TalkUserStatus?> build() async {
    ref.watch(talkSessionGenerationProvider);
    final TalkCapabilities caps = await ref.read(
      talkCapabilitiesProvider.future,
    );
    if (!caps.hasUserStatus) return null;
    return _complete(await _run((api, c) => api.ownStatus(c)));
  }

  /// A ready-made message with its emoji and text. Nextcloud answers a
  /// change by the message's id only, so they are taken from the ready-made
  /// messages — [chosen] first, where the change set it.
  Future<TalkUserStatus> _complete(
    TalkUserStatus status, {
    TalkPredefinedStatus? chosen,
  }) async {
    final String? id = status.predefinedId;
    if (id == null ||
        ((status.icon?.isNotEmpty ?? false) &&
            (status.message?.isNotEmpty ?? false))) {
      return status;
    }
    TalkPredefinedStatus? match = chosen?.id == id ? chosen : null;
    if (match == null) {
      try {
        match = (await ref.read(talkPredefinedStatusesProvider.future))
            .where((TalkPredefinedStatus p) => p.id == id)
            .firstOrNull;
      } catch (_) {
        // Without the list the state is still right; only the emoji lacks.
      }
    }
    if (match == null) return status;
    return TalkUserStatus(
      presence: status.presence,
      icon: (status.icon?.isNotEmpty ?? false) ? status.icon : match.icon,
      message: (status.message?.isNotEmpty ?? false)
          ? status.message
          : match.message,
      clearAt: status.clearAt,
      predefinedId: id,
    );
  }

  /// Reads the status again behind the shown one — for a change made
  /// elsewhere, in the browser or by a calendar. Quiet on failure.
  Future<void> refresh() async {
    if (state.value == null) return;
    final int generation = ref.read(talkSessionGenerationProvider);
    try {
      final TalkUserStatus next = await _complete(
        await _run((api, c) => api.ownStatus(c)),
      );
      if (_current(generation)) state = AsyncData<TalkUserStatus?>(next);
    } catch (_) {
      // The last known status stays.
    }
  }

  /// Whether an answer begun in [generation] may still be shown. The answer
  /// waits for the ready-made messages after the call returned, and another
  /// Talk session may begin meanwhile; it would show the previous account's
  /// status.
  bool _current(int generation) =>
      ref.mounted && ref.read(talkSessionGenerationProvider) == generation;

  Future<T> _run<T>(
    Future<T> Function(TalkApi api, NextcloudCredential credential) call,
  ) => ref.read(talkServiceProvider).run(call);

  /// Applies [change] and shows its answer; on failure the last status stays
  /// and the failure is thrown for the screen to show.
  Future<void> _change(
    Future<TalkUserStatus> Function(TalkApi api, NextcloudCredential c)
    change, {
    TalkPredefinedStatus? chosen,
  }) async {
    final int generation = ref.read(talkSessionGenerationProvider);
    final TalkUserStatus next = await _complete(
      await _run(change),
      chosen: chosen,
    );
    if (_current(generation)) state = AsyncData<TalkUserStatus?>(next);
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
    chosen: status,
  );

  Future<void> clearMessage() async {
    final int generation = ref.read(talkSessionGenerationProvider);
    await _run((api, c) => api.clearStatusMessage(c));
    if (!_current(generation)) return;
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
