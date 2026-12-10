// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../../../core/documents/app_document.dart';
import '../domain/talk_api.dart';

/// At most this many attachments wait for one send.
const int kMaxChatAttachments = 10;

/// The name a chosen photo or video is shared under, in the familiar camera
/// pattern (`IMG_20261205_192641.jpg`). The system photo picker hands over
/// technical names such as `image_picker_<uuid>.jpg`; the original name is
/// not available. [index] numbers several items picked at once from the
/// second one on. Videos, told apart by their extension because the picker
/// often declares no type, are named `VID_…`.
String chatMediaName(
  String original, {
  required DateTime at,
  required int index,
}) {
  final int dot = original.lastIndexOf('.');
  final String extension = dot > 0 && dot < original.length - 1
      ? original.substring(dot).toLowerCase()
      : '';
  final String stamp = DateFormat('yyyyMMdd_HHmmss').format(at);
  final String number = index == 0 ? '' : '_${index + 1}';
  final bool video = _videoExtensions.contains(extension);
  return '${video ? 'VID' : 'IMG'}_$stamp$number$extension';
}

const Set<String> _videoExtensions = <String>{
  '.mov',
  '.mp4',
  '.m4v',
  '.3gp',
  '.webm',
  '.mkv',
};

/// A file the user chose for a chat; it is uploaded only when they send.
class TalkAttachment {
  const TalkAttachment({
    required this.file,
    this.previewPath,
    this.localPath,
    this.hasLocation = false,
    this.sendLocation = false,
    this.discard,
  });

  final TalkUploadFile file;

  /// Local path of a chosen photo (JPEG, PNG, HEIC, …), used only for the
  /// thumbnail; the platform decodes it, a failure shows the file icon.
  final String? previewPath;

  /// Where the chosen file lies on the device, to read its location.
  final String? localPath;

  /// The photo records where it was taken (GPS metadata).
  final bool hasLocation;

  /// The user chose to send the location along. Off unless they switch it
  /// on: a photo with a location is sent without it by default.
  final bool sendLocation;

  /// Removes a private temporary copy owned by the composer (e.g. a photo just
  /// captured by the chat camera) once it has been sent, removed or dropped.
  final Future<void> Function()? discard;

  bool get isImage => file.mediaType.startsWith('image/');

  /// Whether the location has to come out before the upload.
  bool get removesLocation => hasLocation && !sendLocation;

  TalkAttachment copyWith({bool? hasLocation, bool? sendLocation}) =>
      TalkAttachment(
        file: file,
        previewPath: previewPath,
        localPath: localPath,
        hasLocation: hasLocation ?? this.hasLocation,
        sendLocation: sendLocation ?? this.sendLocation,
        discard: discard,
      );
}

/// Lets the user choose chat attachments. Empty when they cancel.
abstract interface class TalkAttachmentPicker {
  /// Photos and videos from the system photo picker.
  Future<List<TalkAttachment>> pickMedia();

  /// Any files from the system file picker (Files app).
  Future<List<TalkAttachment>> pickFiles();

  /// A photo taken now with the camera; `null` when the user cancels.
  /// Throws when there is no camera or access to it was refused.
  /// A photo taken with the chat camera, ready for the composer.
  Future<TalkAttachment> photoFrom(XFile shot);
}

/// The system pickers. The photo picker gives the app only the items chosen,
/// no access to the rest of the library. Photos come from the chat's own
/// camera screen (`ChatCameraScreen`), which offers the gallery as well.
class SystemTalkAttachmentPicker implements TalkAttachmentPicker {
  const SystemTalkAttachmentPicker();

  @override
  Future<List<TalkAttachment>> pickMedia() async {
    final List<XFile> chosen = await ImagePicker().pickMultipleMedia(
      limit: kMaxChatAttachments,
      requestFullMetadata: false,
    );
    final DateTime at = DateTime.now();
    final List<TalkAttachment> result = <TalkAttachment>[];
    for (final XFile file in chosen.take(kMaxChatAttachments)) {
      result.add(
        await _attachment(
          file,
          name: chatMediaName(file.name, at: at, index: result.length),
          preview: true,
        ),
      );
    }
    return result;
  }

  @override
  Future<List<TalkAttachment>> pickFiles() async {
    final List<XFile> chosen = await openFiles(
      acceptedTypeGroups: const <XTypeGroup>[],
    );
    return <TalkAttachment>[
      for (final XFile file in chosen.take(kMaxChatAttachments))
        await _attachment(file, name: file.name, preview: false),
    ];
  }

  @override
  Future<TalkAttachment> photoFrom(XFile shot) => _attachment(
    shot,
    name: chatMediaName(shot.name, at: DateTime.now(), index: 0),
    preview: true,
    discard: shot.path.isEmpty ? null : () => _deleteIfExists(shot.path),
  );

  static Future<void> _deleteIfExists(String path) async {
    try {
      final File file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Best effort: the startup temporary-copies sweep removes any leftover.
    }
  }

  static Future<TalkAttachment> _attachment(
    XFile file, {
    required String name,
    required bool preview,
    Future<void> Function()? discard,
  }) async {
    final TalkUploadFile upload = TalkUploadFile(
      filename: name,
      mediaType: mediaTypeFor(file.name, declared: file.mimeType),
      length: await file.length(),
      openRead: file.openRead,
    );
    return TalkAttachment(
      file: upload,
      previewPath: preview && !name.startsWith('VID_') ? file.path : null,
      localPath: file.path.isEmpty ? null : file.path,
      discard: discard,
    );
  }
}
