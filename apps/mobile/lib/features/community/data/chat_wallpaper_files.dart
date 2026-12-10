// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' show Codec, ImmutableBuffer;

import 'package:flutter/painting.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/storage/backup_exclusion.dart';
import '../domain/chat_look.dart';

/// Own chat wallpapers as files on this device. They never leave it: no
/// upload, no backend, no Talk, and no device backup. File names are random,
/// so neither the name nor the folder tells which chat uses a picture; that
/// mapping lives in the encrypted Talk cache.
abstract interface class ChatWallpaperFiles {
  /// Keeps [bytes] and returns the new file's id.
  Future<String> save(Uint8List bytes);

  ImageProvider image(String id);

  /// Deletes every own wallpaper except [ids].
  Future<void> keepOnly(Set<String> ids);
}

class DeviceChatWallpaperFiles implements ChatWallpaperFiles {
  DeviceChatWallpaperFiles({
    this._supportDirectory = getApplicationSupportDirectory,
    this._backupExclusion = const BackupExclusion(),
  });

  final Future<Directory> Function() _supportDirectory;
  final BackupExclusion _backupExclusion;

  Directory? _dir;
  bool _excluded = false;

  /// The folder, kept out of the iOS backup. The pictures went into the
  /// iCloud and computer backups; without the encrypted mapping, whose key
  /// stays on this device, they are of no use anywhere else, only a copy of
  /// private photos.
  ///
  /// A picture is written only into an excluded folder ([mustBeExcluded]).
  /// Showing or tidying the pictures already there does not wait for it.
  Future<Directory> _folder({bool mustBeExcluded = false}) async {
    final Directory dir =
        _dir ??
        Directory('${(await _supportDirectory()).path}/chat_wallpapers');
    _dir = dir;
    if (!await dir.exists()) await dir.create(recursive: true);
    if (!_excluded) {
      try {
        await _backupExclusion.exclude(dir);
        _excluded = true;
      } catch (_) {
        if (mustBeExcluded) rethrow;
      }
    }
    return dir;
  }

  File _file(Directory dir, String id) => File('${dir.path}/$id.jpg');

  @override
  Future<String> save(Uint8List bytes) async {
    final Directory dir = await _folder(mustBeExcluded: true);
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
    if (!isCustomWallpaperId(id)) return const _MissingWallpaper();
    return _WallpaperFileImage(id, this);
  }

  @override
  Future<void> keepOnly(Set<String> ids) async {
    final Directory dir =
        _dir ??
        Directory('${(await _supportDirectory()).path}/chat_wallpapers');
    if (ids.isEmpty && !await dir.exists()) return;
    final Directory ready = await _folder();
    await for (final FileSystemEntity e in ready.list()) {
      final String name = e.uri.pathSegments.last;
      final String id = name.endsWith('.jpg')
          ? name.substring(0, name.length - 4)
          : name;
      if (!ids.contains(id)) {
        await e.delete();
      }
    }
  }
}

/// An own picture by id. The folder is found when the image is first
/// needed, so it works from the first frame without preparing anything.
class _WallpaperFileImage extends ImageProvider<FileImage> {
  const _WallpaperFileImage(this.id, this.files);

  final String id;
  final DeviceChatWallpaperFiles files;

  @override
  Future<FileImage> obtainKey(ImageConfiguration configuration) async =>
      FileImage(files._file(await files._folder(), id));

  @override
  ImageStreamCompleter loadImage(FileImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(
        codec: _decode(key.file, decode),
        scale: key.scale,
      );

  static Future<Codec> _decode(File file, ImageDecoderCallback decode) async {
    // A missing or empty file fails here, and the chat keeps its plain
    // background.
    if (await file.length() == 0) throw StateError('wallpaper empty');
    return decode(await ImmutableBuffer.fromFilePath(file.path));
  }

  @override
  bool operator ==(Object other) =>
      other is _WallpaperFileImage &&
      other.id == id &&
      identical(other.files, files);

  @override
  int get hashCode => Object.hash(id, files);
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
