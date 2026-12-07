// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:meta/meta.dart';

import '../../../core/documents/app_document.dart';

class MoodleCachedDocument {
  const MoodleCachedDocument({
    required this.document,
    required this.fetchedAt,
    this.isOffline = false,
  });
  final AppDocument document;
  final DateTime fetchedAt;
  final bool isOffline;
}

typedef MoodleCachedImage = MoodleCachedDocument;

@immutable
class MoodlePageContent {
  const MoodlePageContent({
    required this.html,
    required this.fetchedAt,
    this.isOffline = false,
  });
  final String html;
  final DateTime fetchedAt;
  final bool isOffline;
}

/// The kind of a course module. Unknown/unsupported kinds degrade gracefully to
/// [unknown] rather than being dropped — the UI shows them as "not supported".
enum MoodleModuleType {
  resource,
  folder,
  page,
  url,
  label,
  assign,
  forum,
  quiz,
  book,
  lesson,
  feedback,
  choice,
  unknown;

  static MoodleModuleType fromRaw(String raw) {
    switch (raw) {
      case 'resource':
        return MoodleModuleType.resource;
      case 'folder':
        return MoodleModuleType.folder;
      case 'page':
        return MoodleModuleType.page;
      case 'url':
        return MoodleModuleType.url;
      case 'label':
        return MoodleModuleType.label;
      case 'assign':
        return MoodleModuleType.assign;
      case 'forum':
        return MoodleModuleType.forum;
      case 'quiz':
        return MoodleModuleType.quiz;
      case 'book':
        return MoodleModuleType.book;
      case 'lesson':
        return MoodleModuleType.lesson;
      case 'feedback':
        return MoodleModuleType.feedback;
      case 'choice':
        return MoodleModuleType.choice;
      default:
        return MoodleModuleType.unknown;
    }
  }
}

/// A downloadable file inside a module. [fileUrl] is a Moodle `pluginfile` URL
/// that requires the token — it is only ever fetched through the guarded
/// downloader, never opened in an external browser with the token attached.
@immutable
class MoodleFile {
  const MoodleFile({
    required this.fileName,
    required this.fileUrl,
    this.mimeType,
    this.fileSize,
    this.timeModified,
    this.bookChapterId,
    this.bookChapterTitle,
  });

  final String fileName;
  final String fileUrl;
  final String? mimeType;
  final int? fileSize;
  final DateTime? timeModified;
  final int? bookChapterId;
  final String? bookChapterTitle;

  @override
  bool operator ==(Object other) =>
      other is MoodleFile &&
      other.fileName == fileName &&
      other.fileUrl == fileUrl &&
      other.mimeType == mimeType &&
      other.fileSize == fileSize &&
      other.timeModified == timeModified &&
      other.bookChapterId == bookChapterId &&
      other.bookChapterTitle == bookChapterTitle;

  @override
  int get hashCode => Object.hash(
    fileName,
    fileUrl,
    mimeType,
    fileSize,
    timeModified,
    bookChapterId,
    bookChapterTitle,
  );
}

/// A single activity/resource in a section.
@immutable
class MoodleModule {
  const MoodleModule({
    required this.id,
    required this.name,
    required this.type,
    this.rawType = '',
    this.description = '',
    this.descriptionHtml,
    this.url,
    this.visible = true,
    this.availabilityInfo,
    this.files = const <MoodleFile>[],
    this.instanceId,
  });

  final int id;
  final String name;
  final MoodleModuleType type;
  final String rawType;

  /// Safe plain text (no HTML/scripts).
  final String description;

  /// Untrusted Moodle markup, only rendered by the restricted native renderer.
  final String? descriptionHtml;

  /// An external link for `url` modules (opened WITHOUT any token).
  final String? url;

  final bool visible;
  final String? availabilityInfo;
  final List<MoodleFile> files;

  /// The activity instance id (e.g. assignment id) when applicable.
  final int? instanceId;

  @override
  bool operator ==(Object other) =>
      other is MoodleModule &&
      other.id == id &&
      other.name == name &&
      other.type == type &&
      other.rawType == rawType &&
      other.description == description &&
      other.descriptionHtml == descriptionHtml &&
      other.url == url &&
      other.visible == visible &&
      other.availabilityInfo == availabilityInfo &&
      other.instanceId == instanceId &&
      _listEquals(other.files, files);

  @override
  int get hashCode => Object.hash(
    id,
    name,
    type,
    rawType,
    description,
    descriptionHtml,
    url,
    visible,
    availabilityInfo,
    instanceId,
    Object.hashAll(files),
  );
}

/// A course section grouping modules.
@immutable
class MoodleSection {
  const MoodleSection({
    required this.name,
    this.number,
    this.summary = '',
    this.summaryHtml,
    this.visible = true,
    this.modules = const <MoodleModule>[],
  });

  /// Empty when the section has no name of its own.
  final String name;

  /// The section's place in the course, `0` being the general section on
  /// top. `null` in sections cached before it was kept.
  final int? number;
  final String summary;
  final String? summaryHtml;
  final bool visible;
  final List<MoodleModule> modules;

  @override
  bool operator ==(Object other) =>
      other is MoodleSection &&
      other.name == name &&
      other.number == number &&
      other.summary == summary &&
      other.summaryHtml == summaryHtml &&
      other.visible == visible &&
      _listEquals(other.modules, modules);

  @override
  int get hashCode => Object.hash(
    name,
    number,
    summary,
    summaryHtml,
    visible,
    Object.hashAll(modules),
  );
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
