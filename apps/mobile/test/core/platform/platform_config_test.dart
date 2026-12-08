// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// Source guards for platform settings no Dart test can otherwise see.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _source(String path) => File(path).readAsStringSync();

void main() {
  group('iOS', () {
    // Without a privacy manifest App Store Connect refuses an upload that
    // uses UserDefaults (ITMS-91053). The app uses it for its background
    // work and, through home_widget, for the widget's app group.
    test('app and widget declare why they use UserDefaults', () {
      final String app = _source('ios/Runner/PrivacyInfo.xcprivacy');
      final String widget = _source(
        'ios/CampusCalendarWidget/PrivacyInfo.xcprivacy',
      );

      for (final String manifest in <String>[app, widget]) {
        expect(manifest, contains('NSPrivacyAccessedAPICategoryUserDefaults'));
        expect(manifest, contains('1C8F.1'));
        expect(
          manifest,
          matches(RegExp(r'<key>NSPrivacyTracking</key>\s*<false/>')),
        );
      }
      expect(app, contains('CA92.1'));
    });

    test('both manifests are copied into their bundles', () {
      final String project = _source('ios/Runner.xcodeproj/project.pbxproj');

      expect(
        RegExp(
          r'/\* PrivacyInfo\.xcprivacy in Resources \*/,',
        ).allMatches(project),
        hasLength(2),
      );
    });

    // Flutter treats a missing key as on, so any app or website could hand
    // the router a `campuskoethen://` URL. Widget taps arrive through
    // home_widget, as on Android, where deep linking is off as well.
    test('Flutter deep linking is off', () {
      expect(
        _source('ios/Runner/Info.plist'),
        matches(RegExp(r'<key>FlutterDeepLinkingEnabled</key>\s*<false/>')),
      );
    });
  });

  group('Android', () {
    final String manifest = _source('android/app/src/main/AndroidManifest.xml');

    // The camera plugin asks for external storage, and the manifest merger
    // adds read access without an SDK limit. The app only scans QR codes.
    test('no storage permission is inherited from a plugin', () {
      for (final String permission in <String>[
        'android.permission.READ_EXTERNAL_STORAGE',
        'android.permission.WRITE_EXTERNAL_STORAGE',
      ]) {
        expect(
          manifest,
          matches(
            RegExp(
              '<uses-permission\\s+android:name="$permission"\\s+'
              'tools:node="remove"\\s*/>',
            ),
          ),
          reason: permission,
        );
      }
    });

    // The plugin's `camera.any` defaults to required and would hide the app
    // from devices without a camera in the Play Store.
    test('no camera is required to install the app', () {
      expect(
        manifest,
        matches(
          RegExp(
            r'<uses-feature\s+android:name="android\.hardware\.camera\.any"\s+'
            r'android:required="false"\s+tools:replace="android:required"\s*/>',
          ),
        ),
      );
    });
  });
}
