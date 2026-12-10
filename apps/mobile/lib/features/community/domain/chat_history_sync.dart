// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'chat_timeline.dart';
import 'talk_message.dart';

/// Loads one page of a chat's history from Talk: the newest messages, or —
/// with [before] — those older than that message id, at most [limit].
typedef ChatPageFetch = Future<TalkChatPage> Function({int? before, int limit});

/// Messages the device keeps per chat, the newest ones: enough for months
/// of a busy group, so chats open and can be searched offline.
const int kTalkKeptMessagesPerChat = 5000;

/// What Talk sends for a first look at a chat.
const int kChatFirstPageSize = 100;

/// The most Talk sends per page (`limit` is capped at 200 there).
const int kChatHistoryPageSize = 200;

/// How many pages a chat may be behind before its kept history is given up
/// and started over from the newest messages: 2 000 messages of news.
const int kChatNewsMaxPages = 10;

/// A chat's history as the device keeps it after a talk with Talk.
class ChatHistory {
  const ChatHistory({
    required this.messages,
    required this.complete,
    this.lastCommonRead,
    this.clearedBefore,
    this.joinedKnown = false,
  });

  /// Ascending by id.
  final List<TalkMessage> messages;

  /// The messages reach back to the chat's first one.
  final bool complete;

  /// How far everyone has read, where Talk told it.
  final int? lastCommonRead;

  /// Highest `history_cleared` cut-off reported across fetched pages, if any.
  final int? clearedBefore;

  /// Whether this sync joined onto the caller's [known] history.
  final bool joinedKnown;
}

int? _oldestOf(TalkChatPage page) =>
    page.lastGiven ?? oldestMessageId(page.messages);

/// Brings the [known] history of a chat up to date, like a messenger: the
/// newest messages are joined to what the device already keeps instead of
/// replacing it.
///
/// Pages are loaded from the newest backwards until they reach the newest
/// known message, so nothing in between is missed; edits, deletions and
/// reactions of older messages arrive with them as updates. A chat more
/// than [kChatNewsMaxPages] pages behind starts over from the newest
/// messages, as does one whose newest messages do not reach back to what
/// is kept (Talk no longer has the rest).
///
/// An answer without any message leaves the history as it is: an empty
/// answer never deletes what the device keeps.
Future<ChatHistory> syncChatHistory(
  ChatPageFetch fetch, {
  required List<TalkMessage> known,
  required bool knownComplete,
  int? knownCommonRead,
}) async {
  final int? newestKnown = newestMessageId(known);
  final List<TalkChatPage> pages = <TalkChatPage>[
    await fetch(limit: kChatFirstPageSize),
  ];
  final TalkChatPage first = pages.first;
  final int? read = first.lastCommonRead ?? knownCommonRead;
  if (first.received == 0 && known.isNotEmpty) {
    return ChatHistory(
      messages: known,
      complete: knownComplete,
      lastCommonRead: read,
      joinedKnown: true,
    );
  }
  bool reachedStart = first.received < kChatFirstPageSize;
  int? oldest = _oldestOf(first);
  bool overlaps() =>
      newestKnown == null || (oldest != null && oldest <= newestKnown);
  while (!overlaps() &&
      !reachedStart &&
      oldest != null &&
      pages.length < kChatNewsMaxPages) {
    final TalkChatPage page = await fetch(
      before: oldest,
      limit: kChatHistoryPageSize,
    );
    pages.add(page);
    reachedStart = page.received < kChatHistoryPageSize;
    final int? next = _oldestOf(page);
    if (next == null || next >= oldest) break;
    oldest = next;
  }
  // Discard kept history only when a real gap is proven (oldest fetched id is
  // strictly newer than what we kept) or the chat was explicitly cleared.
  final bool joined =
      newestKnown != null &&
      (overlaps() || (oldest == null && first.clearedBefore == null));
  List<TalkMessage> messages = joined ? known : const <TalkMessage>[];
  int? clearedBefore;
  // Oldest page first, so the newest copy of a message wins.
  for (final TalkChatPage page in pages.reversed) {
    final int? pageCut = page.clearedBefore;
    if (pageCut != null && (clearedBefore == null || pageCut > clearedBefore)) {
      clearedBefore = pageCut;
    }
    messages = mergeChatMessages(messages, page);
  }
  return ChatHistory(
    messages: messages,
    complete: reachedStart || (joined && knownComplete),
    lastCommonRead: read,
    clearedBefore: clearedBefore,
    joinedKnown: joined,
  );
}

/// Loads up to [maxPages] pages of history older than the [known]
/// messages. Stops early at the chat's first message.
Future<ChatHistory> loadOlderChatHistory(
  ChatPageFetch fetch, {
  required List<TalkMessage> known,
  required int maxPages,
  int? knownCommonRead,
  int pageSize = kChatHistoryPageSize,
}) async {
  List<TalkMessage> messages = known;
  int? oldest = oldestMessageId(known);
  bool complete = false;
  for (int i = 0; i < maxPages && oldest != null; i++) {
    final TalkChatPage page = await fetch(before: oldest, limit: pageSize);
    messages = mergeChatMessages(messages, page);
    if (page.received < pageSize) {
      complete = true;
      break;
    }
    final int? next = _oldestOf(page);
    if (next == null || next >= oldest) {
      complete = true;
      break;
    }
    oldest = next;
  }
  return ChatHistory(
    messages: messages,
    complete: complete,
    lastCommonRead: knownCommonRead,
  );
}
