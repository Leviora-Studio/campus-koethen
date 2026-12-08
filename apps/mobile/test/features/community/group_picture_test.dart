// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:campus_koethen/features/community/data/group_picture.dart';
import 'package:campus_koethen/features/community/domain/talk_failure.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/crafted_images.dart';

/// A synthetic, single-colour demo image of the given size, as PNG.
Future<Uint8List> _demoPng(int width, int height) async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    ui.Paint()..color = const ui.Color(0xFF3366CC),
  );
  final ui.Image image = await recorder.endRecording().toImage(width, height);
  final ByteData? data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

Future<(int, int)> _size(Uint8List png) async {
  final ui.Codec codec = await ui.instantiateImageCodec(png);
  final ui.Image image = (await codec.getNextFrame()).image;
  return (image.width, image.height);
}

void main() {
  testWidgets('crops a landscape photo to a centred square PNG', (
    WidgetTester tester,
  ) async {
    await tester.runAsync(() async {
      final Uint8List out = await prepareGroupPicture(await _demoPng(30, 20));
      expect(out.sublist(0, 4), <int>[0x89, 0x50, 0x4E, 0x47]);
      expect(await _size(out), (20, 20));
    });
  });

  testWidgets('scales large photos down to at most 512 pixels', (
    WidgetTester tester,
  ) async {
    await tester.runAsync(() async {
      final Uint8List out = await prepareGroupPicture(
        await _demoPng(900, 1400),
      );
      expect(await _size(out), (512, 512));
    });
  });

  testWidgets('a picture that would decode into more pixels than a phone '
      'photo is refused before it is decoded', (WidgetTester tester) async {
    // A contact card's picture comes from whoever made the card: a few
    // kilobytes of PNG declaring 9000 × 9000 pixels would take 324 MB.
    await tester.runAsync(() async {
      await expectLater(
        prepareGroupPicture(hugePng(9000, 9000)),
        throwsA(const TalkFailure(TalkFailureKind.invalidImage)),
      );
    });
  });

  testWidgets('anything that is not an image is classified', (
    WidgetTester tester,
  ) async {
    await tester.runAsync(() async {
      await expectLater(
        prepareGroupPicture(Uint8List.fromList(<int>[1, 2, 3, 4])),
        throwsA(const TalkFailure(TalkFailureKind.invalidImage)),
      );
    });
  });
}
