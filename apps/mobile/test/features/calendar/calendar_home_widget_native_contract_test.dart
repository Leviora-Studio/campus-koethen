// Campi Anhalt App - AGPL-3.0-only
// Copyright (c) 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _source(String path) => File(path).readAsStringSync();

void main() {
  test('Android widget is registered, local-only and opens the calendar', () {
    final String manifest = _source('android/app/src/main/AndroidManifest.xml');
    final String provider = _source(
      'android/app/src/main/kotlin/dev/erikengler/campuskoethen/'
      'CalendarWidgetProvider.kt',
    );
    final String metadata = _source(
      'android/app/src/main/res/xml/calendar_widget_info.xml',
    );

    expect(manifest, contains('android:name=".CalendarWidgetProvider"'));
    for (final (label, className, width, height) in [
      ('small', 'CalendarSmallWidgetProvider', 2, 2),
      ('large', 'CalendarLargeWidgetProvider', 4, 4),
    ]) {
      expect(manifest, contains('android:name=".$className"'));
      final size = _source(
        'android/app/src/main/res/xml/calendar_widget_${label}_info.xml',
      );
      expect(size, contains('android:targetCellWidth="$width"'));
      expect(size, contains('android:targetCellHeight="$height"'));
      expect(provider, contains('class $className : CalendarWidgetProvider()'));
    }
    expect(manifest, contains('android.appwidget.action.APPWIDGET_UPDATE'));
    expect(manifest, contains('campuskoethen'));
    expect(manifest, contains('android:host="calendar"'));
    // Any app can start the exported activity with a URI of its choosing.
    // Flutter would hand its path to the router; the widget's launch is read
    // by home_widget from the intent instead, so the router gets none.
    expect(
      manifest,
      contains(
        '<meta-data android:name="flutter_deeplinking_enabled" '
        'android:value="false"',
      ),
    );
    expect(provider, contains('HomeWidgetProvider'));
    expect(provider, contains('calendar_widget_payload'));
    expect(provider, contains('campuskoethen://calendar?homeWidget=1'));
    expect(provider, isNot(contains('HttpURLConnection')));
    expect(provider, isNot(contains('OkHttp')));
    expect(provider, isNot(contains('URL(')));
    expect(metadata, contains('android:updatePeriodMillis="1800000"'));
  });

  test('iOS widget is embedded and shares only the local app group', () {
    final String project = _source('ios/Runner.xcodeproj/project.pbxproj');
    final String runnerInfo = _source('ios/Runner/Info.plist');
    final String runnerEntitlements = _source('ios/Runner/Runner.entitlements');
    final String widgetEntitlements = _source(
      'ios/CampusCalendarWidget/CampusCalendarWidget.entitlements',
    );
    final String widget = _source(
      'ios/CampusCalendarWidget/CampusCalendarWidget.swift',
    );

    expect(project, contains('CampusCalendarWidget.appex'));
    expect(project, contains('Embed App Extensions'));
    expect(project, contains('com.apple.product-type.app-extension'));
    expect(runnerInfo, contains('<string>campuskoethen</string>'));
    for (final String entitlements in <String>[
      runnerEntitlements,
      widgetEntitlements,
    ]) {
      expect(entitlements, contains('com.apple.security.application-groups'));
      expect(entitlements, contains('group.dev.erikengler.campuskoethen'));
    }
    expect(widget, contains('UserDefaults(suiteName: appGroup)'));
    expect(widget, contains('calendar_widget_payload'));
    expect(widget, contains('showDetails'));
    expect(
      widget,
      contains(
        '.supportedFamilies([.systemSmall, .systemMedium, .systemLarge])',
      ),
    );
    expect(widget, contains('campuskoethen://calendar?homeWidget=1'));
    expect(widget, isNot(contains('URLSession')));
    expect(widget, isNot(contains('Network')));
  });

  test('iOS widget shows the localized app name, never a hard-coded one', () {
    final String widget = _source(
      'ios/CampusCalendarWidget/CampusCalendarWidget.swift',
    );
    expect(widget, contains('.configurationDisplayName("widget.name")'));
    expect(widget, isNot(contains('"Campi Anhalt"')));
    for (final String language in <String>['de', 'en']) {
      final String strings = _source(
        'ios/CampusCalendarWidget/$language.lproj/Localizable.strings',
      );
      expect(
        strings,
        contains(r'"widget.name" = "Campi Anhalt";'),
        reason: '$language must name the app "Campi Anhalt"',
      );
    }
  });
}
