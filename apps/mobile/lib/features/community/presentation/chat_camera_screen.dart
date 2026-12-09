// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:app_settings/app_settings.dart';
import 'package:camera/camera.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../l10n/l10n.dart';

/// How the chat camera was left.
sealed class ChatCameraResult {
  const ChatCameraResult();
}

/// A photo was taken; it waits in the composer like a picked one.
final class ChatCameraShot extends ChatCameraResult {
  const ChatCameraShot(this.file);

  final XFile file;
}

/// The gallery button: choose photos already on the device instead.
final class ChatCameraGallery extends ChatCameraResult {
  const ChatCameraGallery();
}

/// Opens the chat camera; `null` when it was closed without a photo.
typedef ChatCameraOpener = Future<ChatCameraResult?> Function(
  BuildContext context,
);

Future<ChatCameraResult?> openChatCamera(BuildContext context) =>
    Navigator.of(context).push<ChatCameraResult>(
      MaterialPageRoute<ChatCameraResult>(
        fullscreenDialog: true,
        builder: (BuildContext _) => const ChatCameraScreen(),
      ),
    );

final Provider<ChatCameraOpener> chatCameraOpenerProvider =
    Provider<ChatCameraOpener>((Ref ref) => openChatCamera);

/// The chat's own camera, as in other messengers: the photo library is one
/// tap away (bottom left), so a photo already taken can be sent without
/// closing the camera first. The system camera screen offers no such way.
///
/// Photos only, no audio. The picture stays on the device until the person
/// sends it from the composer; the location check there applies as for any
/// photo.
class ChatCameraScreen extends StatefulWidget {
  const ChatCameraScreen({this.cameras = availableCameras, super.key});

  /// The device's cameras; replaceable in tests.
  final Future<List<CameraDescription>> Function() cameras;

  @override
  State<ChatCameraScreen> createState() => _ChatCameraScreenState();
}

class _ChatCameraScreenState extends State<ChatCameraScreen>
    with WidgetsBindingObserver {
  List<CameraDescription> _cameras = const <CameraDescription>[];
  int _index = 0;
  CameraController? _controller;
  FlashMode _flash = FlashMode.off;
  bool _failed = false;
  bool _taking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_start());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_controller?.dispose());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The camera is released while the app is in the background and opened
    // again on return, as the platforms expect.
    final CameraController? controller = _controller;
    if (state == AppLifecycleState.inactive) {
      _controller = null;
      if (mounted) setState(() {});
      unawaited(controller?.dispose());
    } else if (state == AppLifecycleState.resumed &&
        controller == null &&
        _cameras.isNotEmpty) {
      unawaited(_open(_cameras[_index]));
    }
  }

  Future<void> _start() async {
    try {
      final List<CameraDescription> cameras = await widget.cameras();
      if (!mounted) return;
      if (cameras.isEmpty) {
        setState(() => _failed = true);
        return;
      }
      final int back = cameras.indexWhere(
        (CameraDescription c) => c.lensDirection == CameraLensDirection.back,
      );
      _cameras = cameras;
      _index = back < 0 ? 0 : back;
      await _open(cameras[_index]);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _open(CameraDescription camera) async {
    final CameraController controller = CameraController(
      camera,
      ResolutionPreset.high,
      enableAudio: false,
    );
    try {
      await controller.initialize();
      await controller.setFlashMode(_flash).catchError((Object _) {});
    } catch (_) {
      await controller.dispose();
      if (mounted) setState(() => _failed = true);
      return;
    }
    if (!mounted) {
      await controller.dispose();
      return;
    }
    final CameraController? old = _controller;
    setState(() {
      _controller = controller;
      _failed = false;
    });
    await old?.dispose();
  }

  Future<void> _switch() async {
    if (_cameras.length < 2) return;
    _index = (_index + 1) % _cameras.length;
    await _open(_cameras[_index]);
  }

  Future<void> _cycleFlash() async {
    final FlashMode next = switch (_flash) {
      FlashMode.off => FlashMode.auto,
      FlashMode.auto => FlashMode.always,
      _ => FlashMode.off,
    };
    setState(() => _flash = next);
    try {
      await _controller?.setFlashMode(next);
    } catch (_) {
      // A camera without a flash simply keeps taking photos without one.
    }
  }

  Future<void> _take() async {
    final CameraController? controller = _controller;
    if (controller == null || _taking) return;
    setState(() => _taking = true);
    try {
      final XFile shot = await controller.takePicture();
      if (mounted) Navigator.of(context).pop(ChatCameraShot(shot));
    } catch (_) {
      if (mounted) setState(() => _taking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // A camera is dark whatever the app's theme, so the picture is judged
    // against black and the controls read on top of it.
    return Theme(
      data: AppTheme.dark(),
      child: Builder(builder: _build),
    );
  }

  Widget _build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    final CameraController? controller = _controller;
    final bool ready = controller != null && controller.value.isInitialized;

    final Widget preview;
    if (ready) {
      preview = ClipRect(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            width: controller.value.previewSize?.height ?? 1,
            height: controller.value.previewSize?.width ?? 1,
            child: CameraPreview(controller),
          ),
        ),
      );
    } else if (_failed) {
      preview = Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                l10n.communityCameraUnavailable,
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.textPrimary),
              ),
              const SizedBox(height: AppSpacing.md),
              OutlinedButton(
                onPressed: AppSettings.openAppSettings,
                child: Text(l10n.moreSettings),
              ),
            ],
          ),
        ),
      );
    } else {
      preview = const SizedBox.expand();
    }

    final (IconData flashIcon, String flashLabel) = switch (_flash) {
      FlashMode.off => (AppIcons.bolt_off, l10n.communityCameraFlashOff),
      FlashMode.auto => (AppIcons.bolt_outlined, l10n.communityCameraFlashAuto),
      _ => (AppIcons.bolt_filled, l10n.communityCameraFlashOn),
    };

    return Scaffold(
      backgroundColor: colors.background,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          preview,
          SafeArea(
            child: Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  child: Row(
                    children: <Widget>[
                      _RoundButton(
                        icon: AppIcons.close,
                        tooltip: l10n.actionClose,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      const Spacer(),
                      if (ready &&
                          controller.description.lensDirection !=
                              CameraLensDirection.front)
                        _RoundButton(
                          icon: flashIcon,
                          tooltip: flashLabel,
                          onPressed: _cycleFlash,
                        ),
                    ],
                  ),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.xl,
                    AppSpacing.md,
                    AppSpacing.xl,
                    AppSpacing.xl,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      _RoundButton(
                        icon: AppIcons.image_outlined,
                        tooltip: l10n.communityCameraGallery,
                        onPressed: () =>
                            Navigator.of(context)
                                .pop(const ChatCameraGallery()),
                      ),
                      if (ready)
                        _Shutter(
                          tooltip: l10n.communityTakePhoto,
                          busy: _taking,
                          onPressed: _take,
                        )
                      else
                        const SizedBox(width: AppSizes.minTouchTarget),
                      if (ready && _cameras.length > 1)
                        _RoundButton(
                          icon: AppIcons.camera_rotate,
                          tooltip: l10n.communityCameraSwitch,
                          onPressed: _switch,
                        )
                      else
                        const SizedBox(width: AppSizes.minTouchTarget),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A control over the picture: a dark disc so it reads on any scene.
class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      iconSize: AppSizes.icon,
      constraints: const BoxConstraints.tightFor(
        width: AppSizes.minTouchTarget + AppSpacing.sm,
        height: AppSizes.minTouchTarget + AppSpacing.sm,
      ),
      style: IconButton.styleFrom(
        backgroundColor: colors.background.withValues(alpha: 0.6),
        foregroundColor: colors.textPrimary,
      ),
      icon: Icon(icon),
    );
  }
}

/// The shutter: a large ring, as on any camera.
class _Shutter extends StatelessWidget {
  const _Shutter({
    required this.tooltip,
    required this.busy,
    required this.onPressed,
  });

  final String tooltip;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    const double size = AppSizes.minTouchTarget * 1.5;
    return Semantics(
      button: true,
      child: Tooltip(
        message: tooltip,
        child: InkResponse(
          onTap: busy ? null : onPressed,
          radius: size / 2,
          child: Container(
            width: size,
            height: size,
            padding: const EdgeInsets.all(AppSpacing.xs),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: colors.textPrimary, width: 4),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: busy ? colors.textSecondary : colors.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
