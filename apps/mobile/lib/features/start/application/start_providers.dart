// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../calendar/application/calendar_providers.dart';
import '../../calendar/domain/calendar_entry.dart';
import '../../canteen/application/canteen_filter_controller.dart';
import '../../canteen/application/canteen_providers.dart';
import '../../canteen/data/canteen_models.dart';
import '../../canteen/domain/canteen_filter.dart';
import '../../community/application/community_controllers.dart';
import '../../community/application/talk_account_controller.dart';
import '../../community/domain/talk_room.dart';
import '../../mail/application/mail_account_controller.dart';
import '../../mail/application/mail_providers.dart';
import '../../mail/application/mail_sync_controller.dart';
import '../../todos/application/todos_controller.dart';
import '../../todos/domain/todo.dart';

// The Start page only reads what the areas already hold: the same providers
// their own screens use, nothing fetched or stored for Start itself. Each
// block has one provider here, so a test can hand the screen its data.

/// What is left of today in the calendar.
@immutable
class StartToday {
  const StartToday({
    this.lead,
    this.leadIsNow = false,
    this.upcoming = const <CalendarEntry>[],
    this.loading = false,
    this.failed = false,
  });

  /// The entry happening now, or the next one.
  final CalendarEntry? lead;
  final bool leadIsNow;

  /// Everything else still ahead today, all-day entries first.
  final List<CalendarEntry> upcoming;

  /// Nothing known yet: the sources are still loading.
  final bool loading;

  /// Every source that could contribute failed.
  final bool failed;
}

final Provider<StartToday> startTodayProvider = Provider<StartToday>((Ref ref) {
  final DateTime now = ref.watch(calendarClockProvider).now();
  final DayAgenda agenda = ref.watch(dayAgendaProvider(calendarDayKey(now)));
  final CalendarEntry? lead = agenda.currentOrNext(now);
  return StartToday(
    lead: lead,
    leadIsNow: lead != null && !now.isBefore(lead.start),
    upcoming: agenda.upcomingAfter(now),
    loading: agenda.isLoading && agenda.entries.isEmpty,
    failed: agenda.allSourcesFailed,
  );
}, isAutoDispose: true);

/// Today's meals in the chosen canteen, after the reader's own filter.
@immutable
class StartCanteenToday {
  const StartCanteenToday({
    required this.canteenName,
    required this.meals,
    required this.offered,
  });

  final String canteenName;

  /// The meals that pass the filter.
  final List<Meal> meals;

  /// How many meals the canteen offers today before filtering.
  final int offered;
}

/// `null` data when the API offers no canteen at all.
final Provider<AsyncValue<StartCanteenToday?>> startCanteenTodayProvider =
    Provider<AsyncValue<StartCanteenToday?>>((Ref ref) {
      final String? slug = ref.watch(selectedCanteenSlugProvider);
      if (slug == null) {
        final AsyncValue<Object?> canteens = ref.watch(canteensProvider);
        if (canteens case AsyncError<Object?>(
          :final Object error,
          :final StackTrace stackTrace,
        )) {
          return AsyncError<StartCanteenToday?>(error, stackTrace);
        }
        return canteens.isLoading
            ? const AsyncLoading<StartCanteenToday?>()
            : const AsyncData<StartCanteenToday?>(null);
      }
      final DateTime today = ref.watch(canteenClockProvider)();
      final CanteenFilter filter = ref.watch(canteenFilterProvider);
      return ref.watch(canteenMenuProvider(slug)).whenData((loaded) {
        final List<Meal> offered =
            loaded.value.dayFor(today)?.meals ?? const <Meal>[];
        return StartCanteenToday(
          canteenName: loaded.value.displayName,
          meals: filter.apply(offered),
          offered: offered.length,
        );
      });
    }, isAutoDispose: true);

/// Unread mails in the cached inbox; `null` without a mail account.
final FutureProvider<int?> startUnreadMailProvider = FutureProvider<int?>((
  Ref ref,
) async {
  final MailAccountState account = await ref.watch(
    mailAccountControllerProvider.future,
  );
  if (!account.isSignedIn) return null;
  ref.watch(mailCacheRevisionProvider);
  final headers = await ref.watch(mailCacheStoreProvider).readHeaders();
  return headers.where((header) => !header.isSeen).length;
}, isAutoDispose: true);

/// Chats with something unread, archived ones aside; `null` without a Talk
/// account.
final Provider<AsyncValue<int?>>
startUnreadChatsProvider = Provider<AsyncValue<int?>>((Ref ref) {
  final AsyncValue<Object?> account = ref.watch(talkAccountControllerProvider);
  if (account.isLoading) return const AsyncLoading<int?>();
  if (account.value == null) return const AsyncData<int?>(null);
  return ref
      .watch(talkRoomsControllerProvider)
      .whenData(
        (state) => state.rooms
            .where(
              (TalkRoom r) =>
                  !r.isArchived && (r.unreadMessages > 0 || r.unreadMention),
            )
            .length,
      );
}, isAutoDispose: true);

/// To-dos not yet done.
final Provider<AsyncValue<int>> startOpenTodosProvider =
    Provider<AsyncValue<int>>(
      (Ref ref) => ref
          .watch(todosControllerProvider)
          .whenData(
            (List<Todo> todos) => todos.where((Todo t) => !t.done).length,
          ),
      isAutoDispose: true,
    );
