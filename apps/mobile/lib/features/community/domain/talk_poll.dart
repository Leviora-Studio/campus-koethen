// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:meta/meta.dart';

/// Most answers a poll created in the app may offer.
const int kMaxPollOptions = 10;

/// Longest question and answer the app sends; Talk refuses overlong ones.
const int kMaxPollQuestionLength = 500;
const int kMaxPollOptionLength = 200;

/// A poll as a chat message points to it (`messageParameters.object`).
@immutable
class TalkPollRef {
  const TalkPollRef({required this.id, required this.question});

  final int id;
  final String question;

  @override
  bool operator ==(Object other) =>
      other is TalkPollRef && other.id == id && other.question == question;

  @override
  int get hashCode => Object.hash(id, question);
}

enum TalkPollStatus { open, closed, draft }

/// The state of one poll, as far as Talk shows it to the reader.
@immutable
class TalkPoll {
  const TalkPoll({
    required this.id,
    required this.question,
    required this.options,
    required this.status,
    required this.hiddenResults,
    required this.maxVotes,
    required this.votedSelf,
    required this.authorType,
    required this.authorId,
    required this.authorName,
    this.votes,
    this.numVoters,
    this.isOwn = false,
  });

  final int id;
  final String question;
  final List<String> options;
  final TalkPollStatus status;

  /// Results stay hidden until the poll is closed (`resultMode` 1).
  final bool hiddenResults;

  /// How many answers one person may choose; 0 means any number.
  final int maxVotes;

  /// The answers the reader chose (option indices).
  final Set<int> votedSelf;
  final String authorType;
  final String authorId;
  final String authorName;

  /// Votes per answer; `null` while Talk does not show results yet.
  final Map<int, int>? votes;
  final int? numVoters;

  /// The reader started this poll.
  final bool isOwn;

  bool get isOpen => status == TalkPollStatus.open;
  bool get multipleChoice => maxVotes != 1;
  bool get hasVoted => votedSelf.isNotEmpty;
  int votesFor(int option) => votes?[option] ?? 0;
  int get totalVotes =>
      votes?.values.fold<int>(0, (int sum, int v) => sum + v) ?? 0;
}
