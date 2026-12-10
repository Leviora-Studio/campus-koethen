// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image_picker/image_picker.dart';

import '../../../core/images/bounded_image.dart';
import '../domain/talk_failure.dart';

/// Edge length Talk group pictures are sent with.
const int kGroupPictureSize = 512;

/// Photos larger than this are refused before decoding.
const int _maxInputBytes = 30 * 1024 * 1024;

/// Photos that would decode into more pixels than this are refused once the
/// decoder has read their size, before it decodes them: a contact card's
/// picture comes from whoever made the card, and a few kilobytes of PNG can
/// declare a gigabyte of pixels.
const int _maxInputPixels = maxOpenedImagePixels;

/// Turns any photo the platform can decode (JPEG, PNG, HEIC, …) into the
/// centred square PNG Talk requires, at most [kGroupPictureSize] pixels.
///
/// Decoding uses the platform codecs, so iOS HEIC photos work without an
/// extra dependency. Metadata such as the location is not carried over.
Future<Uint8List> prepareGroupPicture(Uint8List input) async {
  if (input.isEmpty || input.length > _maxInputBytes) {
    throw const TalkFailure(TalkFailureKind.invalidImage);
  }
  final ui.Image source;
  try {
    final ui.Codec codec = await ui.instantiateImageCodecWithSize(
      await ui.ImmutableBuffer.fromUint8List(input),
      getTargetSize: (int width, int height) {
        if (imageDimensionsExceedMaxPixels(width, height, _maxInputPixels)) {
          throw const TalkFailure(TalkFailureKind.invalidImage);
        }
        return const ui.TargetImageSize();
      },
    );
    source = (await codec.getNextFrame()).image;
    codec.dispose();
  } catch (_) {
    throw const TalkFailure(TalkFailureKind.invalidImage);
  }
  try {
    final int side = source.width < source.height
        ? source.width
        : source.height;
    if (side <= 0) throw const TalkFailure(TalkFailureKind.invalidImage);
    final int target = side < kGroupPictureSize ? side : kGroupPictureSize;
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawImageRect(
      source,
      ui.Rect.fromLTWH(
        (source.width - side) / 2,
        (source.height - side) / 2,
        side.toDouble(),
        side.toDouble(),
      ),
      ui.Rect.fromLTWH(0, 0, target.toDouble(), target.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.high,
    );
    final ui.Image square = await recorder.endRecording().toImage(
      target,
      target,
    );
    final ByteData? png = await square.toByteData(
      format: ui.ImageByteFormat.png,
    );
    square.dispose();
    if (png == null) throw const TalkFailure(TalkFailureKind.invalidImage);
    return png.buffer.asUint8List();
  } finally {
    source.dispose();
  }
}

/// Lets the user choose one photo and returns it as a ready group picture
/// (see [prepareGroupPicture]). `null` when they cancel.
abstract interface class GroupPicturePicker {
  Future<Uint8List?> pickGroupPicture();
}

/// The system photo picker: gallery only, no camera, no library access
/// beyond the one photo chosen.
class SystemGroupPicturePicker implements GroupPicturePicker {
  const SystemGroupPicturePicker();

  @override
  Future<Uint8List?> pickGroupPicture() async {
    final XFile? file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 2048,
      maxHeight: 2048,
      requestFullMetadata: false,
    );
    if (file == null) return null;
    if (await file.length() > _maxInputBytes) {
      throw const TalkFailure(TalkFailureKind.invalidImage);
    }
    return prepareGroupPicture(await file.readAsBytes());
  }
}
