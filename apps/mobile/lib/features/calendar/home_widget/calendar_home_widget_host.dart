// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_router.dart';
import '../../../app/app_routes.dart';
import '../../moodle/application/moodle_providers.dart';
import '../application/calendar_merge.dart';
import '../application/calendar_providers.dart';
import '../domain/calendar_entry.dart';
import 'calendar_home_widget_gateway.dart';
import 'calendar_home_widget_payload.dart';
import 'calendar_home_widget_settings.dart';

/// Whether [data] may replace the payload the OS home widget last persisted.
///
/// * A source still **loading without data** holds the sync back: it answers
///   in a moment, and syncing now would only blank its entries in between.
/// * A **failed** source does not recover by waiting. Holding back on any
///   error froze the widget for good behind, for example, a connected Moodle
///   account without a course cache whose sync keeps failing (F-07). The
///   entries that are there are synced; only a failure with nothing to show
///   keeps the last payload.
///
/// Exchange appointments never reach the widget payload, so they never count
/// as something to show.
bool calendarHomeWidgetMaySync(CalendarData data) {
  bool hasEntriesOf(CalendarSource source) =>
      data.entries.any((CalendarEntry entry) => entry.source == source);

  if ((data.timetableLoading && !hasEntriesOf(CalendarSource.timetable)) ||
      (data.moodleLoading && !hasEntriesOf(CalendarSource.moodle)) ||
      (data.publicCalendarsLoading &&
          !hasEntriesOf(CalendarSource.publicCalendar))) {
    return false;
  }
  final bool anySourceFailed =
      data.hasTimetableError ||
      data.hasMoodleError ||
      data.hasPublicCalendarError;
  return !anySourceFailed ||
      data.entries.any(
        (CalendarEntry entry) =>
            entry.source != CalendarSource.exchangeCalendar,
      );
}

class CalendarHomeWidgetHost extends ConsumerStatefulWidget {
  const CalendarHomeWidgetHost({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<CalendarHomeWidgetHost> createState() =>
      _CalendarHomeWidgetHostState();
}

class _CalendarHomeWidgetHostState extends ConsumerState<CalendarHomeWidgetHost>
    with WidgetsBindingObserver {
  StreamSubscription<Uri?>? _clicks;
  String? _lastSignature;

  /// What the OS widget was last given; the base for taking a signed-out
  /// account's entries off it without waiting for every source.
  CalendarHomeWidgetPayload? _lastPayload;

  /// The language of the last build, for a payload written outside one.
  String? _locale;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // A Moodle logout or account change ends the session its deadlines came
    // from. The normal sync may wait for another source to load; the stored
    // payload must not keep the deadlines on the home screen meanwhile.
    ref.listenManual<int>(
      moodleSessionGenerationProvider,
      (int? _, int _) => _dropMoodleEntries(),
    );
    // Turning off widget details while offline or while a source is loading
    // must redact any persisted titles/locations on the home screen at once.
    ref.listenManual<CalendarHomeWidgetSettings>(
      calendarHomeWidgetSettingsProvider,
      (CalendarHomeWidgetSettings? previous, CalendarHomeWidgetSettings next) {
        if ((previous?.showDetails ?? false) &&
            next.enabled &&
            !next.showDetails) {
          _redactDetails();
        }
      },
    );
    final CalendarHomeWidgetGateway gateway = ref.read(
      calendarHomeWidgetGatewayProvider,
    );
    _clicks = gateway.clicks.listen(
      _openCalendarIfValid,
      onError: (_) {
        // The platform channel does not exist on unsupported targets and in
        // widget tests. The normal in-app calendar remains available.
      },
    );
    unawaited(_readInitialLaunch(gateway));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_clicks?.cancel());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _lastSignature = null;
      if (mounted) setState(() {});
    }
  }

  void _openCalendarIfValid(Uri? uri) {
    if (!isCalendarHomeWidgetLaunch(uri)) return;
    ref.read(appRouterProvider).go(AppRoutes.calendar);
  }

  Future<void> _readInitialLaunch(CalendarHomeWidgetGateway gateway) async {
    try {
      _openCalendarIfValid(await gateway.initiallyLaunchedFromWidget());
    } catch (_) {
      // The platform channel is optional outside Android and iOS.
    }
  }

  void _sync(CalendarHomeWidgetPayload payload, String signature) {
    if (_lastSignature == signature) return;
    _lastSignature = signature;
    _lastPayload = payload;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await _write(payload);
    });
  }

  Future<void> _write(CalendarHomeWidgetPayload payload) async {
    try {
      await ref.read(calendarHomeWidgetGatewayProvider).sync(payload);
    } catch (_) {
      // The app remains fully usable when the OS widget service or iOS App
      // Group is unavailable. Settings explains the manual platform setup.
    }
  }

  void _dropMoodleEntries() {
    final CalendarHomeWidgetPayload? last = _lastPayload;
    if (last == null) {
      // Nothing synced in this session yet, so the home screen still shows
      // what an earlier one wrote, Moodle deadlines included, and the app
      // cannot read it back. An empty widget until the calendar has loaded is
      // the safe side; the next sync fills it again.
      final CalendarHomeWidgetSettings settings = ref.read(
        calendarHomeWidgetSettingsProvider,
      );
      if (!settings.enabled) return;
      final CalendarHomeWidgetPayload empty = CalendarHomeWidgetPayload(
        generatedAtMillis: DateTime.now().millisecondsSinceEpoch,
        locale: _locale ?? 'de',
        showDetails: settings.showDetails,
        events: const <CalendarHomeWidgetEvent>[],
      );
      _lastPayload = empty;
      _lastSignature = _signatureOf(empty);
      unawaited(_write(empty));
      return;
    }
    if (!last.enabled) return;
    final List<CalendarHomeWidgetEvent> kept = last.events
        .where(
          (CalendarHomeWidgetEvent event) =>
              !event.id.startsWith(calendarMoodleEntryIdPrefix),
        )
        .toList(growable: false);
    if (kept.length == last.events.length) return;
    final CalendarHomeWidgetPayload payload = CalendarHomeWidgetPayload(
      generatedAtMillis: DateTime.now().millisecondsSinceEpoch,
      locale: last.locale,
      showDetails: last.showDetails,
      events: kept,
    );
    _lastPayload = payload;
    _lastSignature = _signatureOf(payload);
    // Right away, not after the next frame: nothing else may be drawn soon.
    unawaited(_write(payload));
  }

  void _redactDetails() {
    final CalendarHomeWidgetPayload? last = _lastPayload;
    if (last == null) {
      // Cold start offline: the previous session may have persisted titles and
      // locations on disk. An empty payload with showDetails=false clears them
      // until the next full sync.
      final CalendarHomeWidgetPayload empty = CalendarHomeWidgetPayload(
        generatedAtMillis: DateTime.now().millisecondsSinceEpoch,
        locale: _locale == 'en' ? 'en' : 'de',
        showDetails: false,
        events: const <CalendarHomeWidgetEvent>[],
      );
      _lastPayload = empty;
      _lastSignature = _signatureOf(empty);
      unawaited(_write(empty));
      return;
    }
    if (!last.enabled || !last.showDetails) return;
    final CalendarHomeWidgetPayload redacted = CalendarHomeWidgetPayload(
      generatedAtMillis: DateTime.now().millisecondsSinceEpoch,
      locale: last.locale,
      showDetails: false,
      events: last.events
          .map(
            (CalendarHomeWidgetEvent event) => CalendarHomeWidgetEvent(
              id: event.id,
              startMillis: event.startMillis,
              endMillis: event.endMillis,
              allDay: event.allDay,
            ),
          )
          .toList(growable: false),
    );
    _lastPayload = redacted;
    _lastSignature = _signatureOf(redacted);
    unawaited(_write(redacted));
  }

  static String _signatureOf(CalendarHomeWidgetPayload payload) =>
      jsonEncode(<String, Object?>{
        'locale': payload.locale,
        'details': payload.showDetails,
        'events': payload.events
            .map((CalendarHomeWidgetEvent event) => event.toJson())
            .toList(growable: false),
      });

  @override
  Widget build(BuildContext context) {
    final CalendarHomeWidgetSettings settings = ref.watch(
      calendarHomeWidgetSettingsProvider,
    );
    final String locale = Localizations.localeOf(context).languageCode;
    _locale = locale;
    final DateTime now = DateTime.now();
    if (!settings.enabled) {
      const String signature = 'disabled';
      _sync(
        CalendarHomeWidgetPayload.disabled(now: now, locale: locale),
        signature,
      );
      return widget.child;
    }

    final CalendarData data = ref.watch(
      calendarHomeWidgetDataProvider(calendarDayKey(now)),
    );
    if (calendarHomeWidgetMaySync(data)) {
      final CalendarHomeWidgetPayload payload = buildCalendarHomeWidgetPayload(
        entries: data.entries,
        now: now,
        locale: locale,
        showDetails: settings.showDetails,
      );
      _sync(payload, _signatureOf(payload));
    }
    return widget.child;
  }
}
