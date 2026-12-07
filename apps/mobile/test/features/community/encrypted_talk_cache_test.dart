// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:io';

import 'package:campus_koethen/core/cache/encrypted_box.dart';
import 'package:campus_koethen/features/community/data/encrypted_talk_cache.dart';
import 'package:campus_koethen/core/theme/appearance_preferences.dart';
import 'package:campus_koethen/features/community/domain/chat_look.dart';
import 'package:campus_koethen/features/community/domain/community_folders.dart';
import 'package:campus_koethen/features/community/domain/talk_message.dart';
import 'package:campus_koethen/features/community/domain/talk_poll.dart';
import 'package:campus_koethen/features/community/domain/talk_room.dart';
import 'package:campus_koethen/features/community/domain/talk_tags.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

// Demo data only: synthetic rooms and messages in the shape of the Talk docs.

const FlutterSecureStorage _storage = FlutterSecureStorage();

void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('talk-cache-test-');
    Hive.init(directory.path);
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  EncryptedBox box() => EncryptedBox(
    boxName: 'campus_talk_cache_v1',
    keyStorageKey: 'talk.cache.key.v1',
    storage: _storage,
    hive: Hive,
    initializeHive: () async {},
  );

  EncryptedTalkCache cache([EncryptedBox? shared]) =>
      EncryptedTalkCache(shared ?? box());

  final TalkRoom room = TalkRoom(
    token: 'demo1234',
    type: TalkRoomType.group,
    displayName: 'Demo-Schachgruppe',
    description: 'Demo\n\nStandort: Köthen',
    listable: 1,
    participantType: 2,
    attendeeId: 7,
    unreadMessages: 3,
    unreadMention: true,
    lastActivity: DateTime.utc(2026, 12, 1, 10),
    lastMessagePreview: 'Demo-Nachricht',
    lastReadMessage: 41,
    isFavorite: true,
    isSensitive: true,
    notificationLevel: TalkNotificationLevel.mention,
    canReact: false,
    canDeleteConversation: true,
    tagIds: <String>['10', '11'],
  );

  final TalkMessage message = TalkMessage(
    id: 42,
    actorId: 'demo-user',
    authorName: 'Demo Person',
    timestamp: DateTime.utc(2026, 12, 1, 10, 5),
    text: 'Demo-Text',
    isOwn: true,
    isReplyable: true,
    edited: true,
    editedAt: DateTime.utc(2026, 12, 1, 10, 9),
    editedBy: 'Demo Moderation',
    expiresAt: DateTime.utc(2026, 12, 2, 10, 5),
    parent: const TalkParentMessage(id: 41, authorName: 'Demo', text: 'Vorher'),
    file: const TalkSharedFile(
      name: 'demo.pdf',
      path: 'Talk/demo.pdf',
      mediaType: 'application/pdf',
      sizeBytes: 1024,
      isVoiceMessage: true,
    ),
    poll: const TalkPollRef(id: 7, question: 'Demo-Umfrage'),
    reactions: const <String, int>{'👍': 2},
    ownReactions: const <String>{'👍'},
    mentionsSelf: true,
  );

  test('roundtrips rooms, tags and messages', () async {
    final EncryptedTalkCache store = cache();
    await store.writeRooms(<TalkRoom>[room]);
    await store.writeTags(const <TalkTag>[
      TalkTag(id: '1', name: 'Favorites', kind: TalkTagKind.favorites),
      TalkTag(id: '10', name: 'Demo Studium', sortOrder: 1, collapsed: true),
    ]);
    await store.writeMessages('demo1234', <TalkMessage>[message]);

    final TalkRoom read = (await store.readRooms())!.single;
    expect(read.token, room.token);
    expect(read.type, TalkRoomType.group);
    expect(read.description, room.description);
    expect(read.participantType, 2);
    expect(read.attendeeId, 7);
    expect(read.unreadMention, isTrue);
    expect(read.lastActivity, room.lastActivity);
    expect(read.isSensitive, isTrue);
    expect(read.notificationLevel, TalkNotificationLevel.mention);
    expect(read.canReact, isFalse);
    expect(read.canDeleteConversation, isTrue);

    expect(read.tagIds, <String>['10', '11']);
    expect(await store.readTags(), const <TalkTag>[
      TalkTag(id: '1', name: 'Favorites', kind: TalkTagKind.favorites),
      TalkTag(id: '10', name: 'Demo Studium', sortOrder: 1, collapsed: true),
    ]);

    final TalkMessage m = (await store.readMessages('demo1234'))!.single;
    expect(m.id, 42);
    expect(m.text, 'Demo-Text');
    expect(m.edited, isTrue);
    expect(m.editedAt, DateTime.utc(2026, 12, 1, 10, 9));
    expect(m.editedBy, 'Demo Moderation');
    expect(m.expiresAt, DateTime.utc(2026, 12, 2, 10, 5));
    expect(m.parent?.id, 41);
    expect(m.file?.path, 'Talk/demo.pdf');
    expect(m.file?.sizeBytes, 1024);
    expect(m.file?.isVoiceMessage, isTrue);
    expect(m.poll, const TalkPollRef(id: 7, question: 'Demo-Umfrage'));
    expect(m.reactions, <String, int>{'👍': 2});
    expect(m.ownReactions, <String>{'👍'});
    expect(m.mentionsSelf, isTrue);
  });

  test('stores nothing readable in plain text on disk', () async {
    final EncryptedTalkCache store = cache();
    await store.writeMessages('demo1234', <TalkMessage>[message]);
    await Hive.close();
    final List<int> bytes = <int>[
      for (final FileSystemEntity f in directory.listSync())
        if (f is File) ...f.readAsBytesSync(),
    ];
    expect(String.fromCharCodes(bytes), isNot(contains('Demo-Text')));
  });

  test('keeps only the newest messages', () async {
    final EncryptedTalkCache store = cache();
    await store.writeMessages('demo1234', <TalkMessage>[
      for (int i = 0; i < EncryptedTalkCache.maxCachedMessages + 5; i++)
        TalkMessage(
          id: i,
          actorId: 'a',
          authorName: 'A',
          timestamp: DateTime.utc(2026),
          text: '$i',
        ),
    ]);
    final List<TalkMessage> read = (await store.readMessages('demo1234'))!;
    expect(read, hasLength(EncryptedTalkCache.maxCachedMessages));
    expect(read.first.id, 5);
  });

  test('keeps how far everyone has read, per chat', () async {
    final EncryptedTalkCache store = cache();
    expect(await store.readCommonRead('demo1234'), isNull);
    await store.writeCommonRead('demo1234', 42);
    expect(await cache().readCommonRead('demo1234'), 42);
    await store.writeCommonRead('../x', 1);
    expect(await store.readCommonRead('../x'), isNull);
  });

  test('refuses invalid tokens as message keys', () async {
    final EncryptedTalkCache store = cache();
    await store.writeMessages('../x', <TalkMessage>[message]);
    expect(await store.readMessages('../x'), isNull);
  });

  test(
    'keeps each chat\'s own look; empty before, gone after a wipe',
    () async {
      final EncryptedTalkCache store = cache();
      expect(await store.readChatLooks(), isEmpty);
      const Map<String, ChatLookOverride> looks = <String, ChatLookOverride>{
        'demo1234': ChatLookOverride(
          wallpaper: CustomWallpaper('0123456789abcdef0123456789abcdef'),
          colour: ChatColour(AccentScheme.violet),
        ),
      };
      await store.writeChatLooks(looks);
      expect(await store.readChatLooks(), looks);
      await store.wipe();
      expect(await cache().readChatLooks(), isEmpty);
    },
  );

  test('a cache that cannot be opened has unknown looks, not none', () async {
    // "None" would let the clean-up delete every chat's own picture.
    final EncryptedTalkCache store = EncryptedTalkCache(
      EncryptedBox(
        boxName: 'campus_talk_cache_v1',
        keyStorageKey: 'talk.cache.key.v1',
        storage: _storage,
        hive: Hive,
        initializeHive: () async => throw StateError('unavailable'),
      ),
    );

    expect(await store.readChatLooks(), isNull);
  });

  test('wipe removes everything', () async {
    final EncryptedTalkCache store = cache();
    await store.writeRooms(<TalkRoom>[room]);
    await store.writeMessages('demo1234', <TalkMessage>[message]);
    expect(await store.wipe(), isTrue);
    final EncryptedTalkCache fresh = cache();
    expect(await fresh.readRooms(), isNull);
    expect(await fresh.readMessages('demo1234'), isNull);
    expect(await fresh.readTags(), isNull);
  });

  test('a write that finishes after the wipe stores nothing', () async {
    // A chat list request already in flight when the user disconnects
    // answers late and writes through the store it started with.
    final EncryptedTalkCache store = cache();
    await store.writeRooms(<TalkRoom>[room]);
    expect(await store.wipe(), isTrue);

    await store.writeRooms(<TalkRoom>[room]);
    await store.writeMessages('demo1234', <TalkMessage>[message]);

    expect(await Hive.boxExists('campus_talk_cache_v1'), isFalse);
    final EncryptedTalkCache fresh = cache();
    expect(await fresh.readRooms(), isNull);
    expect(await fresh.readMessages('demo1234'), isNull);
  });

  test('reads the old local sections once, until they are deleted', () async {
    final EncryptedBox shared = box();
    await shared.write(
      'folders.v1',
      '{"v":2,"folders":[{"id":"a","name":"Demo Studium"}],'
          '"assignments":{"demo1234":["a"]},"collapsed":[]}',
    );
    final EncryptedTalkCache store = cache(shared);
    final LocalChatSections? old = await store.readLocalSections();
    expect(old?.namesOf('demo1234'), <String>['Demo Studium']);

    await store.deleteLocalSections();
    expect(await store.readLocalSections(), isNull);
  });
}
