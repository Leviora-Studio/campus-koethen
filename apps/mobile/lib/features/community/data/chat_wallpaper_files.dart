// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../domain/chat_look.dart';

/// Own chat wallpapers as files on this device. They never leave it: no
/// upload, no backend, no Talk. File names are random, so neither the name
/// nor the folder tells which chat uses a picture; that mapping lives in
/// the encrypted Talk cache.
abstract interface class ChatWallpaperFiles {
  /// Keeps [bytes] and returns the new file's id.
  Future<String> save(Uint8List bytes);

  ImageProvider image(String id);

  /// Deletes every own wallpaper except [ids].
  Future<void> keepOnly(Set<String> ids);
}

class DeviceChatWallpaperFiles implements ChatWallpaperFiles {
  DeviceChatWallpaperFiles();

  Directory? _dir;

  Future<Directory> _folder() async {
    final Directory dir =
        _dir ??
        Directory(
          '${(await getApplicationSupportDirectory()).path}/'
          'chat_wallpapers',
        );
    _dir = dir;
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  File _file(Directory dir, String id) => File('${dir.path}/$id.jpg');

  @override
  Future<String> save(Uint8List bytes) async {
    final Directory dir = await _folder();
    final Random random = Random.secure();
    final String id = <String>[
      for (int i = 0; i < 16; i++)
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
    await _file(dir, id).writeAsBytes(bytes, flush: true);
    return id;
  }

  @override
  ImageProvider image(String id) {
    // Known once a picture was saved or listed; before that the folder is
    // resolved synchronously from the cached path.
    final Directory? dir = _dir;
    if (dir == null || !isCustomWallpaperId(id)) {
      return const _MissingWallpaper();
    }
    return FileImage(_file(dir, id));
  }

  /// Resolves the folder early, so [image] works from the first frame.
  Future<void> prepare() => _folder();

  @override
  Future<void> keepOnly(Set<String> ids) async {
    final Directory dir = await _folder();
    await for (final FileSystemEntity e in dir.list()) {
      final String name = e.uri.pathSegments.last;
      final String id = name.endsWith('.jpg')
          ? name.substring(0, name.length - 4)
          : name;
      if (!ids.contains(id)) {
        try {
          await e.delete();
        } catch (_) {
          // Tried again at the next clean-up.
        }
      }
    }
  }
}

/// Stands in where an own picture is gone; the chat then shows its plain
/// background (the image fails and the widget falls back).
class _MissingWallpaper extends ImageProvider<_MissingWallpaper> {
  const _MissingWallpaper();

  @override
  Future<_MissingWallpaper> obtainKey(ImageConfiguration configuration) =>
      Future<_MissingWallpaper>.value(this);

  @override
  ImageStreamCompleter loadImage(
    _MissingWallpaper key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(
    Future<ImageInfo>.error(StateError('wallpaper missing')),
  );
}

/// Lets the person choose a picture from the gallery.
abstract interface class ChatWallpaperPicker {
  /// The chosen picture, already scaled down, or `null` when cancelled.
  Future<Uint8List?> pick();
}

class GalleryChatWallpaperPicker implements ChatWallpaperPicker {
  const GalleryChatWallpaperPicker();

  @override
  Future<Uint8List?> pick() async {
    // Scaled and re-encoded by the platform: a wallpaper needs no more than
    // a large phone screen, and a smaller file loads faster.
    final XFile? file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1440,
      maxHeight: 2560,
      imageQuality: 85,
      requestFullMetadata: false,
    );
    return file?.readAsBytes();
  }
}
