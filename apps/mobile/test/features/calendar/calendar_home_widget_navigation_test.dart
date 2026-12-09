// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:campus_koethen/app/app_router.dart';
import 'package:campus_koethen/app/app_routes.dart';
import 'package:campus_koethen/features/calendar/home_widget/calendar_home_widget_gateway.dart';
import 'package:campus_koethen/features/calendar/home_widget/calendar_home_widget_host.dart';
import 'package:campus_koethen/features/calendar/home_widget/calendar_home_widget_payload.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../support/pump_app.dart';

void main() {
  final uri = Uri.parse('campuskoethen://calendar?homeWidget=1');

  test('a launch URL with an undecodable query is no widget launch', () {
    // Any website (iOS) or app (Android) can open a campuskoethen:// URL, and
    // the router asks this question in its redirect: it must answer, not
    // throw, when the query holds bytes that are not UTF-8.
    for (final String outside in <String>[
      'campuskoethen://calendar?homeWidget=%FF',
      'campuskoethen://calendar?%E4=1&homeWidget=1',
      'campuskoethen://calendar?x=%C3',
    ]) {
      expect(
        isCalendarHomeWidgetLaunch(Uri.parse(outside)),
        isFalse,
        reason: outside,
      );
    }
    expect(isCalendarHomeWidgetLaunch(uri), isTrue);
    expect(isCalendarHomeWidgetLaunch(null), isFalse);
  });

  for (final coldStart in [true, false]) {
    testWidgets(
      'a widget opens the calendar on a ${coldStart ? 'cold' : 'warm'} start',
      (tester) async {
        final gateway = _WidgetGateway(coldStart ? uri : null);
        addTearDown(gateway.clickEvents.close);
        final router = GoRouter(
          initialLocation: '/',
          routes: [
            GoRoute(path: '/', builder: (_, _) => const Text('Initial route')),
            GoRoute(
              path: AppRoutes.calendar,
              builder: (_, _) => const Text('Calendar route'),
            ),
          ],
        );
        addTearDown(router.dispose);

        await pumpScreen(
          tester,
          MaterialApp.router(
            routerConfig: router,
            builder: (_, child) => CalendarHomeWidgetHost(child: child!),
          ),
          overrides: [
            appRouterProvider.overrideWithValue(router),
            calendarHomeWidgetGatewayProvider.overrideWithValue(gateway),
          ],
        );
        await tester.pumpAndSettle();

        if (!coldStart) {
          expect(find.text('Initial route'), findsOneWidget);
          gateway.clickEvents.add(uri);
          await tester.pumpAndSettle();
        }

        expect(find.text('Calendar route'), findsOneWidget);
      },
    );
  }
}

class _WidgetGateway implements CalendarHomeWidgetGateway {
  _WidgetGateway(this.initialUri);

  final Uri? initialUri;
  final clickEvents = StreamController<Uri?>();

  @override
  Stream<Uri?> get clicks => clickEvents.stream;

  @override
  Future<Uri?> initiallyLaunchedFromWidget() async => initialUri;

  @override
  Future<void> sync(CalendarHomeWidgetPayload payload) async {}

  @override
  Future<bool> canRequestPin() async => false;

  @override
  Future<void> requestPin() async {}
}
