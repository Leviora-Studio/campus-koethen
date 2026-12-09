// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/widgets/section_header.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/status_banner.dart';
import '../../../l10n/l10n.dart';
import '../application/chat_appearance_controller.dart';
import '../application/chat_list_controller.dart';
import '../application/community_controllers.dart';
import '../application/talk_message_search.dart';
import '../domain/chat_message_search.dart';
import '../domain/chat_list.dart';
import '../domain/community_folders.dart';
import '../domain/talk_room.dart';
import '../domain/talk_user_status.dart';
import 'chat_actions_sheet.dart';
import 'chat_message_hits.dart';
import 'chat_new_sheet.dart';
import 'chat_sections.dart';
import 'chat_spacing.dart';
import 'chat_time_label.dart';
import 'community_messages.dart';
import 'community_widgets.dart';
import 'talk_status_quick.dart';
import 'talk_status_widgets.dart';

/// Search field and the tabs "Alle", "Personen" and "Gruppen". They stay
/// under the header while the list scrolls.
class ChatListControls extends ConsumerStatefulWidget {
  const ChatListControls({super.key});

  @override
  ConsumerState<ChatListControls> createState() => _ChatListControlsState();
}

class _ChatListControlsState extends ConsumerState<ChatListControls> {
  late final TextEditingController _query = TextEditingController(
    text: ref.read(chatListViewProvider).query,
  );

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _set(String value) {
    ref.read(chatListViewProvider.notifier).setQuery(value);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final ChatListView view = ref.watch(chatListViewProvider);
    final List<TalkRoom> rooms =
        ref.watch(talkRoomsControllerProvider).value?.rooms ??
        const <TalkRoom>[];
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.md,
        AppSpacing.gutter,
        AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: _query,
                  autocorrect: false,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: l10n.chatsSearchHint,
                    prefixIcon: const Icon(AppIcons.search),
                    suffixIcon: _query.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: l10n.communityClearSearch,
                            icon: const Icon(AppIcons.clear),
                            onPressed: () {
                              _query.clear();
                              _set('');
                            },
                          ),
                  ),
                  onChanged: _set,
                ),
              ),
              // The own status, one tap away (instead of in the menu).
              const OwnStatusButton(gap: AppSpacing.sm),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          _KindSwitcher(
            selected: view.kind,
            unread: <ChatKind, int>{
              for (final ChatKind k in ChatKind.values)
                k: unreadChatCount(rooms, k),
            },
            onSelected: ref.read(chatListViewProvider.notifier).setKind,
          ),
        ],
      ),
    );
  }
}

/// A segmented switch drawn as a soft track with a raised, outlined pill
/// for the selected tab. The selection is also bold and announced as
/// selected; unread chats are counted in a small badge.
class _KindSwitcher extends StatelessWidget {
  const _KindSwitcher({
    required this.selected,
    required this.unread,
    required this.onSelected,
  });

  final ChatKind selected;
  final Map<ChatKind, int> unread;
  final ValueChanged<ChatKind> onSelected;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    return Semantics(
      container: true,
      label: l10n.chatsKindsLabel,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.outline,
          borderRadius: BorderRadius.circular(AppRadius.card),
        ),
        child: Row(
          children: <Widget>[
            for (final ChatKind kind in ChatKind.values)
              Expanded(
                child: _KindSegment(
                  label: switch (kind) {
                    ChatKind.all => l10n.chatsKindAll,
                    ChatKind.people => l10n.chatsKindPeople,
                    ChatKind.groups => l10n.chatsKindGroups,
                  },
                  unread: unread[kind] ?? 0,
                  selected: kind == selected,
                  onTap: () => onSelected(kind),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _KindSegment extends StatelessWidget {
  const _KindSegment({
    required this.label,
    required this.unread,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int unread;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final BorderRadius radius = BorderRadius.circular(AppRadius.card);
    return Semantics(
      button: true,
      selected: selected,
      label: unread > 0 ? context.l10n.chatsKindUnread(label, unread) : label,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSizes.minTouchTarget),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xs),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xs,
                vertical: AppSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: selected ? colors.surface : colors.outline,
                borderRadius: BorderRadius.circular(
                  AppRadius.card - AppSpacing.xs,
                ),
                border: Border.all(
                  color: selected ? colors.textSecondary : colors.outline,
                  width: AppSizes.hairline,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.labelLarge?.copyWith(
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: selected
                            ? colors.textPrimary
                            : colors.textSecondary,
                      ),
                    ),
                  ),
                  if (unread > 0) ...<Widget>[
                    const SizedBox(width: AppSpacing.xs),
                    _CountPill(count: unread, strong: selected),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CountPill extends StatelessWidget {
  const _CountPill({required this.count, this.strong = true});

  final int count;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Container(
      constraints: const BoxConstraints(
        minWidth: AppSpacing.xl - AppSpacing.xs,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm - AppSpacing.xxs,
        vertical: AppSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: strong ? colors.primary : colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: strong ? colors.onPrimary : colors.textPrimary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// § 7.2 Chats: every conversation, narrowed by tab, search and the filter
/// sheet, in the person's own collapsible sections.
class ChatListBody extends ConsumerStatefulWidget {
  const ChatListBody({super.key});

  @override
  ConsumerState<ChatListBody> createState() => _ChatListBodyState();
}

class _ChatListBodyState extends ConsumerState<ChatListBody> {
  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    // While the list is open it follows Talk closely (§ 8), in place.
    // A tab in the background keeps its list alive but out of sight
    // (TickerMode off); the app-wide round covers it then.
    _refresh = Timer.periodic(kTalkRoomsLiveInterval, (_) {
      if (mounted && TickerMode.valuesOf(context).enabled) {
        unawaited(ref.read(talkRoomsControllerProvider.notifier).sync());
      }
    });
  }

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AsyncValue<TalkRoomsState> rooms = ref.watch(
      talkRoomsControllerProvider,
    );
    final ChatFolders folders =
        ref.watch(chatFoldersProvider).value ?? ChatFolders.empty;
    final ChatListOptions options = ref.watch(chatListOptionsProvider);
    final ChatListView view = ref.watch(chatListViewProvider);
    return rooms.when(
      skipLoadingOnRefresh: true,
      // Reloaded only for another Talk session: its list is still loading.
      skipLoadingOnReload: false,
      loading: () => const LoadingView(),
      error: (Object error, StackTrace _) => EmptyView(
        icon: AppIcons.error_outline,
        message: communityFailureMessage(l10n, error),
        action: FilledButton.icon(
          onPressed: () => ref.invalidate(talkRoomsControllerProvider),
          icon: const Icon(AppIcons.refresh),
          label: Text(l10n.actionRetry),
        ),
      ),
      data: (TalkRoomsState state) {
        final List<TalkRoom> visible = filterChats(
          state.rooms,
          kind: view.kind,
          query: view.query,
          options: options,
        );
        // Searching opens every section, so no match hides in a closed one.
        final bool searching = view.query.trim().isNotEmpty;
        // Messages are searched in what the device keeps of every chat.
        final List<ChatMessageHit> hits = searching
            ? ref.watch(chatMessageSearchProvider(view.query.trim())).value ??
                  const <ChatMessageHit>[]
            : const <ChatMessageHit>[];
        final List<ChatSectionView> sections = buildChatSections(
          rooms: visible,
          folders: folders,
        );
        final DateTime now = DateTime.now();
        final ({int count, int unread}) archived = archiveSummary(state.rooms);
        // Everything archived and no search: the entry alone, not "no
        // matches" — nothing was filtered away.
        final bool nothingMatches =
            visible.isEmpty &&
            (searching || state.rooms.any((TalkRoom r) => !r.isArchived));
        return RefreshIndicator(
          onRefresh: () =>
              ref.read(talkRoomsControllerProvider.notifier).refresh(),
          child: ListView(
            padding: const EdgeInsets.only(bottom: AppSpacing.xxxl),
            children: <Widget>[
              if (state.fromCache)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.gutter,
                    AppSpacing.sm,
                    AppSpacing.gutter,
                    AppSpacing.sm,
                  ),
                  child: StatusBanner(
                    title: l10n.communityChatsOffline,
                    tone: StatusTone.warning,
                    icon: AppIcons.cloud_off_outlined,
                  ),
                ),
              // A search lists archived matches itself, so the entry steps
              // aside meanwhile.
              if (archived.count > 0 && !searching)
                _ArchiveEntry(count: archived.count, unread: archived.unread),
              if (state.rooms.isEmpty)
                const _NoChats()
              else if (nothingMatches &&
                  sections.every(_isEmpty) &&
                  hits.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.xxl),
                  child: Text(
                    l10n.chatsNoMatches,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: context.colors.textSecondary),
                  ),
                ),
              for (final ChatSectionView section in sections) ...<Widget>[
                if (section.showsHeading)
                  _SectionHeading(
                    section: section,
                    collapsed: section.collapsed && !searching,
                  ),
                if (!section.showsHeading ||
                    !section.collapsed ||
                    searching) ...<Widget>[
                  for (final TalkRoom room in section.rooms)
                    ChatRow(room: room, now: now),
                ],
              ],
              if (hits.isNotEmpty)
                ChatMessageHits(
                  hits: hits,
                  rooms: <String, TalkRoom>{
                    for (final TalkRoom r in state.rooms) r.token: r,
                  },
                  query: view.query.trim(),
                  now: now,
                ),
            ],
          ),
        );
      },
    );
  }

  static bool _isEmpty(ChatSectionView s) => s.rooms.isEmpty;
}

/// A section heading: name, number of chats, a fine rule and the chevron.
/// A tap folds it, a long press opens its options.
class _SectionHeading extends ConsumerWidget {
  const _SectionHeading({required this.section, required this.collapsed});

  final ChatSectionView section;
  final bool collapsed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    final String name = sectionName(l10n, section);
    final int count = section.rooms.length;
    final double height = ChatSpacing.of(
      ref.watch(
        chatAppearanceProvider.select((ChatAppearance a) => a.listDensity),
      ),
    ).sectionHeading;
    final Widget heading = Semantics(
      container: true,
      button: true,
      expanded: !collapsed,
      label: l10n.chatsSectionSemantics(name, count),
      onLongPressHint: l10n.chatsSectionOptions,
      child: InkWell(
        onTap: () => guardSectionChange(
          context,
          () => ref
              .read(chatFoldersControllerProvider.notifier)
              .toggleCollapsed(section.id!),
        ),
        onLongPress: () => showSectionMenu(context, section),
        child: ExcludeSemantics(
          // A floor, not a fixed height: enlarged text still fits.
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: height),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                AppSpacing.gutter,
                AppSpacing.xxs,
                AppSpacing.gutter - AppSpacing.xs,
                AppSpacing.xxs,
              ),
              // The name may take most of the line but never the rule's
              // share: a loose Flexible next to the Expanded rule would cap
              // the rule at half and push the chevron off the edge.
              child: Row(
                children: <Widget>[
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width * 0.6,
                    ),
                    child: Eyebrow(name, color: colors.textPrimary),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    '$count',
                    style: Theme.of(context).textTheme.labelMedium
                        ?.copyWith(color: colors.textSecondary),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  const Expanded(child: HairRule()),
                  const SizedBox(width: AppSpacing.xs),
                  AnimatedRotation(
                    turns: collapsed ? -0.25 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: Icon(
                      AppIcons.keyboard_arrow_down,
                      size: AppSizes.iconSmall,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return _UpwardTapSlop(
      slop: math.max(0, AppSizes.minTouchTarget - height),
      child: heading,
    );
  }
}

/// Lets taps up to [slop] above [child] reach it, so a heading drawn
/// shorter than [AppSizes.minTouchTarget] is still a full-sized target.
/// Only upwards: in a list the later item is hit-tested first, so the
/// heading wins over the bottom padding of the row before it, while the
/// row after it keeps its own top.
class _UpwardTapSlop extends SingleChildRenderObjectWidget {
  const _UpwardTapSlop({required this.slop, required super.child});

  final double slop;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderUpwardTapSlop(slop);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderUpwardTapSlop renderObject,
  ) => renderObject.slop = slop;
}

class _RenderUpwardTapSlop extends RenderProxyBox {
  _RenderUpwardTapSlop(this.slop);

  double slop;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (position.dx < 0 ||
        position.dx > size.width ||
        position.dy < -slop ||
        position.dy > size.height) {
      return false;
    }
    // Moved into the box, so the ink and gesture below accept it.
    final Offset inside = Offset(
      position.dx,
      position.dy.clamp(0, size.height),
    );
    if (hitTestChildren(result, position: inside)) {
      result.add(BoxHitTestEntry(this, position));
      return true;
    }
    return false;
  }
}

/// The way into the archive, above the chat list: as slim as a section
/// heading, with the archive icon where the pictures are, the number of
/// archived chats and, if any has news, their count as a badge.
class _ArchiveEntry extends ConsumerWidget {
  const _ArchiveEntry({required this.count, required this.unread});

  final int count;
  final int unread;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Its icon stands in the column of the pictures below, at any density.
    final double column = ChatSpacing.of(
      ref.watch(
        chatAppearanceProvider.select((ChatAppearance a) => a.listDensity),
      ),
    ).avatar;
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: <String>[
        l10n.chatsArchiveEntry,
        l10n.chatsArchiveCount(count),
        if (unread > 0) l10n.chatsArchiveUnread(unread),
      ].join(', '),
      excludeSemantics: true,
      child: InkWell(
        onTap: () => context.push(AppRoutes.communityArchive),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSizes.minTouchTarget),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.gutter,
              vertical: AppSpacing.xs,
            ),
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: column,
                  child: Icon(
                    AppIcons.archive_outlined,
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    l10n.chatsArchiveEntry,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (unread > 0) ...<Widget>[
                  _CountPill(count: unread),
                  const SizedBox(width: AppSpacing.sm),
                ],
                Text(
                  '$count',
                  style: text.labelMedium?.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(width: AppSpacing.xxs),
                Icon(
                  AppIcons.chevron_right,
                  size: AppSizes.iconSmall,
                  color: colors.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One chat: picture, name and time on the first line, the last message
/// and the unread count on the second. Unread chats are also bold.
///
/// [trailing] sits at the end of the row, outside the row's own tap, for a
/// direct action such as restoring a chat from the archive.
class ChatRow extends ConsumerWidget {
  const ChatRow({
    required this.room,
    required this.now,
    this.trailing,
    this.markArchived = true,
    super.key,
  });

  final TalkRoom room;
  final DateTime now;
  final Widget? trailing;

  /// Whether an archived chat says so; the archive itself need not.
  final bool markArchived;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ChatSpacing spacing = ChatSpacing.of(
      ref.watch(
        chatAppearanceProvider.select((ChatAppearance a) => a.listDensity),
      ),
    );
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final bool unread = room.unreadMessages > 0;
    final DateTime? at = room.lastActivity?.toLocal();
    final String? time = at == null
        ? null
        : chatTimeLabel(
            at,
            now: now,
            locale: Localizations.localeOf(context).toLanguageTag(),
            yesterday: l10n.chatsYesterday,
          );
    final String preview = <String>[
      if (markArchived && room.isArchived) l10n.communityArchived,
      if (room.lastMessagePreview case final String p when p.isNotEmpty) p,
    ].join(' · ');
    final String semantics = <String>[
      room.displayName,
      if (room.peerStatus?.presence case final TalkPresence p
          when PresenceBadge.shows(p))
        presenceLabel(l10n, p),
      if (unread) l10n.communityUnread(room.unreadMessages),
      if (room.unreadMention) l10n.communityMentioned,
      if (room.isFavorite) l10n.communityFavorite,
      ?time,
      if (preview.isNotEmpty) preview,
    ].join(', ');
    final Widget tile = MergeSemantics(
      child: Semantics(
        onLongPressHint: l10n.chatsOptions,
        child: InkWell(
          onTap: () => context.push(AppRoutes.communityChat(room.token)),
          onLongPress: () => showChatActions(context, room),
          child: Semantics(
            label: semantics,
            excludeSemantics: true,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: AppSpacing.gutter,
                vertical: spacing.rowVertical,
              ),
              child: Row(
                children: <Widget>[
                  WithPresence(
                    presence: room.peerStatus?.presence,
                    size: spacing.avatar / 3,
                    child: TalkRoomAvatar(room: room, size: spacing.avatar),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            if (room.isFavorite) ...<Widget>[
                              Icon(
                                AppIcons.star,
                                size: AppSizes.iconSmall - AppSpacing.xxs,
                                color: colors.accent,
                              ),
                              const SizedBox(width: AppSpacing.xs),
                            ],
                            Expanded(
                              child: Text(
                                room.displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: text.titleSmall?.copyWith(
                                  fontWeight: unread
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                ),
                              ),
                            ),
                            if (time != null) ...<Widget>[
                              const SizedBox(width: AppSpacing.sm),
                              Text(
                                time,
                                style: text.labelSmall?.copyWith(
                                  color: unread
                                      ? colors.primary
                                      : colors.textSecondary,
                                  fontWeight: unread
                                      ? FontWeight.w700
                                      : FontWeight.w400,
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xxs),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                preview,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: text.bodySmall?.copyWith(
                                  color: unread
                                      ? colors.textPrimary
                                      : colors.textSecondary,
                                ),
                              ),
                            ),
                            if (room.unreadMention) ...<Widget>[
                              const SizedBox(width: AppSpacing.xs),
                              Icon(
                                AppIcons.alternate_email,
                                size: AppSizes.iconSmall,
                                color: colors.primary,
                              ),
                            ],
                            if (unread) ...<Widget>[
                              const SizedBox(width: AppSpacing.xs),
                              _CountPill(count: room.unreadMessages),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (trailing case final Widget action) {
      return Row(
        children: <Widget>[
          Expanded(child: tile),
          action,
          const SizedBox(width: AppSpacing.sm),
        ],
      );
    }
    return tile;
  }
}

/// No chat at all yet: the two ways to start.
class _NoChats extends StatelessWidget {
  const _NoChats();

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final TextTheme text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.xxl,
        AppSpacing.gutter,
        0,
      ),
      child: Column(
        children: <Widget>[
          Icon(
            AppIcons.forum_outlined,
            size: AppSizes.illustrationIcon,
            color: context.colors.textSecondary,
          ),
          const SizedBox(height: AppSpacing.md),
          Text(l10n.chatsEmptyTitle, style: text.titleMedium),
          const SizedBox(height: AppSpacing.xs),
          Text(
            l10n.chatsEmptyBody,
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: <Widget>[
              FilledButton.icon(
                onPressed: () => showPersonSearch(context),
                icon: const Icon(AppIcons.message_2),
                label: Text(l10n.chatsStartDirect),
              ),
              OutlinedButton.icon(
                onPressed: () => context.push(AppRoutes.communityDirectory),
                icon: const Icon(AppIcons.search),
                label: Text(l10n.chatsFindGroup),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
