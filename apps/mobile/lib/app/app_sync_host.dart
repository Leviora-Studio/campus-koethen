// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/prefs/settings_controller.dart';
import '../core/sync/foreground_refresh_scheduler.dart';
import '../features/calendar/application/calendar_event_providers.dart';
import '../features/calendar/application/calendar_providers.dart';
import '../features/calendar/application/public_calendar_providers.dart';
import '../features/community/application/community_controllers.dart';
import '../features/contacts/application/contacts_providers.dart';
import '../features/contact_card/contact_card_providers.dart';
import '../features/mail/application/exchange_calendar_providers.dart';
import '../features/mail/application/mail_account_controller.dart';
import '../features/mail/application/mail_sync_controller.dart';
import '../features/mail/data/mail_notification_runtime.dart';
import '../features/moodle/application/moodle_account_controller.dart';
import '../features/moodle/application/moodle_controller.dart';
import '../features/moodle/domain/moodle_account.dart';
import '../features/news/application/news_auto_refresh.dart';
import '../features/timetable/application/timetable_providers.dart';

const Duration kNewsForegroundSyncInterval = Duration(minutes: 5);
const Duration kCalendarForegroundSyncInterval = Duration(minutes: 10);
const Duration kTimetableForegroundSyncInterval = Duration(hours: 1);
const Duration kContactsForegroundSyncInterval = Duration(days: 1);

/// Owns the app-wide foreground refresh policies.
///
/// These timers are intentionally process-local: while the app is paused no
/// timer is kept alive. A cold start refreshes API-backed areas plus the
/// connected personal services.
class AppSyncHost extends ConsumerStatefulWidget {
  const AppSyncHost({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<AppSyncHost> createState() => _AppSyncHostState();
}

class _AppSyncHostState extends ConsumerState<AppSyncHost>
    with WidgetsBindingObserver {
  late final List<ForegroundRefreshScheduler> _schedulers;
  late final MailLiveSyncController _mailLiveSync;

  /// Whether an inbox sync has signed in since the mail account was restored.
  ///
  /// The inbox sync, the live connection and the Exchange calendar each log
  /// in to the central university account on their own. At a cold start they
  /// did so at the same moment, so a changed password cost three failed
  /// attempts at once, and failed attempts can lock the account. The live
  /// connection and Exchange now wait for an inbox sync that got in; a
  /// rejected one stops both for the session anyway.
  bool _mailSignedIn = false;
  bool _liveSyncWaiting = false;
  bool _exchangeWaiting = false;

  @override
  void initState() {
    super.initState();
    // Keep the notifier itself: Riverpod refs are intentionally unavailable
    // during unmount, while stopping the owned socket is part of dispose.
    _mailLiveSync = ref.read(mailLiveSyncControllerProvider.notifier);
    _schedulers = <ForegroundRefreshScheduler>[
      ForegroundRefreshScheduler(
        interval: kNewsForegroundSyncInterval,
        resumeRefresh: ForegroundResumeRefresh.always,
        onRefresh: _refreshNews,
      ),
      ForegroundRefreshScheduler(
        interval: kCalendarForegroundSyncInterval,
        onRefresh: _refreshCalendars,
      ),
      ForegroundRefreshScheduler(
        interval: kCalendarForegroundSyncInterval,
        clock: ref.read(calendarClockProvider).now,
        onRefresh: _refreshExchangeCalendar,
      ),
      ForegroundRefreshScheduler(
        interval: kTimetableForegroundSyncInterval,
        onRefresh: _refreshTimetable,
      ),
      ForegroundRefreshScheduler(
        interval: kContactsForegroundSyncInterval,
        onRefresh: _refreshContacts,
      ),
      ForegroundRefreshScheduler(
        interval: kMoodleAutoSyncInterval,
        onRefresh: _refreshMoodle,
      ),
      ForegroundRefreshScheduler(
        interval: kMailSyncInterval,
        onRefresh: _refreshMail,
      ),
      ForegroundRefreshScheduler(
        interval: kTalkRoomsBackgroundInterval,
        onRefresh: _refreshChats,
      ),
    ];
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final ForegroundRefreshScheduler scheduler in _schedulers) {
        scheduler.start();
      }
      _startLiveSync();
      unawaited(
        ref.read(contactImageServiceProvider).cleanup().whenComplete(() {
          if (mounted) ref.invalidate(contactImagePublicationsProvider);
        }),
      );
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final ForegroundRefreshScheduler scheduler in _schedulers) {
      scheduler.dispose();
    }
    unawaited(_mailLiveSync.stop());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    for (final ForegroundRefreshScheduler scheduler in _schedulers) {
      scheduler.handleLifecycleState(state);
    }
    if (state == AppLifecycleState.resumed) {
      _startLiveSync();
    } else {
      _liveSyncWaiting = false;
      unawaited(_mailLiveSync.stop());
    }
  }

  void _startLiveSync() {
    if (_mailSignedIn) {
      unawaited(_mailLiveSync.start());
    } else {
      _liveSyncWaiting = true;
    }
  }

  /// Starts what waited for the first inbox sync that got in.
  void _mailSignInConfirmed() {
    if (_mailSignedIn) return;
    _mailSignedIn = true;
    if (_liveSyncWaiting) {
      _liveSyncWaiting = false;
      unawaited(_mailLiveSync.start());
    }
    if (_exchangeWaiting) {
      _exchangeWaiting = false;
      unawaited(_refreshExchangeCalendar());
    }
  }

  // Leaves feeds scrolled past page one alone, see NewsAutoRefresh.
  Future<void> _refreshNews() =>
      ref.read(newsAutoRefreshProvider.notifier).run();

  Future<void> _refreshCalendars() async {
    ref.invalidate(publicCalendarsCatalogProvider);
    ref.invalidate(calendarEventMonthEntriesProvider);
    ref.invalidate(calendarEventListEntriesProvider);
    await ref.read(publicCalendarsCatalogProvider.future);
  }

  Future<void> _refreshExchangeCalendar() async {
    if (!_mailSignedIn) {
      _exchangeWaiting = true;
      return;
    }
    ref
        .read(exchangeCalendarRefreshProvider.notifier)
        .refresh(ref.read(calendarClockProvider).now());
  }

  Future<void> _refreshTimetable() =>
      ref.read(timetableForegroundRefreshProvider)();

  Future<void> _refreshContacts() async {
    ref.invalidate(contactAreaProvider);
    ref.invalidate(contactAreasProvider);
    ref.invalidate(contactSearchIndexProvider);
    await Future.wait<Object?>(<Future<Object?>>[
      ref.read(contactAreasProvider.future),
      ref.read(contactSearchIndexProvider.future),
    ]);
  }

  Future<void> _refreshMoodle() =>
      ref.read(moodleControllerProvider.notifier).maybeAutoSync();

  /// The background new-mail check is asked for only after a sync that
  /// signed in: it logs in on its own, and while the server rejects the
  /// stored password each such login would be one more failed attempt at
  /// the central university account.
  Future<void> _refreshMail() async {
    await ref.read(mailSyncControllerProvider.notifier).syncNow();
    if (!mounted) return;
    final MailSyncStatus status = ref.read(mailSyncControllerProvider);
    if (status.lastSyncedAt == null ||
        status.error != null ||
        ref.read(mailCredentialsRejectionProvider) != null) {
      return;
    }
    unawaited(requestMailNotificationCheck());
  }

  /// Only a chat list someone has already loaded is kept current; this
  /// never signs in to Talk or loads the list on its own.
  Future<void> _refreshChats() async {
    if (!ref.read(talkRoomsControllerProvider.exists)) return;
    await ref.read(talkRoomsControllerProvider.notifier).sync();
  }

  @override
  Widget build(BuildContext context) {
    // Load the current month even if the app opens on another tab. The
    // calendar watches the same query, so opening it reuses this result.
    final DateTime? exchangeMonth = ref.watch(
      exchangeCalendarRefreshProvider.select(
        (DateTime? now) => now == null ? null : DateTime(now.year, now.month),
      ),
    );
    if (exchangeMonth != null &&
        ref.watch(
          settingsProvider.select((s) => s.mailExchangeCalendarEnabled),
        )) {
      ref.listen(
        exchangeCalendarEventsProvider(
          exchangeCalendarQueryForWeeks(monthWeekStarts(exchangeMonth)),
        ),
        (_, _) {},
      );
    }
    // Any inbox sync that got in counts, a pull to refresh included: after
    // an offline start the next scheduled one may be ten minutes away.
    ref.listen<MailSyncStatus>(mailSyncControllerProvider, (
      _,
      MailSyncStatus next,
    ) {
      if (next.lastSyncedAt != null &&
          next.error == null &&
          !next.isSyncing &&
          ref.read(mailCredentialsRejectionProvider) == null) {
        _mailSignInConfirmed();
      }
    });
    ref.listen<MailNewMessageEvent?>(mailNewMessageEventProvider, (_, event) {
      if (event != null) unawaited(requestMailNotificationCheck());
    });
    // The account is restored asynchronously. If the startup scheduler ran
    // before that finished, sync as soon as the connection becomes available.
    ref.listen<AsyncValue<MoodleAccount?>>(moodleAccountControllerProvider, (
      AsyncValue<MoodleAccount?>? previous,
      AsyncValue<MoodleAccount?> next,
    ) {
      final bool wasConnected = previous?.value != null;
      if (!wasConnected && next.value != null) {
        unawaited(_refreshMoodle());
      }
    });
    // Mail credentials are restored asynchronously as well. The scheduled
    // startup attempt can therefore be a no-op before the account is ready.
    ref.listen<AsyncValue<MailAccountState>>(mailAccountControllerProvider, (
      AsyncValue<MailAccountState>? previous,
      AsyncValue<MailAccountState> next,
    ) {
      final bool wasSignedIn = previous?.value?.isSignedIn ?? false;
      final bool isSignedIn = next.value?.isSignedIn ?? false;
      if (!wasSignedIn && isSignedIn) {
        unawaited(_refreshMail());
        _startLiveSync();
      } else if (wasSignedIn && !isSignedIn) {
        // Another account starts over and waits for its own inbox sync.
        _mailSignedIn = false;
        unawaited(_mailLiveSync.stop());
      }
    });
    return widget.child;
  }
}
