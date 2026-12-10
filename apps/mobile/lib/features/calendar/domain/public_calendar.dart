// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:meta/meta.dart';

import '../../../core/links/safe_link_launcher.dart';
import '../../../core/network/json.dart';
import '../../../core/network/campus_location.dart';

/// Strict allowlist for Google Calendar links surfaced from public calendar DTOs.
bool isAllowedGoogleCalendarUrl(String? rawUrl) {
  if (rawUrl == null || !SafeLinkLauncher.isAllowed(rawUrl)) return false;
  final Uri? uri = Uri.tryParse(rawUrl.trim());
  if (uri == null) return false;
  return uri.scheme == 'https' &&
      uri.host.toLowerCase() == 'calendar.google.com' &&
      uri.port == 443 &&
      uri.userInfo.isEmpty &&
      !uri.hasFragment &&
      uri.path.startsWith('/calendar/');
}

/// A public calendar as delivered by `GET /v1/calendars`.
///
/// Purely public campus data from the Campus API. The Google calendar id and
/// ICS feed URL are backend-internal and never present; the only Google link is
/// the ready-made [googleOpenUrl].
@immutable
class PublicCalendar {
  const PublicCalendar({
    required this.id,
    required this.slug,
    required this.name,
    required this.colorHex,
    required this.sortOrder,
    required this.defaultSubscribed,
    required this.googleOpenUrl,
    this.dataStale = false,
    this.lastSuccessfulSyncAt,
    this.channelSlug,
    this.location,
  });

  final String id;
  final String slug;
  final String name;
  final String colorHex;
  final int sortOrder;
  final bool defaultSubscribed;
  final bool dataStale;
  final DateTime? lastSuccessfulSyncAt;
  final String googleOpenUrl;

  /// Slug of the editorial channel this calendar is linked to 1:1, or `null`
  /// when it is not associated with any channel. Used only to fold this
  /// calendar into the same event source as that channel — see the `events`
  /// feature. Never used to derive content otherwise.
  final String? channelSlug;
  final CampusLocation? location;

  String get filterSourceKey =>
      channelSlug ?? standaloneCalendarSourceKey(slug);

  static String standaloneCalendarSourceKey(String slug) => 'calendar:$slug';

  static PublicCalendar? fromJson(Object? json) {
    final Map<String, dynamic>? map = asJsonMap(json);
    if (map == null) return null;
    final String? slug = asString(map['slug']);
    final String? id = asString(map['id']);
    final String? name = asString(map['name']);
    final String rawGoogleOpenUrl = asString(map['googleOpenUrl']) ?? '';
    final String googleOpenUrl = isAllowedGoogleCalendarUrl(rawGoogleOpenUrl)
        ? rawGoogleOpenUrl.trim()
        : '';
    if (slug == null || id == null || name == null) {
      return null;
    }
    return PublicCalendar(
      id: id,
      slug: slug,
      name: name,
      colorHex: asString(map['colorHex']) ?? '#5B3FD0',
      sortOrder: asInt(map['sortOrder']) ?? 0,
      defaultSubscribed: asBool(map['defaultSubscribed']) ?? false,
      dataStale: asBool(map['dataStale']) ?? false,
      lastSuccessfulSyncAt: asDateTime(map['lastSuccessfulSyncAt']),
      googleOpenUrl: googleOpenUrl,
      channelSlug: asString(map['channelSlug']),
      location: CampusLocation.fromJson(map['location']),
    );
  }

  static List<PublicCalendar> listFromJson(Object? json) =>
      asList(json)
          .map(PublicCalendar.fromJson)
          .whereType<PublicCalendar>()
          .toList(growable: false);
}

/// A single public-calendar event as delivered by the events endpoints.
@immutable
class PublicCalendarEvent {
  const PublicCalendarEvent({
    required this.id,
    required this.calendarId,
    required this.calendarSlug,
    required this.title,
    required this.start,
    required this.end,
    this.allDay = false,
    this.status = 'confirmed',
    this.source = 'google',
    this.description,
    this.location,
  });

  final String id;
  final String calendarId;
  final String calendarSlug;
  final String title;
  final String? description;
  final String? location;
  final DateTime start;
  final DateTime end;
  final bool allDay;
  final String status;
  final String source;

  static PublicCalendarEvent? fromJson(Object? json) {
    final Map<String, dynamic>? map = asJsonMap(json);
    if (map == null) return null;
    final String? id = asString(map['id']);
    final String? slug = asString(map['calendarSlug']);
    final DateTime? start = asDateTime(map['start']);
    final DateTime? end = asDateTime(map['end']);
    if (id == null || slug == null || start == null || end == null) return null;
    return PublicCalendarEvent(
      id: id,
      calendarId: asString(map['calendarId']) ?? '',
      calendarSlug: slug,
      title: asString(map['title']) ?? '',
      description: asString(map['description']),
      location: asString(map['location']),
      start: start,
      end: end,
      allDay: asBool(map['allDay']) ?? false,
      status: asString(map['status']) ?? 'confirmed',
      source: asString(map['source']) ?? 'google',
    );
  }

  static List<PublicCalendarEvent> listFromJson(Object? json) =>
      asList(json)
          .map(PublicCalendarEvent.fromJson)
          .whereType<PublicCalendarEvent>()
          .toList(growable: false);
}
