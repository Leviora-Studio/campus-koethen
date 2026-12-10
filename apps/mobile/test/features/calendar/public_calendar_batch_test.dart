import 'package:campus_koethen/core/cache/content_cache.dart';
import 'package:campus_koethen/features/calendar/data/public_calendars_repository.dart';
import 'package:campus_koethen/features/calendar/domain/public_calendar.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http_adapter.dart';

void main() {
  test('calendar requests respect even a server configured for one calendar per request', () async {
    final adapter = FakeHttpAdapter((options) {
      final slugs = options.queryParameters['calendar'] as List;
      if (slugs.length > 1) {
        return const FakeHttpResponse({}, statusCode: 400);
      }
      return FakeHttpResponse(
        envelope(
          [
            {
              'id': 'demo-${slugs.single}',
              'calendarId': 'demo',
              'calendarSlug': slugs.single,
              'title': 'Demo event',
              'start': '2026-11-16T10:00:00Z',
              'end': '2026-11-16T11:00:00Z',
            },
          ],
          meta: {
            'from': '2026-11-16',
            'to': '2026-11-17',
            'truncated': slugs.single == 'demo-a',
          },
        ),
      );
    });
    final repository = PublicCalendarsRepository(
      client: fakeApiClient(adapter),
      cache: SafeContentCache(MemoryContentCache()),
    );
    final result = await repository.fetchEvents(
      locale: 'de',
      slugs: ['demo-a', 'demo-b'],
      from: '2026-11-16',
      to: '2026-11-17',
    );
    expect(result.value, hasLength(2));
    expect(result.meta.truncated, isTrue);
    expect(adapter.requests, hasLength(2));
  });

  test(
    'drops non-Google-Calendar URLs from calendar DTOs and google-view-url',
    () async {
      expect(
        isAllowedGoogleCalendarUrl(
          'https://calendar.google.com/calendar/embed?src=demo',
        ),
        isTrue,
      );
      for (final String bad in <String>[
        'https://evil.example/calendar/embed?src=demo',
        'http://calendar.google.com/calendar/embed?src=demo',
        'https://calendar.google.com/other/path',
        'https://user@calendar.google.com/calendar/embed',
        'https://calendar.google.com/calendar/embed#frag',
      ]) {
        expect(isAllowedGoogleCalendarUrl(bad), isFalse, reason: bad);
      }

      final PublicCalendar? cal = PublicCalendar.fromJson(<String, Object?>{
        'id': 'c1',
        'slug': 'demo',
        'name': 'Demo',
        'googleOpenUrl': 'https://evil.example/phish',
      });
      expect(cal, isNotNull);
      expect(cal!.googleOpenUrl, isEmpty);

      final adapter = FakeHttpAdapter(
        (_) => FakeHttpResponse(
          envelope(<String, Object?>{'url': 'https://evil.example/phish'}),
        ),
      );
      final repository = PublicCalendarsRepository(
        client: fakeApiClient(adapter),
        cache: SafeContentCache(MemoryContentCache()),
      );
      expect(
        await repository.fetchGoogleViewUrl(slugs: ['demo'], locale: 'de'),
        isEmpty,
      );
    },
  );
}
