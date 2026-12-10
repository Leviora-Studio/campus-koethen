// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:io';
import 'dart:typed_data';

import 'package:campus_koethen/features/community/data/photo_location.dart';
import 'package:campus_koethen/features/community/data/talk_attachment_picker.dart';
import 'package:campus_koethen/features/community/domain/talk_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

void main() {
  final DateTime at = DateTime(2026, 12, 5, 19, 26, 41);

  test('photos get a camera-style name instead of the picker file name', () {
    expect(
      chatMediaName('image_picker_9B282A1C-77E1.jpg', at: at, index: 0),
      'IMG_20261205_192641.jpg',
    );
  });

  test('several photos are numbered from the second one', () {
    expect(
      chatMediaName('image_picker_A.JPEG', at: at, index: 1),
      'IMG_20261205_192641_2.jpeg',
    );
  });

  test('videos are named VID and keep their extension', () {
    expect(
      chatMediaName('trim.8F2C.MOV', at: at, index: 0),
      'VID_20261205_192641.mov',
    );
    expect(
      chatMediaName('image_picker_B.mp4', at: at, index: 2),
      'VID_20261205_192641_3.mp4',
    );
  });

  test('a name without extension stays without one', () {
    expect(chatMediaName('picked', at: at, index: 0), 'IMG_20261205_192641');
  });

  test(
    'photoFrom attaches a discard callback that deletes the temp camera shot',
    () async {
      final Directory dir = Directory.systemTemp.createTempSync('talk-shot-');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final File shot = File('${dir.path}/CAP12345.jpg')
        ..writeAsBytesSync(<int>[0xFF, 0xD8, 0xFF, 0xD9]);
      final TalkAttachment attachment = await const SystemTalkAttachmentPicker()
          .photoFrom(XFile(shot.path, name: 'CAP12345.jpg'));

      expect(attachment.discard, isNotNull);
      expect(shot.existsSync(), isTrue);
      await attachment.discard!();
      expect(shot.existsSync(), isFalse);
    },
  );

  group('cleanedPhotoUpload', () {
    TalkUploadFile original(String filename, String mediaType) =>
        TalkUploadFile(
          filename: filename,
          mediaType: mediaType,
          length: 4,
          openRead: () => Stream<Uint8List>.value(Uint8List(4)),
        );

    test('updates HEIC metadata to JPEG when native stripping re-encodes', () {
      final Uint8List jpegBytes = Uint8List.fromList(<int>[
        0xFF,
        0xD8,
        0xFF,
        0xE0,
        0x00,
      ]);
      final TalkUploadFile updated = cleanedPhotoUpload(
        original('IMG_20261205_192641.heic', 'image/heic'),
        jpegBytes,
      );
      expect(updated.filename, 'IMG_20261205_192641.jpg');
      expect(updated.mediaType, 'image/jpeg');
      expect(updated.length, jpegBytes.length);
    });

    test('updates WebP metadata to PNG when native stripping re-encodes', () {
      final Uint8List pngBytes = Uint8List.fromList(<int>[
        0x89,
        0x50,
        0x4E,
        0x47,
        0x0D,
        0x0A,
        0x1A,
        0x0A,
      ]);
      final TalkUploadFile updated = cleanedPhotoUpload(
        original('IMG_20261205_192641.webp', 'image/webp'),
        pngBytes,
      );
      expect(updated.filename, 'IMG_20261205_192641.png');
      expect(updated.mediaType, 'image/png');
      expect(updated.length, pngBytes.length);
    });

    test('keeps existing JPEG filename and mediaType unchanged', () {
      final Uint8List jpegBytes = Uint8List.fromList(<int>[
        0xFF,
        0xD8,
        0xFF,
        0xDB,
      ]);
      final TalkUploadFile updated = cleanedPhotoUpload(
        original('IMG_20261205_192641.jpeg', 'image/jpeg'),
        jpegBytes,
      );
      expect(updated.filename, 'IMG_20261205_192641.jpeg');
      expect(updated.mediaType, 'image/jpeg');
    });
  });
}
