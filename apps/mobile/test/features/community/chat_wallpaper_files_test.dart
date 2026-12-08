// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:io';

import 'package:campus_koethen/core/storage/backup_exclusion.dart';
import 'package:campus_koethen/features/community/data/chat_wallpaper_files.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory support;
  late List<MethodCall> calls;
  late List<String> filesAtExclusion;
  Object? failWith;

  setUp(() async {
    support = await Directory.systemTemp.createTemp('wallpaper-test-');
    calls = <MethodCall>[];
    filesAtExclusion = <String>[];
    failWith = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(BackupExclusion.channel, (
          MethodCall call,
        ) async {
          calls.add(call);
          filesAtExclusion.addAll(
            Directory(call.arguments as String)
                .listSync()
                .map((FileSystemEntity e) => e.uri.pathSegments.last),
          );
          if (failWith != null) throw failWith!;
          return null;
        });
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(BackupExclusion.channel, null);
    await support.delete(recursive: true);
  });

  DeviceChatWallpaperFiles files() =>
      DeviceChatWallpaperFiles(supportDirectory: () async => support);

  final Uint8List picture = Uint8List.fromList(<int>[1, 2, 3]);

  // Own pictures went into the iCloud and computer backups. Without the
  // encrypted mapping, whose key stays on this device, they are of no use
  // anywhere else, only a copy of private photos.
  test(
    'keeps the folder out of the iOS backup before the first picture',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

      final String id = await files().save(picture);

      expect(calls.map((MethodCall c) => c.method), <String>['exclude']);
      expect(calls.single.arguments, '${support.path}/chat_wallpapers');
      expect(filesAtExclusion, isEmpty);
      expect(
        File('${support.path}/chat_wallpapers/$id.jpg').existsSync(),
        isTrue,
      );
    },
  );

  test('keeps no picture when the folder cannot be excluded', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    failWith = PlatformException(code: 'unavailable');

    await expectLater(files().save(picture), throwsA(isA<PlatformException>()));
    expect(Directory('${support.path}/chat_wallpapers').listSync(), isEmpty);
  });

  test('asks once per folder', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final DeviceChatWallpaperFiles store = files();

    await store.save(picture);
    await store.save(picture);
    await store.keepOnly(const <String>{});

    expect(calls, hasLength(1));
  });

  test('Android, which allows no backup at all, needs no call', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;

    await files().save(picture);

    expect(calls, isEmpty);
  });
}
