// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/notifications/data/device_time_zone.dart';
import 'package:campus_koethen/features/notifications/data/local_notification_gateway.dart';
import 'package:campus_koethen/features/notifications/domain/notification_category.dart';
import 'package:campus_koethen/features/notifications/domain/immediate_notification.dart';
import 'package:campus_koethen/features/notifications/domain/notification_payload.dart';
import 'package:campus_koethen/features/notifications/domain/notification_permission.dart';
import 'package:campus_koethen/features/notifications/domain/notification_request.dart';
import 'package:campus_koethen/features/notifications/domain/planned_notification.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    hide NotificationVisibility;
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel(
    'dexterous.com/flutter/local_notifications',
  );

  setUp(() {
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          if (call.method == 'areNotificationsEnabled' ||
              call.method == 'requestNotificationsPermission') {
            throw PlatformException(code: 'unavailable');
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('mail posts immediately, with an inbox-only tap destination', () async {
    final List<MethodCall> calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          calls.add(call);
          return null;
        });
    final LocalNotificationGateway gateway = LocalNotificationGateway(
      targetPlatform: TargetPlatform.android,
    );

    await gateway.showNewMail(id: -11, title: 'One new email');
    await gateway.showNewMail(id: -12, title: 'One new email');
    await gateway.cancelAllPending();

    expect(calls.map((MethodCall call) => call.method), <String>[
      'show',
      'show',
      'cancelAllPendingNotifications',
    ]);
    expect(calls.take(2).map((MethodCall call) => call.arguments['id']), <int>[
      -11,
      -12,
    ]);
    for (final MethodCall call in calls.take(2)) {
      expect(call.arguments['title'], 'One new email');
      expect(call.arguments['body'], isNull);
      expect(call.arguments['payload'], 'v1|mail.new|inbox');
    }
  });

  test('a failed permission status read fails closed', () async {
    final LocalNotificationGateway gateway = LocalNotificationGateway(
      targetPlatform: TargetPlatform.android,
    );

    expect(
      await gateway.permissionStatus(),
      NotificationPermissionStatus.denied,
    );
  });

  test(
    'a failed permission request cannot become a successful opt-in',
    () async {
      final LocalNotificationGateway gateway = LocalNotificationGateway(
        targetPlatform: TargetPlatform.android,
      );

      expect(
        await gateway.requestPermission(),
        NotificationPermissionStatus.denied,
      );
    },
  );

  test('an immediate mail notification reaches the platform once', () async {
    final List<MethodCall> calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          calls.add(call);
          if (call.method == 'initialize') return true;
          return null;
        });
    final LocalNotificationGateway gateway = LocalNotificationGateway(
      targetPlatform: TargetPlatform.android,
    );
    await gateway.initialize(onNotificationTapped: (_) {});
    await gateway.showNow(
      const ImmediateNotification(
        key: 'n4:4711',
        category: NotificationCategory.newMail,
        title: 'Neue E-Mail',
        body: 'Eine neue Nachricht ist eingegangen.',
        payload: NotificationPayload(
          category: NotificationCategory.newMail,
          target: '4711',
        ),
        visibility: NotificationVisibility.neutral,
      ),
    );

    final List<MethodCall> showCalls = calls
        .where((MethodCall call) => call.method == 'show')
        .toList();
    expect(showCalls, hasLength(1));
    expect(showCalls.single.arguments.toString(), contains('v1|mail.new|4711'));
  });

  test('a reminder planned in the offset fallback zone reaches the platform '
      'with a zone name it can read', () async {
    // Android passes `timeZoneName` to `ZoneId.of`, iOS to
    // `NSTimeZone timeZoneWithName:`; a made-up name failed every schedule.
    tz_data.initializeTimeZones();
    final List<MethodCall> calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          calls.add(call);
          if (call.method == 'initialize') return true;
          return null;
        });
    final LocalNotificationGateway gateway = LocalNotificationGateway(
      targetPlatform: TargetPlatform.android,
    );
    await gateway.initialize(onNotificationTapped: (_) {});
    final tz.Location zone = locationForDeviceOffset(const Duration(hours: 1));
    await gateway.schedule(
      PlannedNotification(
        key: 'n1:demo',
        category: NotificationCategory.eventReminder,
        scheduledAt: tz.TZDateTime(zone, 2030, 1, 15, 9),
        title: 'Demo-Termin',
        body: 'Morgen um 9 Uhr',
        payload: const NotificationPayload(
          category: NotificationCategory.eventReminder,
          target: 'demo',
        ),
        visibility: NotificationVisibility.publicContent,
      ),
    );

    final MethodCall scheduled = calls.singleWhere(
      (MethodCall call) => call.method == 'zonedSchedule',
    );
    final Map<Object?, Object?> arguments =
        scheduled.arguments as Map<Object?, Object?>;
    expect(arguments['timeZoneName'], 'Etc/GMT-1');
    expect(arguments['scheduledDateTime'], '2030-01-15T09:00:00');
  });

  // F-01: the plugin's `cancelAll` also removes notifications that have
  // already been delivered (Android `NotificationManager.cancelAll()`, iOS
  // `removeAllDeliveredNotifications`). A re-plan runs on every resume, so it
  // must only ever clear the *pending* entries.
  test('signing out removes the delivered hints of one category only '
      '(Android, by channel)', () async {
    final List<MethodCall> calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          calls.add(call);
          if (call.method == 'getActiveNotifications') {
            return <Map<String, Object?>>[
              <String, Object?>{'id': 41, 'channelId': 'talk_channel'},
              <String, Object?>{'id': 43, 'channelId': 'mail_channel'},
              <String, Object?>{
                'id': 43,
                'channelId': 'talk_channel',
                'tag': 'talk.message',
              },
            ];
          }
          return null;
        });
    final LocalNotificationGateway gateway = LocalNotificationGateway(
      targetPlatform: TargetPlatform.android,
    );

    expect(
      await gateway.removeDelivered(NotificationCategory.talkMessage),
      isTrue,
    );

    final List<MethodCall> cancels = calls
        .where((MethodCall call) => call.method == 'cancel')
        .toList();
    expect(
      cancels.map((MethodCall call) => call.arguments),
      <Map<String, Object?>>[
        {'id': 41, 'tag': null},
        {'id': 43, 'tag': 'talk.message'},
      ],
    );
    expect(
      calls.map((MethodCall call) => call.method),
      isNot(contains('cancelAll')),
    );
  });

  test('signing out removes the delivered hints of one category only '
      '(iOS, by payload)', () async {
    IOSFlutterLocalNotificationsPlugin.registerWith();
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final List<MethodCall> calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          calls.add(call);
          if (call.method == 'getActiveNotifications') {
            return <Map<String, Object?>>[
              <String, Object?>{
                'id': 51,
                'payload': const NotificationPayload(
                  category: NotificationCategory.talkMessage,
                  target: 'demotoken',
                ).toStorage(),
              },
              <String, Object?>{'id': 52, 'payload': 'v1|mail.new|inbox'},
              <String, Object?>{'payload': 'v1|talk.message|outside'},
            ];
          }
          return null;
        });
    final LocalNotificationGateway gateway = LocalNotificationGateway(
      targetPlatform: TargetPlatform.iOS,
    );

    expect(
      await gateway.removeDelivered(NotificationCategory.talkMessage),
      isTrue,
    );

    expect(
      calls
          .where((MethodCall call) => call.method == 'cancel')
          .map((MethodCall call) => call.arguments),
      <Object?>[51],
    );
  });

  test('a refused removal reports false instead of throwing', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          throw PlatformException(code: 'unavailable');
        });
    final LocalNotificationGateway gateway = LocalNotificationGateway(
      targetPlatform: TargetPlatform.android,
    );

    expect(
      await gateway.removeDelivered(NotificationCategory.talkMessage),
      isFalse,
    );
  });

  for (final TargetPlatform platform in <TargetPlatform>[
    TargetPlatform.android,
    TargetPlatform.iOS,
  ]) {
    test('a re-plan clears only pending entries and keeps delivered ones '
        '(${platform.name})', () async {
      if (platform == TargetPlatform.iOS) {
        IOSFlutterLocalNotificationsPlugin.registerWith();
      }
      final List<MethodCall> calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
            calls.add(call);
            return null;
          });
      final LocalNotificationGateway gateway = LocalNotificationGateway(
        targetPlatform: platform,
      );

      expect(await gateway.cancelAllPending(), isTrue);

      expect(calls.map((MethodCall call) => call.method), <String>[
        'cancelAllPendingNotifications',
      ]);
    });
  }
}
