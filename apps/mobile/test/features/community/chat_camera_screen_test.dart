// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:camera/camera.dart';
import 'package:campus_koethen/features/community/presentation/chat_camera_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/pump_app.dart';

void main() {
  late List<Object?> popped;

  Future<void> open(
    WidgetTester tester,
    Future<List<CameraDescription>> Function() cameras,
  ) async {
    popped = <Object?>[];
    await pumpScreen(
      tester,
      Builder(
        builder: (BuildContext context) => Center(
          child: TextButton(
            onPressed: () async => popped.add(
              await Navigator.of(context).push<ChatCameraResult>(
                MaterialPageRoute<ChatCameraResult>(
                  fullscreenDialog: true,
                  builder: (BuildContext _) =>
                      ChatCameraScreen(cameras: cameras),
                ),
              ),
            ),
            child: const Text('Demo öffnen'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Demo öffnen'));
    await tester.pumpAndSettle();
  }

  testWidgets('the gallery is one tap away from the camera', (
    WidgetTester tester,
  ) async {
    await open(tester, () async => const <CameraDescription>[]);

    final Finder gallery = find.byTooltip('Aus der Galerie wählen');
    expect(gallery, findsOneWidget);
    expect(tester.getSize(gallery).height, greaterThanOrEqualTo(48));
    await tester.tap(gallery);
    await tester.pumpAndSettle();

    expect(popped.single, isA<ChatCameraGallery>());
  });

  testWidgets('without a camera it says so and still offers the gallery', (
    WidgetTester tester,
  ) async {
    await open(
      tester,
      () async => throw CameraException('CameraAccessDenied', 'demo'),
    );

    expect(
      find.text(
        'Die Kamera ist nicht verfügbar. Prüfe den Kamerazugriff in den '
        'Einstellungen.',
      ),
      findsOneWidget,
    );
    expect(find.byTooltip('Aus der Galerie wählen'), findsOneWidget);
    // Nothing to take a photo with: no shutter.
    expect(find.byTooltip('Foto aufnehmen'), findsNothing);
  });

  testWidgets('closing takes nothing', (WidgetTester tester) async {
    await open(tester, () async => const <CameraDescription>[]);

    await tester.tap(find.byTooltip('Schließen'));
    await tester.pumpAndSettle();

    expect(popped, <Object?>[null]);
  });
}
