// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'encoded_image_size.dart';

/// The most pixels one picture from someone else may decode into: 32
/// megapixels, 128 MiB. A photo from a phone has twelve.
///
/// A decoded picture takes four bytes a pixel, whatever its file: a PNG of a
/// few kilobytes can declare 8000 × 8000 pixels and claim a quarter of a
/// gigabyte the moment it is shown. Asking for a smaller size does not help
/// — a PNG is decoded whole before it is scaled down.
const int maxDecodedImagePixels = 1 << 25;

/// The most pixels a picture the user opens or picks on purpose may decode
/// into: 64 megapixels, 256 MiB — a 48- or 50-megapixel photo from a
/// phone's camera, but no picture that only pretends to be one.
const int maxOpenedImagePixels = 1 << 26;

/// Overflow-safe check for whether [width] × [height] exceeds [maxPixels] or
/// has non-positive dimensions.
bool imageDimensionsExceedMaxPixels(int width, int height, int maxPixels) =>
    width <= 0 ||
    height <= 0 ||
    maxPixels <= 0 ||
    width > maxPixels ||
    height > maxPixels ~/ width;

/// Computes target decode dimensions guaranteed to fit within [maxTargetPixels]
/// using the codec's true post-EXIF-orientation [width] and [height].
ui.TargetImageSize boundedTargetImageSize({
  required int width,
  required int height,
  required int? requestedWidth,
  required int? requestedHeight,
  required int maxTargetPixels,
}) {
  final int effectiveWidth;
  final int effectiveHeight;
  if (requestedWidth != null && requestedHeight != null) {
    effectiveWidth = requestedWidth;
    effectiveHeight = requestedHeight;
  } else if (requestedWidth != null) {
    effectiveWidth = requestedWidth;
    effectiveHeight = (height * (requestedWidth / width)).ceil();
  } else if (requestedHeight != null) {
    effectiveHeight = requestedHeight;
    effectiveWidth = (width * (requestedHeight / height)).ceil();
  } else {
    effectiveWidth = width;
    effectiveHeight = height;
  }
  if (!imageDimensionsExceedMaxPixels(
    effectiveWidth,
    effectiveHeight,
    maxTargetPixels,
  )) {
    return ui.TargetImageSize(width: requestedWidth, height: requestedHeight);
  }
  int divisor = 2;
  while (true) {
    final int scaledW = math.max(1, (width * 0.98 / divisor).floor());
    final int scaledH = math.max(1, (height * 0.98 / divisor).floor());
    if (!imageDimensionsExceedMaxPixels(scaledW, scaledH, maxTargetPixels) ||
        (scaledW == 1 && scaledH == 1)) {
      return ui.TargetImageSize(width: scaledW, height: scaledH);
    }
    divisor *= 2;
  }
}

/// Why [BoundedImage] refused a picture: it declares more pixels than it may
/// decode into.
class ImageTooLargeException implements Exception {
  const ImageTooLargeException(this.width, this.height);

  final int width;
  final int height;

  @override
  String toString() => 'ImageTooLargeException: $width × $height pixels';
}

/// [inner], refused with an [ImageTooLargeException] — reported like any
/// picture that cannot be decoded — when it declares more than [maxPixels]
/// pixels.
///
/// The size is checked where the decoder has read it from the header and
/// before it allocates anything for the pixels, so a refused picture costs
/// no more than its file. To decode at a smaller size, wrap a
/// [ResizeImage], never the other way round ([boundedMemoryImage]).
@immutable
class BoundedImage extends ImageProvider<BoundedImageKey> {
  const BoundedImage(
    this.inner, {
    this.maxPixels = maxDecodedImagePixels,
    this.maxTargetPixels,
  });

  final ImageProvider inner;
  final int maxPixels;
  final int? maxTargetPixels;

  @override
  Future<BoundedImageKey> obtainKey(ImageConfiguration configuration) {
    // As ResizeImage does: a key the inner provider has at once is passed
    // on at once, so a cached picture shows in the first frame.
    Completer<BoundedImageKey>? completer;
    SynchronousFuture<BoundedImageKey>? result;
    inner.obtainKey(configuration).then(
      (Object key) {
        final BoundedImageKey bounded = BoundedImageKey._(
          key,
          maxPixels,
          maxTargetPixels,
        );
        if (completer == null) {
          result = SynchronousFuture<BoundedImageKey>(bounded);
        } else {
          completer.complete(bounded);
        }
      },
      onError: (Object error, StackTrace stack) =>
          completer?.completeError(error, stack),
    );
    if (result case final SynchronousFuture<BoundedImageKey> key?) return key;
    completer = Completer<BoundedImageKey>();
    return completer.future;
  }

  @override
  ImageStreamCompleter loadImage(
    BoundedImageKey key,
    ImageDecoderCallback decode,
  ) {
    Future<ui.Codec> bounded(
      ui.ImmutableBuffer buffer, {
      ui.TargetImageSizeCallback? getTargetSize,
    }) => decode(
      buffer,
      getTargetSize: (int width, int height) {
        if (imageDimensionsExceedMaxPixels(width, height, maxPixels)) {
          throw ImageTooLargeException(width, height);
        }
        final ui.TargetImageSize requested =
            getTargetSize?.call(width, height) ?? const ui.TargetImageSize();
        final int? targetLimit = maxTargetPixels;
        if (targetLimit == null) return requested;
        return boundedTargetImageSize(
          width: width,
          height: height,
          requestedWidth: requested.width,
          requestedHeight: requested.height,
          maxTargetPixels: targetLimit,
        );
      },
    );

    return inner.loadImage(key._inner, bounded);
  }

  @override
  bool operator ==(Object other) =>
      other is BoundedImage &&
      other.inner == inner &&
      other.maxPixels == maxPixels &&
      other.maxTargetPixels == maxTargetPixels;

  @override
  int get hashCode => Object.hash(inner, maxPixels, maxTargetPixels);

  @override
  String toString() =>
      '${objectRuntimeType(this, 'BoundedImage')}($inner, maxPixels: $maxPixels, maxTargetPixels: $maxTargetPixels)';
}

/// The cache key of a [BoundedImage]: its inner provider's key and the
/// limit, so the same picture under a different limit is decided anew.
@immutable
class BoundedImageKey {
  const BoundedImageKey._(this._inner, this._maxPixels, this._maxTargetPixels);

  final Object _inner;
  final int _maxPixels;
  final int? _maxTargetPixels;

  @override
  bool operator ==(Object other) =>
      other is BoundedImageKey &&
      other._inner == _inner &&
      other._maxPixels == _maxPixels &&
      other._maxTargetPixels == _maxTargetPixels;

  @override
  int get hashCode => Object.hash(_inner, _maxPixels, _maxTargetPixels);
}

/// The most pixels a JPEG or WebP opened on purpose may declare: 256
/// megapixels — a 108- or 200-megapixel photo from a phone's camera. It is
/// decoded at half its size, or less, within [maxOpenedImagePixels]
/// ([openedImage]).
const int maxScaledOpenedImagePixels = 1 << 28;

/// [bytes], a picture the user opens on purpose, as an image that decodes
/// into at most [maxOpenedImagePixels] pixels.
///
/// A JPEG or WebP that declares more, up to [maxScaledOpenedImagePixels], is
/// decoded at a power-of-two fraction of its size that fits: the decoder
/// reads these straight at that size ([encodedImageDecodesScaled]). It is
/// asked for a little less than the fraction, which it rounds up to the
/// fraction itself. A picture of any other format is decoded whole, so it is
/// refused beyond the limit.
ImageProvider openedImage(Uint8List bytes) {
  final ({int width, int height})? size = encodedImageSize(bytes);
  if (size == null ||
      !imageDimensionsExceedMaxPixels(
        size.width,
        size.height,
        maxOpenedImagePixels,
      ) ||
      imageDimensionsExceedMaxPixels(
        size.width,
        size.height,
        maxScaledOpenedImagePixels,
      ) ||
      !encodedImageDecodesScaled(bytes)) {
    return boundedMemoryImage(bytes, maxPixels: maxOpenedImagePixels);
  }
  final int pixels = size.width * size.height;
  int divisor = 2;
  while (pixels > maxOpenedImagePixels * divisor * divisor) {
    divisor *= 2;
  }
  return boundedMemoryImage(
    bytes,
    cacheWidth: (size.width * 0.98 / divisor).floor(),
    maxPixels: maxScaledOpenedImagePixels,
    maxTargetPixels: maxOpenedImagePixels,
  );
}

/// [bytes] as a picture of at most [maxPixels] pixels, decoded at
/// [cacheWidth] × [cacheHeight] when given — what `Image.memory` would show
/// for bytes from someone else.
ImageProvider boundedMemoryImage(
  Uint8List bytes, {
  int? cacheWidth,
  int? cacheHeight,
  int maxPixels = maxDecodedImagePixels,
  int? maxTargetPixels,
}) => BoundedImage(
  ResizeImage.resizeIfNeeded(cacheWidth, cacheHeight, MemoryImage(bytes)),
  maxPixels: maxPixels,
  maxTargetPixels: maxTargetPixels,
);
