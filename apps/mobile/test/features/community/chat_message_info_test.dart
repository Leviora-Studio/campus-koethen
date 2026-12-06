// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/community/domain/chat_message_info.dart';
import 'package:campus_koethen/features/community/domain/talk_message.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final DateTime sent = DateTime.utc(2026, 12, 6, 9, 30);
  TalkMessage msg({
    int id = 20,
    bool own = true,
    DateTime? editedAt,
    String? editedBy,
    TalkMessageKind kind = TalkMessageKind.comment,
  }) => TalkMessage(
    id: id,
    actorId: own ? 'demo-me' : 'demo-other',
    authorName: own ? 'Demo Ich' : 'Demo Person',
    timestamp: sent,
    text: 'Demo',
    isOwn: own,
    kind: kind,
    edited: editedAt != null,
    editedAt: editedAt,
    editedBy: editedBy,
  );

  test('own message: read once everyone read past it', () {
    expect(
      chatMessageInfo(msg(), lastCommonRead: 20, readStatus: true).read,
      ChatReadState.read,
    );
    expect(
      chatMessageInfo(msg(), lastCommonRead: 19, readStatus: true).read,
      ChatReadState.notYet,
    );
  });

  test('without read status from Talk the state is unknown', () {
    expect(
      chatMessageInfo(msg(), lastCommonRead: 25, readStatus: false).read,
      ChatReadState.unknown,
    );
    expect(
      chatMessageInfo(msg(), lastCommonRead: null, readStatus: true).read,
      ChatReadState.unknown,
    );
  });

  test('others\' messages and notes to oneself have no read state', () {
    expect(
      chatMessageInfo(
        msg(own: false),
        lastCommonRead: 25,
        readStatus: true,
      ).read,
      isNull,
    );
    expect(
      chatMessageInfo(
        msg(),
        lastCommonRead: 25,
        readStatus: true,
        noteToSelf: true,
      ).read,
      isNull,
    );
  });

  test('sent time, edit time and who edited, if not the author', () {
    final DateTime edit = sent.add(const Duration(minutes: 3));
    final ChatMessageInfo own = chatMessageInfo(
      msg(editedAt: edit, editedBy: 'Demo Ich'),
      lastCommonRead: null,
      readStatus: false,
    );
    expect(own.sent, sent);
    expect(own.editedAt, edit);
    expect(own.editedBy, isNull);
    final ChatMessageInfo moderated = chatMessageInfo(
      msg(own: false, editedAt: edit, editedBy: 'Demo Moderation'),
      lastCommonRead: null,
      readStatus: false,
    );
    expect(moderated.editedBy, 'Demo Moderation');
  });
}
