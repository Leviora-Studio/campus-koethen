// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'package:campus_koethen/core/documents/app_document.dart';
import 'package:campus_koethen/features/community/application/community_providers.dart';
import 'package:campus_koethen/features/community/application/talk_chat_controller.dart';
import 'package:campus_koethen/features/community/domain/talk_message.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_nextcloud.dart';
import '../../support/fake_talk.dart';

// Demo data only.

const TalkSharedFile _photo = TalkSharedFile(
  name: 'demo-foto.jpg',
  path: 'Talk/demo-foto.jpg',
  mediaType: 'image/jpeg',
  sizeBytes: 3,
);

void main() {
  late FakeTalkApi api;
  late InMemoryTalkPhotoStore photos;

  setUp(() {
    api = FakeTalkApi();
    photos = InMemoryTalkPhotoStore();
  });

  ProviderContainer container() {
    final ProviderContainer c = ProviderContainer(
      overrides: [
        talkCredentialStoreProvider.overrideWithValue(
          InMemoryNextcloudCredentialStore()..value = demoTalkCredential,
        ),
        talkLocalStoreProvider.overrideWithValue(InMemoryTalkLocalStore()),
        talkApiProvider.overrideWithValue(api),
        talkPhotoStoreProvider.overrideWithValue(photos),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<AppDocument?> load(ProviderContainer c) {
    final ProviderSubscription<AsyncValue<AppDocument?>> sub = c.listen(
      talkSharedPhotoProvider(_photo),
      (_, _) {},
    );
    addTearDown(sub.close);
    return c.read(talkSharedPhotoProvider(_photo).future);
  }

  test('a photo kept on the device is shown without a download', () async {
    photos.photos[_photo.path] = Uint8List.fromList(<int>[1, 2, 3]);

    final AppDocument? doc = await load(container());

    expect(doc?.bytes, <int>[1, 2, 3]);
    expect(api.calls, isNot(contains('download:${_photo.path}')));
  });

  test('a downloaded photo is kept for the next start', () async {
    api.files[_photo.path] = Uint8List.fromList(<int>[4, 5, 6]);

    final AppDocument? doc = await load(container());
    await Future<void>.delayed(Duration.zero);

    expect(doc?.bytes, <int>[4, 5, 6]);
    expect(api.calls, contains('download:${_photo.path}'));
    expect(photos.photos[_photo.path], <int>[4, 5, 6]);
  });

  test('a photo shown before in this session needs neither', () async {
    final ProviderContainer c = container();
    api.files[_photo.path] = Uint8List.fromList(<int>[4, 5, 6]);
    await load(c);
    api.calls.clear();
    photos.photos.clear();

    c.invalidate(talkSharedPhotoProvider(_photo));
    expect(c.read(talkSharedPhotoProvider(_photo)).value?.bytes, <int>[
      4,
      5,
      6,
    ]);
    expect(api.calls, isEmpty);
  });
}
