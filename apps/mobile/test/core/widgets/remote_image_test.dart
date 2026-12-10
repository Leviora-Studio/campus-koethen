// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:cached_network_image/cached_network_image.dart';
import 'package:campus_koethen/core/widgets/remote_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// One image, kept as the very same widget instance across pumps, so a
/// rebuild can only come from a dependency and not from a new widget.
const Widget _image = SizedBox(
  width: 300,
  height: 200,
  child: RemoteImage(url: '/v1/media/uploads/artikel.png'),
);

Widget _app({double devicePixelRatio = 2, double textScale = 1}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(
      devicePixelRatio: devicePixelRatio,
      textScaler: TextScaler.linear(textScale),
    ),
    child: const Scaffold(body: Center(child: _image)),
  ),
);

CachedNetworkImage _imageOf(WidgetTester tester) =>
    tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage));

void main() {
  group('RemoteImage', () {
    testWidgets('decodes at the size it is painted at', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_app());

      // 300 logical pixels wide at a ratio of 2.
      expect(_imageOf(tester).memCacheWidth, 600);
    });

    testWidgets('follows a change of the pixel ratio', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_app());
      await tester.pumpWidget(_app(devicePixelRatio: 4));

      expect(_imageOf(tester).memCacheWidth, 1200);
    });

    testWidgets('is left alone when something else about the media query '
        'changes', (WidgetTester tester) async {
      // The news feed can have several images on screen. Reading the whole
      // `MediaQueryData` rebuilt every one of them whenever the text scale,
      // the safe areas or the orientation changed — none of which affects how
      // large the image is decoded.
      await tester.pumpWidget(_app());
      final CachedNetworkImage before = _imageOf(tester);

      await tester.pumpWidget(_app(textScale: 2));

      expect(
        identical(_imageOf(tester), before),
        isTrue,
        reason: 'a text scale change must not rebuild the image',
      );
    });

    testWidgets('an unusable aspect ratio is treated as none', (
      WidgetTester tester,
    ) async {
      // An image published with a width of 0 gave a ratio of 0: the frame
      // asserted, and the decode height became infinite.
      for (final double ratio in <double>[0, -1, double.infinity, double.nan]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 300,
                  child: RemoteImage(
                    url: '/v1/media/uploads/artikel.png',
                    aspectRatio: ratio,
                  ),
                ),
              ),
            ),
          ),
        );

        expect(tester.takeException(), isNull, reason: '$ratio');
        expect(find.byType(AspectRatio), findsNothing, reason: '$ratio');
        expect(_imageOf(tester).memCacheHeight, isNull, reason: '$ratio');
      }
    });

    testWidgets('clamps extreme aspect ratios and decode dimensions', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(devicePixelRatio: 3),
            child: const Scaffold(
              body: Center(
                child: SizedBox(
                  width: 400,
                  child: RemoteImage(
                    url: '/v1/media/uploads/artikel.png',
                    aspectRatio: 0.0001,
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      final AspectRatio box = tester.widget<AspectRatio>(
        find.byType(AspectRatio),
      );
      expect(box.aspectRatio, greaterThanOrEqualTo(0.25));
      expect(_imageOf(tester).memCacheWidth, lessThanOrEqualTo(4096));
      expect(_imageOf(tester).memCacheHeight, lessThanOrEqualTo(4096));
    });
  });
}
