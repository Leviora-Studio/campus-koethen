// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// Picking a file or photo leaves a plaintext copy in the app's temporary
/// directories: the platform pickers copy what was chosen before handing over
/// a path, and earlier releases let share_plus write shared documents there.
/// Nothing removed them, so a mail attachment, a chat photo or a grade report
/// stayed on the device outside the encrypted stores.
library;

import 'dart:io';

import 'package:campus_koethen/core/documents/temporary_copies.dart';
import 'package:flutter_test/flutter_test.dart';

const String _uuid = '3f2b8c1e-9d4a-4b7e-8c21-5a6f0e9d1b23';

void main() {
  late Directory cache;
  late Directory systemTemp;

  setUp(() {
    cache = Directory.systemTemp.createTempSync('temporary-copies-cache-');
    systemTemp = Directory.systemTemp.createTempSync('temporary-copies-tmp-');
    addTearDown(() {
      cache.deleteSync(recursive: true);
      systemTemp.deleteSync(recursive: true);
    });
  });

  Future<void> sweep() => clearTemporaryPlaintextCopies(
    temporaryDirectory: () async => cache,
    systemTemporaryDirectory: () => systemTemp,
  );

  File file(Directory parent, String path) => File('${parent.path}/$path')
    ..createSync(recursive: true)
    ..writeAsBytesSync(<int>[1, 2, 3]);

  test('removes what the Android pickers and share_plus left in the cache', () async {
    final List<FileSystemEntity> leftovers = <FileSystemEntity>[
      // image_picker copies a pick into a folder named by a random UUID;
      // share_plus did the same for a shared document.
      file(cache, '$_uuid/Kontoauszug.pdf').parent,
      // file_selector names it by a UUID derived from the picked URI
      // (`UUID.nameUUIDFromBytes`, version 3).
      file(cache, '25b2ca5b-b65a-3b99-9c1e-4f0d2a7e6b13/Anhang.pdf').parent,
      // A camera photo or video: File.createTempFile(uuid, suffix).
      file(cache, '${_uuid}8431295.jpg'),
      file(cache, '$_uuid-17.mp4'),
      // A photo scaled down by image_picker.
      file(cache, 'scaled_IMG_2041.jpg'),
      // A temporary copy written by Android PhotoLocationBridge.kt.
      file(cache, 'photo-843129501.jpg'),
      file(cache, 'photo--17.png'),
      file(cache, 'photo-99123'),
      // A chat camera photo written by camera_android / camera_android_camerax.
      file(cache, 'CAP843129501234.jpg'),
      file(cache, 'CAP-17.jpg'),
      file(cache, 'camera/pictures/CAP1.jpg').parent,
      file(cache, 'campi_share/Notenspiegel.pdf').parent,
      file(cache, 'share_plus/Bericht.pdf').parent,
    ];

    await sweep();

    for (final FileSystemEntity leftover in leftovers) {
      expect(leftover.existsSync(), isFalse, reason: leftover.path);
    }
  });

  test('removes what the iOS pickers left in tmp', () async {
    final List<FileSystemEntity> leftovers = <FileSystemEntity>[
      // image_picker: NSTemporaryDirectory()/image_picker_<GUID>.<ext>.
      file(
        systemTemp,
        'image_picker_6F2C1E8A-4B3D-4E1F-9A2B-7C8D9E0F1A2B-1234-000001A2B3C4D5E6.jpg',
      ),
      // file_selector imports a document into tmp/<bundle id>-Inbox.
      file(systemTemp, 'campus-koethen-Inbox/Antrag.pdf').parent,
      // camera_avfoundation stores captured chat photos under tmp/camera/.
      file(systemTemp, 'camera/pictures/CAP12345.jpg').parent,
    ];

    await sweep();

    for (final FileSystemEntity leftover in leftovers) {
      expect(leftover.existsSync(), isFalse, reason: leftover.path);
    }
  });

  // A voice message is recorded into a temporary file and removed once it
  // was sent or discarded. A crash in between left the recording behind.
  group('voice recordings', () {
    late File android;
    late File ios;

    setUp(() {
      // Android: File.createTempFile("voice-", ".m4a", cacheDir).
      android = file(cache, 'voice-4183920571734329.m4a');
      // iOS: tmp/voice-<UUID>.m4a.
      ios = file(systemTemp, 'voice-6F2C1E8A-4B3D-4E1F-9A2B-7C8D9E0F1A2B.m4a');
    });

    test('left by an earlier run go at app start', () async {
      await clearTemporaryPlaintextCopies(
        temporaryDirectory: () async => cache,
        systemTemporaryDirectory: () => systemTemp,
        voiceRecordings: true,
      );

      expect(android.existsSync(), isFalse);
      expect(ios.existsSync(), isFalse);
    });

    // Signing out everywhere runs while a recording may be going on.
    test('stay when the sweep runs in a running app', () async {
      await sweep();

      expect(android.existsSync(), isTrue);
      expect(ios.existsSync(), isTrue);
    });

    test('only by their own names', () async {
      final List<File> kept = <File>[
        file(cache, 'voice-notes.m4a'),
        file(cache, 'voice-123.mp3'),
        file(systemTemp, 'voice-demo.m4a'),
      ];

      await clearTemporaryPlaintextCopies(
        temporaryDirectory: () async => cache,
        systemTemporaryDirectory: () => systemTemp,
        voiceRecordings: true,
      );

      for (final File entity in kept) {
        expect(entity.existsSync(), isTrue, reason: entity.path);
      }
    });
  });

  test('leaves every other file and folder alone', () async {
    final List<FileSystemEntity> kept = <FileSystemEntity>[
      file(cache, 'libCachedImageData/a.png').parent,
      file(cache, 'pdfrx/cache.bin').parent,
      file(cache, '$_uuid.json'),
      file(cache, 'scaled.txt'),
      file(cache, 'CAPTAIN.jpg'),
      file(cache, 'camera_settings.json'),
      // A time-based (version 1) UUID, which none of these copies gets.
      file(cache, '3f2b8c1e-9d4a-1b7e-8c21-5a6f0e9d1b23/keep.bin').parent,
      file(systemTemp, 'image_picker.lock'),
      file(systemTemp, 'flutter_engine/keep.bin').parent,
      file(systemTemp, '$_uuid/keep.bin').parent,
    ];

    await sweep();

    for (final FileSystemEntity entity in kept) {
      expect(entity.existsSync(), isTrue, reason: entity.path);
    }
  });

  test('off iOS the shared temporary directory is not searched', () async {
    // Only on iOS does tmp belong to the app alone; elsewhere (desktop, the
    // test runner) it is shared with every other program.
    final File foreign = File(
      '${Directory.systemTemp.path}/'
      'image_picker_6F2C1E8A-4B3D-4E1F-9A2B-7C8D9E0F1A2B-demo.jpg',
    )..writeAsBytesSync(<int>[1]);
    addTearDown(() {
      if (foreign.existsSync()) foreign.deleteSync();
    });

    await clearTemporaryPlaintextCopies(temporaryDirectory: () async => cache);

    expect(foreign.existsSync(), Platform.isIOS ? isFalse : isTrue);
  });

  test('a directory that cannot be read is no failure', () async {
    await clearTemporaryPlaintextCopies(
      temporaryDirectory: () async => throw const FileSystemException('demo'),
      systemTemporaryDirectory: () => Directory('${cache.path}/missing'),
    );
  });
}
