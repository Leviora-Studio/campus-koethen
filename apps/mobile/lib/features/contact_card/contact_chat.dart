// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'contact_card.dart';

typedef TalkContactSession = ({String userId, int generation});

String? talkIdForShare(
  TalkContactSession? consent,
  TalkContactSession? current,
) {
  if (current == null ||
      current != consent ||
      !isContactTalkId(current.userId)) {
    return null;
  }
  return current.userId;
}

sealed class ContactChatResult {
  const ContactChatResult();
}

class ContactChatOpened extends ContactChatResult {
  const ContactChatOpened(this.token);

  final String token;
}

class ContactChatNeedsLogin extends ContactChatResult {
  const ContactChatNeedsLogin();
}

enum ContactChatFailure implements ContactChatResult {
  invalid,
  self,
  unavailable,
}

Future<ContactChatResult> openContactChat(
  String id, {
  required Future<TalkContactSession?> Function() readSession,
  required Future<String> Function(String) startDirectChat,
}) async {
  if (!isContactTalkId(id)) return ContactChatFailure.invalid;
  try {
    final session = await readSession();
    if (session == null) return const ContactChatNeedsLogin();
    if (id.toLowerCase() == session.userId.toLowerCase()) {
      return ContactChatFailure.self;
    }

    final token = await startDirectChat(id);
    return session == await readSession()
        ? ContactChatOpened(token)
        : ContactChatFailure.unavailable;
  } catch (_) {
    return ContactChatFailure.unavailable;
  }
}
