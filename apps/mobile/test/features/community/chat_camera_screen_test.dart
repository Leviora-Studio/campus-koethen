// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:math' show Point;

import 'package:camera_platform_interface/camera_platform_interface.dart';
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

  testWidgets(
    'resuming after inactive interrupted initial camera discovery retries discovery',
    (WidgetTester tester) async {
      final Completer<List<CameraDescription>> first =
          Completer<List<CameraDescription>>();
      int calls = 0;

      await pumpScreen(
        tester,
        ChatCameraScreen(
          cameras: () {
            calls++;
            if (calls == 1) return first.future;
            return Future<List<CameraDescription>>.value(
              const <CameraDescription>[],
            );
          },
        ),
      );
      await tester.pump();
      expect(calls, 1);

      // App becomes inactive while initial `cameras()` is still pending.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      first.complete(const <CameraDescription>[]);
      await tester.pump();

      // Resuming must retry discovery instead of leaving the screen blank.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(calls, 2);
      expect(
        find.text(
          'Die Kamera ist nicht verfügbar. Prüfe den Kamerazugriff in den '
          'Einstellungen.',
        ),
        findsOneWidget,
      );
    },
  );

  group('focus', () {
    late _FakeCameraPlatform platform;
    late CameraPlatform original;

    setUp(() {
      original = CameraPlatform.instance;
      platform = _FakeCameraPlatform();
      CameraPlatform.instance = platform;
    });

    tearDown(() => CameraPlatform.instance = original);

    Future<void> openPortrait(
      WidgetTester tester, {
      List<CameraDescription> cameras = const <CameraDescription>[_backWide],
    }) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpScreen(tester, ChatCameraScreen(cameras: () async => cameras));
      await tester.pumpAndSettle();
    }

    testWidgets('continuous autofocus is on as soon as the camera opens', (
      WidgetTester tester,
    ) async {
      // The iOS plugin reports "auto" but never applies it when the session
      // starts, so the picture stayed blurred until something set it.
      await openPortrait(tester);

      expect(platform.calls, contains('focusMode:FocusMode.auto'));
      expect(platform.calls, contains('exposureMode:ExposureMode.auto'));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a tap on the picture focuses there and marks the spot', (
      WidgetTester tester,
    ) async {
      await openPortrait(tester);

      await tester.tapAt(const Offset(200, 400));
      await tester.pump();

      expect(platform.focusPoints.single.x, closeTo(0.5, 0.01));
      expect(platform.focusPoints.single.y, closeTo(0.5, 0.01));
      expect(platform.exposurePoints, hasLength(1));
      final Finder mark = find.byKey(chatCameraFocusMarkKey);
      expect(mark, findsOneWidget);
      expect(tester.getCenter(mark), const Offset(200, 400));

      // The mark goes once the camera had time to focus.
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(mark, findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('tapping a control does not refocus', (
      WidgetTester tester,
    ) async {
      await openPortrait(tester);

      await tester.tap(find.byTooltip('Blitz: aus'));
      await tester.pump();

      expect(platform.focusPoints, isEmpty);
      expect(find.byKey(chatCameraFocusMarkKey), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a camera without focus or exposure points ignores taps', (
      WidgetTester tester,
    ) async {
      platform.pointsSupported = false;
      await openPortrait(tester);

      await tester.tapAt(const Offset(200, 400));
      await tester.pump();

      expect(platform.focusPoints, isEmpty);
      expect(platform.exposurePoints, isEmpty);
      expect(find.byKey(chatCameraFocusMarkKey), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('switching toggles between the main back and front camera', (
      WidgetTester tester,
    ) async {
      // An iPhone with three back lenses reports each one: the switch went
      // through telephoto and ultra wide before reaching the front camera,
      // and the telephoto lens cannot focus on anything close.
      await openPortrait(
        tester,
        cameras: const <CameraDescription>[
          _backTele,
          _backWide,
          _backUltraWide,
          _front,
        ],
      );
      expect(platform.created, <String>['back-wide']);

      await tester.tap(find.byTooltip('Kamera wechseln'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Kamera wechseln'));
      await tester.pumpAndSettle();

      expect(platform.created, <String>['back-wide', 'front', 'back-wide']);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('cameraPointForTap', () {
    test('the centre of the screen is the centre of the picture', () {
      expect(
        cameraPointForTap(
          const Offset(200, 400),
          viewport: const Size(400, 800),
          preview: const Size(1080, 1920),
        ),
        const Offset(0.5, 0.5),
      );
    });

    test('accounts for the part of the picture cut off at the sides', () {
      // 1080 × 1920 covering 400 × 800 is scaled to 450 × 800: 25 points
      // of the picture are cut off left and right.
      final Offset point = cameraPointForTap(
        const Offset(0, 400),
        viewport: const Size(400, 800),
        preview: const Size(1080, 1920),
      );
      expect(point.dx, closeTo(25 / 450, 1e-9));
      expect(point.dy, closeTo(0.5, 1e-9));
    });

    test('accounts for the part cut off at top and bottom', () {
      // 1080 × 1920 covering 600 × 800 is scaled to 600 × 1066.7.
      final Offset point = cameraPointForTap(
        const Offset(300, 0),
        viewport: const Size(600, 800),
        preview: const Size(1080, 1920),
      );
      expect(point.dx, closeTo(0.5, 1e-9));
      expect(point.dy, closeTo((1066.666666 - 800) / 2 / 1066.666666, 1e-6));
    });

    test('stays within the picture', () {
      final Offset point = cameraPointForTap(
        const Offset(-10, 900),
        viewport: const Size(400, 800),
        preview: const Size(1080, 1920),
      );
      expect(point.dx, inInclusiveRange(0, 1));
      expect(point.dy, 1);
    });
  });

  group('chatCameraLenses', () {
    test('keeps the main lens per side, back first', () {
      expect(
        chatCameraLenses(const <CameraDescription>[
          _front,
          _backUltraWide,
          _backWide,
          _backTele,
        ]).map((CameraDescription c) => c.name),
        <String>['back-wide', 'front'],
      );
    });

    test('takes the first lens of a side whose type is unknown', () {
      // Android reports no lens types.
      expect(
        chatCameraLenses(const <CameraDescription>[
          CameraDescription(
            name: '0',
            lensDirection: CameraLensDirection.back,
            sensorOrientation: 90,
          ),
          CameraDescription(
            name: '2',
            lensDirection: CameraLensDirection.back,
            sensorOrientation: 90,
          ),
          CameraDescription(
            name: '1',
            lensDirection: CameraLensDirection.front,
            sensorOrientation: 270,
          ),
        ]).map((CameraDescription c) => c.name),
        <String>['0', '1'],
      );
    });
  });
}

const CameraDescription _backWide = CameraDescription(
  name: 'back-wide',
  lensDirection: CameraLensDirection.back,
  sensorOrientation: 90,
  lensType: CameraLensType.wide,
);
const CameraDescription _backTele = CameraDescription(
  name: 'back-tele',
  lensDirection: CameraLensDirection.back,
  sensorOrientation: 90,
  lensType: CameraLensType.telephoto,
);
const CameraDescription _backUltraWide = CameraDescription(
  name: 'back-ultra-wide',
  lensDirection: CameraLensDirection.back,
  sensorOrientation: 90,
  lensType: CameraLensType.ultraWide,
);
const CameraDescription _front = CameraDescription(
  name: 'front',
  lensDirection: CameraLensDirection.front,
  sensorOrientation: 270,
  lensType: CameraLensType.wide,
);

/// A camera that opens at once and records what the screen asks of it.
class _FakeCameraPlatform extends CameraPlatform {
  final List<String> calls = <String>[];
  final List<String> created = <String>[];
  final List<Point<double>> focusPoints = <Point<double>>[];
  final List<Point<double>> exposurePoints = <Point<double>>[];
  bool pointsSupported = true;

  final StreamController<CameraInitializedEvent> _initialized =
      StreamController<CameraInitializedEvent>.broadcast();
  int _nextId = 0;

  @override
  Future<int> createCameraWithSettings(
    CameraDescription cameraDescription,
    MediaSettings? mediaSettings,
  ) async {
    created.add(cameraDescription.name);
    return ++_nextId;
  }

  @override
  Future<void> initializeCamera(
    int cameraId, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async {
    _initialized.add(
      CameraInitializedEvent(
        cameraId,
        1920,
        1080,
        ExposureMode.auto,
        pointsSupported,
        FocusMode.auto,
        pointsSupported,
      ),
    );
  }

  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int cameraId) =>
      _initialized.stream.where(
        (CameraInitializedEvent e) => e.cameraId == cameraId,
      );

  // Neither ever fires: an empty stream would fail the controller's `first`.
  @override
  Stream<CameraErrorEvent> onCameraError(int cameraId) =>
      StreamController<CameraErrorEvent>().stream;

  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() =>
      StreamController<DeviceOrientationChangedEvent>().stream;

  @override
  Widget buildPreview(int cameraId) => const SizedBox.expand();

  @override
  Future<void> setFlashMode(int cameraId, FlashMode mode) async =>
      calls.add('flashMode:$mode');

  @override
  Future<void> setFocusMode(int cameraId, FocusMode mode) async =>
      calls.add('focusMode:$mode');

  @override
  Future<void> setExposureMode(int cameraId, ExposureMode mode) async =>
      calls.add('exposureMode:$mode');

  @override
  Future<void> setFocusPoint(int cameraId, Point<double>? point) async =>
      focusPoints.add(point!);

  @override
  Future<void> setExposurePoint(int cameraId, Point<double>? point) async =>
      exposurePoints.add(point!);

  @override
  Future<void> dispose(int cameraId) async => calls.add('dispose:$cameraId');
}
