// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/widgets/section_header.dart';
import '../../../l10n/l10n.dart';
import '../application/chat_appearance_controller.dart';
import '../domain/chat_message_search.dart';
import '../domain/talk_room.dart';
import 'chat_spacing.dart';
import 'chat_time_label.dart';
import 'community_widgets.dart';

/// Opens a chat at one of its messages: the message id travels as the
/// route's `extra`, never in the address.
class ChatOpenAt {
  const ChatOpenAt(this.messageId);

  final int messageId;
}

/// The messages a chat-list search found, under their own heading below the
/// matching chats. Searched on the device only, in what it keeps of each
/// chat; a tap opens the chat at the message.
class ChatMessageHits extends StatelessWidget {
  const ChatMessageHits({
    required this.hits,
    required this.rooms,
    required this.query,
    required this.now,
    super.key,
  });

  final List<ChatMessageHit> hits;
  final Map<String, TalkRoom> rooms;
  final String query;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final List<ChatMessageHit> shown = <ChatMessageHit>[
      for (final ChatMessageHit h in hits)
        if (rooms.containsKey(h.token)) h,
    ];
    if (shown.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.gutter,
            AppSpacing.lg,
            AppSpacing.gutter,
            AppSpacing.xs,
          ),
          child: Semantics(
            header: true,
            child: Eyebrow(
              l10n.chatsSearchMessagesHeading,
              color: context.colors.textPrimary,
            ),
          ),
        ),
        for (final ChatMessageHit hit in shown)
          _HitRow(hit: hit, room: rooms[hit.token]!, query: query, now: now),
      ],
    );
  }
}

class _HitRow extends ConsumerWidget {
  const _HitRow({
    required this.hit,
    required this.room,
    required this.query,
    required this.now,
  });

  final ChatMessageHit hit;
  final TalkRoom room;
  final String query;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final ChatSpacing spacing = ChatSpacing.of(
      ref.watch(
        chatAppearanceProvider.select((ChatAppearance a) => a.listDensity),
      ),
    );
    final ChatSearchEntry entry = hit.entry;
    final String time = chatTimeLabel(
      entry.timestamp.toLocal(),
      now: now,
      locale: Localizations.localeOf(context).toLanguageTag(),
      yesterday: l10n.chatsYesterday,
    );
    final String snippet = chatSearchSnippet(entry.text, query);
    // In a group, who wrote it; in a direct chat that is clear already.
    final String? author =
        room.type == TalkRoomType.oneToOne || entry.authorName.isEmpty
        ? null
        : entry.authorName;
    return Semantics(
      button: true,
      label: l10n.chatsSearchHitSemantics(
        room.displayName,
        author ?? room.displayName,
        snippet,
        time,
      ),
      excludeSemantics: true,
      child: InkWell(
        onTap: () => context.push(
          AppRoutes.communityChat(room.token),
          extra: ChatOpenAt(entry.id),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: AppSpacing.gutter,
            vertical: spacing.rowVertical,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              TalkRoomAvatar(room: room, size: spacing.avatar),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            room.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleSmall,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Text(
                          time,
                          style: text.labelSmall?.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text.rich(
                      TextSpan(
                        children: <InlineSpan>[
                          if (author != null)
                            TextSpan(
                              text: '$author: ',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ..._highlighted(snippet, query, colors),
                        ],
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodyMedium?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// [snippet] with each search word set in bold, so the match is seen
  /// without relying on colour.
  static List<InlineSpan> _highlighted(
    String snippet,
    String query,
    AppColors colors,
  ) {
    final List<String> words = query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((String w) => w.isNotEmpty)
        .toList();
    final String lower = snippet.toLowerCase();
    if (words.isEmpty || lower.length != snippet.length) {
      return <InlineSpan>[TextSpan(text: snippet)];
    }
    final List<bool> marked = List<bool>.filled(snippet.length, false);
    for (final String w in words) {
      for (int at = lower.indexOf(w); at >= 0; at = lower.indexOf(w, at + 1)) {
        for (int i = at; i < at + w.length; i++) {
          marked[i] = true;
        }
      }
    }
    final List<InlineSpan> spans = <InlineSpan>[];
    int start = 0;
    for (int i = 1; i <= snippet.length; i++) {
      if (i == snippet.length || marked[i] != marked[start]) {
        spans.add(
          TextSpan(
            text: snippet.substring(start, i),
            style: marked[start]
                ? TextStyle(
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  )
                : null,
          ),
        );
        start = i;
      }
    }
    return spans;
  }
}
