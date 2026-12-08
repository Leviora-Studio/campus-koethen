// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/core/network/network_providers.dart';
import 'package:campus_koethen/features/news/application/post_engagement_controller.dart';
import 'package:campus_koethen/features/news/data/post_engagement.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_http_adapter.dart';

Map<String, Object?> _demo({int count = 2}) => <String, Object?>{
  'myReaction': '👍',
  'reactions': <Object?>[
    <String, Object?>{'emoji': '👍', 'count': count},
  ],
  'myVotes': <Object?>[
    <String, Object?>{'pollKey': 'demo', 'optionKey': 'first'},
  ],
  'votes': <Object?>[
    <String, Object?>{'pollKey': 'demo', 'optionKey': 'first', 'count': 1},
  ],
};

void main() {
  test('two readings of the same results are equal', () {
    final PostEngagement first = PostEngagement.fromJson(_demo());
    final PostEngagement second = PostEngagement.fromJson(_demo());

    expect(first, second);
    expect(first.hashCode, second.hashCode);
    expect(first, isNot(PostEngagement.fromJson(_demo(count: 3))));
    expect(
      const PostEngagement(myReaction: '👍'),
      isNot(const PostEngagement()),
    );
  });

  testWidgets('a poll that brings the same results does not publish them '
      'again', (WidgetTester tester) async {
    final FakeHttpAdapter adapter = FakeHttpAdapter(
      (_) => FakeHttpResponse(<String, Object?>{
        'data': <String, Object?>{'demo-post': _demo()},
      }),
    );
    final ProviderContainer container = ProviderContainer(
      overrides: [
        postInstallationProvider.overrideWith((ref) async => 'a' * 64),
        apiClientProvider.overrideWithValue(fakeApiClient(adapter)),
      ],
    );
    addTearDown(container.dispose);
    int published = 0;
    container.listen(postEngagementProvider, (_, _) => published++);

    final PostEngagementController controller = container.read(
      postEngagementProvider.notifier,
    );
    controller.attach('demo-post');
    await tester.pump();
    for (int i = 0; i < 3; i++) {
      await tester.pump(const Duration(seconds: 5));
    }

    expect(adapter.requests.length, greaterThanOrEqualTo(4));
    expect(published, 1, reason: 'unchanged results rebuild no panel');
    controller.detach('demo-post');
  });

  testWidgets('a failed read of the installation is tried again on the next '
      'poll', (WidgetTester tester) async {
    int reads = 0;
    final FakeHttpAdapter adapter = FakeHttpAdapter(
      (_) => FakeHttpResponse(<String, Object?>{
        'data': <String, Object?>{'demo-post': _demo()},
      }),
    );
    final ProviderContainer container = ProviderContainer(
      overrides: [
        postInstallationProvider.overrideWith((ref) async {
          if (reads++ == 0) {
            // Secure storage refuses reads while the device is locked.
            throw StateError('demo: storage locked');
          }
          return 'a' * 64;
        }),
        apiClientProvider.overrideWithValue(fakeApiClient(adapter)),
      ],
    );
    addTearDown(container.dispose);

    final PostEngagementController controller = container.read(
      postEngagementProvider.notifier,
    );
    controller.attach('demo-post');
    await tester.pump();
    expect(container.read(postEngagementProvider), isEmpty);

    await tester.pump(const Duration(seconds: 5));
    await tester.pump();

    expect(reads, 2);
    expect(
      container.read(postEngagementProvider)['demo-post']?.myReaction,
      '👍',
    );
    controller.detach('demo-post');
  });
}
