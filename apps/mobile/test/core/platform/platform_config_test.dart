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
        RegExp(r'/\* PrivacyInfo\.xcprivacy in Resources \*/,')
            .allMatches(project),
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

    test('VoiceRecorder cancels active recording when leaving foreground', () {
      final String delegate = _source('ios/Runner/AppDelegate.swift');
      final int recorderStart = delegate.indexOf('class VoiceRecorder');
      final int recorderEnd = delegate.indexOf('enum PhotoLocation');
      expect(recorderStart, greaterThan(-1));
      expect(recorderEnd, greaterThan(recorderStart));
      final String recorderSection = delegate.substring(
        recorderStart,
        recorderEnd,
      );
      expect(recorderSection, contains('willDeactivateNotification'));
      expect(recorderSection, contains('didEnterBackgroundNotification'));
      expect(recorderSection, contains('pendingStart'));
    });

    test(
      'CanteenCardReader dispatches CoreNFC callbacks onto the main queue',
      () {
        final String delegate = _source('ios/Runner/AppDelegate.swift');
        final int readerStart = delegate.indexOf('class CanteenCardReader');
        expect(readerStart, greaterThan(-1));
        final String readerSection = delegate.substring(readerStart);
        expect(readerSection, contains('DispatchQueue.main.async'));
      },
    );

    test('PhotoLocation inspects and excludes XMP GPS metadata', () {
      final String delegate = _source('ios/Runner/AppDelegate.swift');
      final int photoStart = delegate.indexOf('enum PhotoLocation');
      final int photoEnd = delegate.indexOf('class MoodleAudioBridge');
      final String photoSection = delegate.substring(photoStart, photoEnd);
      expect(photoSection, contains('CGImageSourceCopyMetadataAtIndex'));
      expect(photoSection, contains('kCGImagePropertyPixelWidth'));
      expect(
        RegExp(r'kCGImageMetadataShouldExcludeGPS').allMatches(photoSection),
        hasLength(greaterThanOrEqualTo(2)),
      );
    });

    test(
      'MailNotificationWork gates delivery and stops active check on sign-out',
      () {
        final String work = _source('ios/Runner/MailNotificationWork.swift');
        final String delegate = _source('ios/Runner/AppDelegate.swift');
        expect(work, contains('suppressesForegroundPresentation'));
        expect(work, contains('BackgroundNotificationRegistrar'));
        expect(work, contains('v1|mail.new|'));
        expect(
          delegate,
          contains('mailNotifications.suppressesForegroundPresentation'),
        );
      },
    );

    test('SceneDelegate leaves the app-switcher snapshot as it is', () {
      // Decided in docs/grades.md, "Screenshots und App-Switcher-Vorschau":
      // the preview iOS shows of the app is not covered.
      final String scene = _source('ios/Runner/SceneDelegate.swift');
      expect(scene, isNot(contains('UIBlurEffect')));
      expect(scene, isNot(contains('UIVisualEffectView')));
      expect(scene, isNot(contains('addSubview')));
      expect(scene, isNot(contains('NSLog')));
      expect(scene, isNot(contains('print(')));
    });

    test(
      'BackgroundNotificationRegistrar does not attach background plugins to '
      'foreground application or scene delegates',
      () {
        final String bg = _source('ios/Runner/BackgroundRefreshWork.swift');
        final int start = bg.indexOf(
          'final class BackgroundNotificationRegistrar',
        );
        expect(start, greaterThan(-1));
        final String section = bg.substring(start);
        expect(section, isNot(contains('base.addApplicationDelegate')));
        expect(section, isNot(contains('base.addSceneDelegate')));
      },
    );
  });

  group('Android', () {
    final String manifest = _source('android/app/src/main/AndroidManifest.xml');

    test('release build strips android.util.Log via proguard-rules.pro', () {
      final String gradle = _source('android/app/build.gradle.kts');
      final String proguard = _source('android/app/proguard-rules.pro');
      expect(gradle, contains('proguard-rules.pro'));
      expect(proguard, contains('class android.util.Log'));
      expect(proguard, contains('-assumenosideeffects'));
      // Every level, the two an error is written with included: a plugin's
      // `Log.e` carries the same request details its `Log.d` does.
      for (final String level in <String>['v', 'd', 'i', 'w', 'e', 'wtf']) {
        expect(
          proguard,
          contains('public static int $level(...);'),
          reason: level,
        );
      }
      // The rule only takes effect in a minified build. Flutter minifies a
      // release by default; stated here so that a changed default cannot
      // quietly bring the logs back.
      expect(gradle, contains('isMinifyEnabled = true'));
      expect(gradle, contains('isShrinkResources = true'));
    });

    test('MainActivity.onPause cancels active voice recording', () {
      final String activity = _source(
        'android/app/src/main/kotlin/dev/erikengler/campuskoethen/MainActivity.kt',
      );
      final int pauseStart = activity.indexOf('override fun onPause()');
      final int pauseEnd = activity.indexOf('override fun onDestroy()');
      final String pauseSection = activity.substring(pauseStart, pauseEnd);
      expect(pauseSection, contains('voiceRecorder?.'));
    });

    test('PhotoLocationBridge inspects and strips XMP GPS metadata', () {
      final String bridge = _source(
        'android/app/src/main/kotlin/dev/erikengler/campuskoethen/PhotoLocationBridge.kt',
      );
      expect(bridge, contains('hasXmpGps'));
      expect(bridge, contains('BitmapFactory.decodeFile'));
      expect(bridge, contains('GPSLatitude'));
      expect(bridge, contains('source.length() > MAX_SCAN_BYTES'));
      expect(bridge, contains('inJustDecodeBounds'));
      expect(bridge, contains('MAX_DECODE_PIXELS'));
    });

    test('MoodleAudioBridge uses a bounded executor and guards disposal', () {
      final String bridge = _source(
        'android/app/src/main/kotlin/dev/erikengler/campuskoethen/MoodleAudioBridge.kt',
      );
      expect(bridge, contains('Executors.newSingleThreadExecutor'));
      expect(bridge, contains('disposed'));
      expect(bridge, isNot(contains('Thread {')));
    });

    test(
      'VoiceRecorderBridge resolves pending permission requests on dispose',
      () {
        final String bridge = _source(
          'android/app/src/main/kotlin/dev/erikengler/campuskoethen/VoiceRecorderBridge.kt',
        );
        final int disposeStart = bridge.indexOf('fun dispose()');
        expect(disposeStart, greaterThan(-1));
        expect(bridge.substring(disposeStart), contains('pendingStart'));
      },
    );

    test('MailNotificationJobService gates notification delivery and stops on disable', () {
      final String job = _source(
        'android/app/src/main/kotlin/dev/erikengler/campuskoethen/MailNotificationJobService.kt',
      );
      expect(job, contains('dexterous.com/flutter/local_notifications'));
      expect(job, contains('mail.new'));
      expect(job, contains('cancelRecentMailPosts'));
    });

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
