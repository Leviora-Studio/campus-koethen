// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

part of 'talk_chat_screen.dart';

/// A shared file: opens in the in-app viewer.
class _FileButton extends StatelessWidget {
  const _FileButton({required this.file, required this.onOpen});

  final TalkSharedFile file;
  final ValueChanged<TalkSharedFile> onOpen;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: () => onOpen(file),
    icon: const Icon(AppIcons.insert_drive_file_outlined),
    label: Text(
      file.name,
      overflow: TextOverflow.ellipsis,
      semanticsLabel: context.l10n.communityOpenFile(file.name),
    ),
  );
}

/// A shared photo as a picture in the bubble; tap opens it full screen.
/// While it loads a quiet plate holds the place; if it cannot be shown
/// inline, [fallback] (the file button) takes over. Photos shown before in
/// this session come from memory in the first frame (see
/// [TalkMediaMemory]), so reopening a chat does not flicker.
class _ChatPhoto extends ConsumerWidget {
  const _ChatPhoto({required this.file, required this.fallback});

  /// Tallest an inline photo is drawn. The whole picture is shown at its
  /// own aspect ratio, never cropped; the full screen view zooms.
  static const double _maxHeight = 320;

  final TalkSharedFile file;
  final Widget fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<AppDocument?> photo = ref.watch(
      talkSharedPhotoProvider(file),
    );
    final BorderRadius radius = BorderRadius.circular(AppRadius.badge);
    return switch (photo) {
      AsyncData<AppDocument?>(value: final AppDocument doc) => Semantics(
        container: true,
        button: true,
        label: context.l10n.communityOpenPhoto(file.name),
        excludeSemantics: true,
        child: InkWell(
          borderRadius: radius,
          onTap: () => openDocumentViewer(context, doc),
          child: ClipRRect(
            borderRadius: radius,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: _maxHeight),
              child: Image(
                image: boundedMemoryImage(doc.bytes, cacheWidth: 800),
                fit: BoxFit.contain,
                gaplessPlayback: true,
                frameBuilder: (_, Widget image, int? frame, bool sync) =>
                    sync || frame != null ? image : const _PhotoPlate(),
                errorBuilder: (_, _, _) => fallback,
              ),
            ),
          ),
        ),
      ),
      AsyncLoading<AppDocument?>() => ClipRRect(
        borderRadius: radius,
        child: const _PhotoPlate(),
      ),
      _ => fallback,
    };
  }
}

/// Holds a photo's place while it downloads and decodes: a quiet plate
/// with the picture mark, no spinner — a photo seen before this session
/// comes from memory and never shows it at all.
class _PhotoPlate extends StatelessWidget {
  const _PhotoPlate();

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.colors.outline,
    child: SizedBox(
      width: double.infinity,
      height: _ChatPhoto._maxHeight / 2,
      child: Center(
        child: Icon(
          AppIcons.image_outlined,
          size: AppSizes.icon,
          color: context.colors.textSecondary,
        ),
      ),
    ),
  );
}

/// Whether an own message reached everyone (capability `chat-read-status`).
enum _Delivery { sent, read }

/// One message of the chat: a bubble shaped by its place in a run from one
/// sender, the time inside it, reactions underneath. Double tap reacts, a
/// long press opens everything else, a swipe to the right replies.
class _MessageTile extends StatefulWidget {
  const _MessageTile({
    required this.item,
    required this.room,
    required this.spacing,
    required this.showSender,
    required this.delivery,
    required this.highlighted,
    required this.rooms,
    required this.canReact,
    required this.onActions,
    required this.onReactionBar,
    required this.onReply,
    required this.onInfo,
    required this.onOpenFile,
    required this.onOpenPoll,
    required this.onToggleReaction,
    required this.onShowReactors,
    required this.onJumpToParent,
  });

  final ChatMessageItem item;

  /// The chat, for the sender's picture in a direct chat.
  final TalkRoom? room;

  /// How tightly messages are set.
  final ChatSpacing spacing;

  /// A group: other people's runs show their name and initials.
  final bool showSender;
  final _Delivery? delivery;

  /// Briefly outlined after jumping to it from a reply.
  final bool highlighted;
  final RoomResolver rooms;
  final bool canReact;
  final ValueChanged<Rect> onActions;
  final ValueChanged<Rect> onReactionBar;

  /// `null` where this message cannot be replied to.
  final VoidCallback? onReply;

  /// Opens the message info; also a swipe to the left.
  final VoidCallback onInfo;
  final ValueChanged<TalkSharedFile> onOpenFile;
  final ValueChanged<TalkPollRef> onOpenPoll;
  final ValueChanged<String> onToggleReaction;
  final VoidCallback onShowReactors;
  final ValueChanged<int> onJumpToParent;

  @override
  State<_MessageTile> createState() => _MessageTileState();
}

class _MessageTileState extends State<_MessageTile> {
  final GlobalKey _bubble = GlobalKey();
  DateTime? _lastTap;

  TalkMessage get _m => widget.item.message;

  Rect _bubbleRect() {
    final RenderBox? box =
        _bubble.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return Rect.zero;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// Two taps in quick succession react. Counted by hand, so a single tap
  /// on a photo or file inside the bubble opens it without waiting.
  void _onTap() {
    final DateTime now = DateTime.now();
    final DateTime? last = _lastTap;
    if (last != null && now.difference(last) < kDoubleTapTimeout) {
      _lastTap = null;
      if (widget.canReact) widget.onReactionBar(_bubbleRect());
    } else {
      _lastTap = now;
    }
  }

  void _onLongPress() {
    HapticFeedback.selectionClick();
    widget.onActions(_bubbleRect());
  }

  /// A file message without own text: Talk renders it as the file name,
  /// which the file itself already shows.
  bool get _isFileOnly {
    final TalkSharedFile? file = _m.file;
    return file != null && _m.text.trim() == file.name;
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final String locale = Localizations.localeOf(context).toLanguageTag();
    final DateTime local = _m.timestamp.toLocal();
    final String time = DateFormat.Hm(locale).format(local);

    if (_m.kind == TalkMessageKind.system || _m.kind == TalkMessageKind.other) {
      return Padding(
        padding: EdgeInsets.symmetric(
          vertical: widget.spacing.runGap / 2 + AppSpacing.xs,
          horizontal: AppSpacing.xl,
        ),
        child: Center(child: _ChatPill('${_m.text} · $time')),
      );
    }

    final bool own = _m.isOwn;
    final bool deleted = _m.kind == TalkMessageKind.deleted;
    final bool showName = widget.showSender && !own && widget.item.startsGroup;
    final bool avatarColumn = widget.showSender && !own;
    final Color ink = own ? colors.onPrimaryContainer : colors.onSurfaceVariant;
    final String author = own ? l10n.communityYou : _m.authorName;
    final String body = deleted ? l10n.communityMessageDeleted : _m.text;
    final String status = switch (widget.delivery) {
      _Delivery.read => l10n.chatStatusRead,
      _Delivery.sent => l10n.chatStatusSent,
      null => '',
    };
    final List<RoomTextMention> rooms = deleted
        ? const <RoomTextMention>[]
        : widget.rooms.mentionsInText(body);

    const Radius round = Radius.circular(AppRadius.card);
    const Radius tight = Radius.circular(AppRadius.tight);
    final Radius top = widget.item.startsGroup ? round : tight;
    final Radius bottom = widget.item.endsGroup ? round : tight;
    final BorderRadius shape = own
        ? BorderRadius.only(
            topLeft: round,
            bottomLeft: round,
            topRight: top,
            bottomRight: bottom,
          )
        : BorderRadius.only(
            topRight: round,
            bottomRight: round,
            topLeft: top,
            bottomLeft: bottom,
          );

    final _Footer footer = _Footer(
      time: time,
      edited: _m.edited && !deleted,
      delivery: widget.delivery,
      color: ink,
    );
    final bool media = _m.poll != null || _m.file != null;

    final Widget content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (showName)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
            child: Text(
              _m.authorName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.labelMedium?.copyWith(
                color: colors.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        if (_m.parent case final TalkParentMessage p)
          _ParentQuote(parent: p, onTap: () => widget.onJumpToParent(p.id)),
        if (_m.poll case final TalkPollRef poll)
          TalkPollCard(poll: poll, onOpen: () => widget.onOpenPoll(poll)),
        if (_m.file case final TalkSharedFile file)
          file.isAudio
              ? _AudioMessage(
                  file: file,
                  avatar: _SenderAvatar(message: _m, room: widget.room),
                  fallback: _FileButton(file: file, onOpen: widget.onOpenFile),
                )
              : file.isPhoto
              ? _ChatPhoto(
                  file: file,
                  fallback: _FileButton(file: file, onOpen: widget.onOpenFile),
                )
              : _FileButton(file: file, onOpen: widget.onOpenFile),
        if (!_isFileOnly && _m.poll == null && body.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(top: media ? AppSpacing.xs : 0),
            child: _MessageText(
              text: body,
              rooms: rooms,
              style: deleted
                  ? text.bodyMedium?.copyWith(
                      fontStyle: FontStyle.italic,
                      color: ink,
                    )
                  : text.bodyLarge?.copyWith(color: ink),
              footer: footer,
            ),
          )
        else
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xxs),
              child: footer,
            ),
          ),
      ],
    );

    final Widget bubble = Material(
      key: _bubble,
      color: own ? colors.primaryContainer : colors.surfaceVariant,
      shape: RoundedRectangleBorder(
        borderRadius: shape,
        side: widget.highlighted
            ? BorderSide(color: colors.primary, width: AppSizes.rule)
            : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: widget.spacing.bubblePadding, child: content),
    );

    final List<CustomSemanticsAction> roomActions = <CustomSemanticsAction>[
      for (final RoomTextMention r in rooms)
        CustomSemanticsAction(
          label: l10n.chatRoomOnMap(body.substring(r.start, r.end)),
        ),
    ];
    final Widget gestures = Semantics(
      container: true,
      label: <String>[
        l10n.communityMessageSemantics(
          author,
          '${DateFormat.yMd(locale).format(local)} $time',
          body,
        ),
        if (_m.edited && !deleted) l10n.communityEdited,
        if (status.isNotEmpty) status,
      ].join('. '),
      onLongPressHint: deleted ? null : l10n.communityMessageActions,
      customSemanticsActions: deleted
          ? null
          : <CustomSemanticsAction, VoidCallback>{
              if (widget.onReply case final VoidCallback reply)
                CustomSemanticsAction(label: l10n.communityReply): reply,
              if (widget.canReact)
                CustomSemanticsAction(label: l10n.communityReact): () =>
                    widget.onReactionBar(_bubbleRect()),
              CustomSemanticsAction(label: l10n.chatInfoTitle): widget.onInfo,
              for (int i = 0; i < rooms.length; i++)
                roomActions[i]: () =>
                    openRoomOnMap(context, rooms[i].room.roomKey),
            },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: deleted ? null : _onTap,
        onLongPress: deleted ? null : _onLongPress,
        child: bubble,
      ),
    );

    final double maxWidth = MediaQuery.sizeOf(context).width * 0.78;
    final Widget column = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Column(
        crossAxisAlignment: own
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          gestures,
          if (_m.reactions.isNotEmpty && !deleted)
            Transform.translate(
              offset: const Offset(0, -AppSpacing.sm),
              child: Wrap(
                spacing: AppSpacing.xs,
                children: <Widget>[
                  for (final MapEntry<String, int> r in _m.reactions.entries)
                    ReactionPill(
                      emoji: r.key,
                      count: r.value,
                      own: _m.ownReactions.contains(r.key),
                      onTap: widget.canReact
                          ? () => widget.onToggleReaction(r.key)
                          : null,
                      onLongPress: widget.onShowReactors,
                    ),
                ],
              ),
            ),
        ],
      ),
    );

    final Widget row = Row(
      mainAxisAlignment: own ? MainAxisAlignment.end : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        if (avatarColumn) ...<Widget>[
          SizedBox(
            width: AppSizes.chatAvatar,
            // An audio message shows the sender's picture in its player.
            child: widget.item.endsGroup && !(_m.file?.isAudio ?? false)
                ? Padding(
                    padding: EdgeInsets.only(
                      bottom: _m.reactions.isEmpty
                          ? 0
                          : AppSizes.minTouchTarget,
                    ),
                    child: ChatInitialsAvatar(
                      name: _m.authorName,
                      size: AppSizes.chatAvatar,
                    ),
                  )
                : null,
          ),
          const SizedBox(width: AppSpacing.sm),
        ],
        Flexible(child: column),
      ],
    );

    return Padding(
      padding: EdgeInsets.only(
        top: widget.item.startsGroup
            ? widget.spacing.runGap
            : widget.spacing.messageGap,
      ),
      child: deleted
          ? row
          : _SwipeActions(
              onReply: widget.onReply,
              onInfo: widget.onInfo,
              child: row,
            ),
    );
  }
}

/// Time, "edited" and, for own messages, whether everyone has read it —
/// told by a second tick, not only by colour.
class _Footer extends StatelessWidget {
  const _Footer({
    required this.time,
    required this.edited,
    required this.delivery,
    required this.color,
  });

  final String time;
  final bool edited;
  final _Delivery? delivery;
  final Color color;

  String label(AppLocalizations l10n) =>
      edited ? '${l10n.communityEdited} · $time' : time;

  @override
  Widget build(BuildContext context) {
    final TextStyle? style = Theme.of(context).textTheme.labelSmall
        ?.copyWith(color: color);
    return ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(label(context.l10n), style: style),
          if (delivery case final _Delivery d) ...<Widget>[
            const SizedBox(width: AppSpacing.xxs),
            Icon(
              d == _Delivery.read ? AppIcons.done_all : AppIcons.check,
              size: AppSizes.iconSmall - AppSpacing.xxs,
              color: color,
            ),
          ],
        ],
      ),
    );
  }
}

/// The message text with room codes linked to the campus map, and room at
/// the end of the last line for the time, as messengers keep it.
class _MessageText extends StatefulWidget {
  const _MessageText({
    required this.text,
    required this.rooms,
    required this.style,
    required this.footer,
  });

  final String text;
  final List<RoomTextMention> rooms;
  final TextStyle? style;
  final _Footer footer;

  @override
  State<_MessageText> createState() => _MessageTextState();
}

class _MessageTextState extends State<_MessageText> {
  final List<TapGestureRecognizer> _links = <TapGestureRecognizer>[];

  @override
  void dispose() {
    _disposeLinks();
    super.dispose();
  }

  void _disposeLinks() {
    for (final TapGestureRecognizer r in _links) {
      r.dispose();
    }
    _links.clear();
  }

  List<InlineSpan> _spans(BuildContext context) {
    _disposeLinks();
    final List<InlineSpan> spans = <InlineSpan>[];
    int at = 0;
    for (final RoomTextMention r in widget.rooms) {
      if (r.start < at) continue;
      spans.add(TextSpan(text: widget.text.substring(at, r.start)));
      final TapGestureRecognizer tap = TapGestureRecognizer()
        ..onTap = () => openRoomOnMap(context, r.room.roomKey);
      _links.add(tap);
      spans
        ..add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Icon(
              AppIcons.place_outlined,
              size: (widget.style?.fontSize ?? AppSizes.iconSmall) * 0.95,
              color: widget.style?.color,
            ),
          ),
        )
        ..add(
          TextSpan(
            text: widget.text.substring(r.start, r.end),
            recognizer: tap,
            style: const TextStyle(
              decoration: TextDecoration.underline,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
      at = r.end;
    }
    spans.add(TextSpan(text: widget.text.substring(at)));
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final TextScaler scaler = MediaQuery.textScalerOf(context);
    // Measured as the footer's Text renders it: on top of the ambient style.
    final TextStyle footerStyle = DefaultTextStyle.of(context).style
        .merge(Theme.of(context).textTheme.labelSmall);
    final TextPainter measure = TextPainter(
      text: TextSpan(
        text: widget.footer.label(context.l10n),
        style: footerStyle,
      ),
      textDirection: Directionality.of(context),
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final double icon = widget.footer.delivery == null
        ? 0
        : AppSpacing.xxs + scaler.scale(AppSizes.iconSmall - AppSpacing.xxs);
    // A WidgetSpan is scaled once more with the text size of the span it
    // sits in. The room measured above is already scaled, so it is handed
    // over unscaled — scaled twice, it was too narrow at a small text size
    // and the time ran into the message ("Hallo12:19").
    final double fontSize =
        DefaultTextStyle.of(context).style.merge(widget.style).fontSize ??
        kDefaultFontSize;
    final double spanScale = scaler.scale(fontSize) / fontSize;
    final double reserve =
        (measure.width + icon + AppSpacing.sm) /
        (spanScale > 0 ? spanScale : 1);
    final double lineHeight = measure.height / (spanScale > 0 ? spanScale : 1);
    measure.dispose();
    return Stack(
      children: <Widget>[
        Text.rich(
          TextSpan(
            style: widget.style,
            children: <InlineSpan>[
              ..._spans(context),
              WidgetSpan(
                child: SizedBox(width: reserve, height: lineHeight),
              ),
            ],
          ),
        ),
        PositionedDirectional(end: 0, bottom: 0, child: widget.footer),
      ],
    );
  }
}

/// The message replied to, inside the reply. Tap goes there.
class _ParentQuote extends StatelessWidget {
  const _ParentQuote({required this.parent, required this.onTap});

  final TalkParentMessage parent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Semantics(
        button: true,
        hint: l10n.chatParentJump,
        child: Material(
          color: colors.surface,
          borderRadius: BorderRadius.circular(AppRadius.badge),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: parent.deleted ? null : onTap,
            child: Container(
              decoration: BoxDecoration(
                border: BorderDirectional(
                  start: BorderSide(
                    color: colors.primary,
                    width: AppSizes.beam,
                  ),
                ),
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (!parent.deleted && parent.authorName.isNotEmpty)
                    Text(
                      parent.authorName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.labelMedium?.copyWith(
                        color: colors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  Text(
                    parent.deleted ? l10n.communityMessageDeleted : parent.text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodySmall?.copyWith(
                      color: colors.textSecondary,
                      fontStyle: parent.deleted ? FontStyle.italic : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Swiping a message: to the right replies, to the left opens its info,
/// as in common messengers. Past the threshold a light tick says it will
/// happen on release; the bubble then springs back.
class _SwipeActions extends StatefulWidget {
  const _SwipeActions({
    required this.onReply,
    required this.onInfo,
    required this.child,
  });

  /// `null` where the message cannot be replied to: then only the info.
  final VoidCallback? onReply;
  final VoidCallback onInfo;
  final Widget child;

  @override
  State<_SwipeActions> createState() => _SwipeActionsState();
}

class _SwipeActionsState extends State<_SwipeActions>
    with SingleTickerProviderStateMixin {
  /// Made on the first drag, so a message never swiped costs no ticker.
  AnimationController? _back;
  double _dx = 0;
  double _from = 0;
  bool _armed = false;

  static const double _max = AppSizes.swipeToReply * 1.4;

  @override
  void dispose() {
    _back?.dispose();
    super.dispose();
  }

  void _update(DragUpdateDetails d) {
    _back?.stop();
    // Past the point it pulls harder, so the bubble does not fly away.
    final bool past = _dx.abs() > AppSizes.swipeToReply;
    final double next = (_dx + d.delta.dx * (past ? 0.3 : 1)).clamp(
      -_max,
      widget.onReply == null ? 0 : _max,
    );
    final bool armed = next.abs() >= AppSizes.swipeToReply;
    if (armed && !_armed) HapticFeedback.lightImpact();
    setState(() {
      _dx = next;
      _armed = armed;
    });
  }

  void _end([DragEndDetails? _]) {
    if (_armed) {
      if (_dx > 0) {
        widget.onReply?.call();
      } else {
        widget.onInfo();
      }
    }
    _armed = false;
    _from = _dx;
    final AnimationController back = _back ??= AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
    )..addListener(() => setState(() => _dx = _from * (1 - _back!.value)));
    back.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final double progress = (_dx.abs() / AppSizes.swipeToReply).clamp(0, 1);
    final Widget? hint = _dx == 0
        ? null
        : ExcludeSemantics(
            child: Opacity(
              opacity: progress,
              child: Transform.scale(
                scale: 0.6 + 0.4 * progress,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: context.colors.surface,
                    border: Border.all(
                      color: context.colors.outline,
                      width: AppSizes.hairline,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.xs),
                    child: Icon(
                      _dx > 0 ? AppIcons.reply : AppIcons.info_outline,
                      size: AppSizes.iconSmall,
                      color: _armed
                          ? context.colors.primary
                          : context.colors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          );
    return GestureDetector(
      onHorizontalDragUpdate: _update,
      onHorizontalDragEnd: _end,
      onHorizontalDragCancel: _end,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          if (hint != null)
            Positioned(
              left: _dx > 0 ? AppSpacing.xs : null,
              right: _dx < 0 ? AppSpacing.xs : null,
              child: hint,
            ),
          Transform.translate(offset: Offset(_dx, 0), child: widget.child),
        ],
      ),
    );
  }
}

/// Opens a calendar day in the chat: today, yesterday, a weekday within the
/// week, else the date.
class _DayChip extends StatelessWidget {
  const _DayChip({required this.day});

  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final String locale = Localizations.localeOf(context).toLanguageTag();
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final int ago = today.difference(day).inDays;
    final String label = switch (ago) {
      0 => l10n.chatDayToday,
      1 => l10n.chatDayYesterday,
      > 1 && < 7 => DateFormat.EEEE(locale).format(day),
      _ when day.year == now.year => DateFormat.MMMMEEEEd(locale).format(day),
      _ => DateFormat.yMMMMEEEEd(locale).format(day),
    };
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.xs),
      child: Center(
        child: Semantics(header: true, child: _ChatPill(label, strong: true)),
      ),
    );
  }
}

/// A short note set into the chat, such as the day or "Nachricht gelöscht"
/// from Talk: frosted like the bars, so it reads on any wallpaper.
class _ChatPill extends StatelessWidget {
  const _ChatPill(this.label, {this.strong = false, this.ink});

  final String label;

  /// A heading such as the day, set a little heavier.
  final bool strong;
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: colors.highContrast
            ? colors.surface
            : colors.surface.withValues(alpha: AppColors.glassAlpha),
        shape: StadiumBorder(
          side: BorderSide(color: colors.outline, width: AppSizes.hairline),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: ink ?? colors.textSecondary,
            fontWeight: strong ? FontWeight.w700 : null,
          ),
        ),
      ),
    );
  }
}

/// Where the unread messages begin: a rule with a label, not a colour.
class _UnreadDivider extends StatelessWidget {
  const _UnreadDivider();

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Divider(color: colors.primary, thickness: AppSizes.rule),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            child: _ChatPill(
              context.l10n.chatUnreadDivider,
              strong: true,
              ink: colors.primary,
            ),
          ),
          Expanded(
            child: Divider(color: colors.primary, thickness: AppSizes.rule),
          ),
        ],
      ),
    );
  }
}

/// Audio in a bubble, laid out like a messenger's voice message: the
/// sender's picture (with a microphone for a voice message), play and pause,
/// a track to follow and move the position, and the length — or, while it
/// plays, the position. The audio is loaded into memory as the bubble
/// appears and never written to a file.
class _AudioMessage extends ConsumerStatefulWidget {
  const _AudioMessage({
    required this.file,
    required this.avatar,
    required this.fallback,
  });

  final TalkSharedFile file;
  final Widget avatar;

  /// Shown instead when the audio cannot be loaded or played here.
  final Widget fallback;

  @override
  ConsumerState<_AudioMessage> createState() => _AudioMessageState();
}

class _AudioMessageState extends ConsumerState<_AudioMessage> {
  AudioPlayback? _player;
  StreamSubscription<void>? _ended;
  Timer? _ticker;
  bool _starting = false;
  bool _playing = false;
  bool _paused = false;
  Duration _at = Duration.zero;

  bool get _active => _playing || _paused;

  @override
  void dispose() {
    _ticker?.cancel();
    unawaited(_ended?.cancel());
    final AudioPlayback? player = _player;
    if (player != null && _active) {
      unawaited(player.stop().catchError((Object _) {}));
    }
    super.dispose();
  }

  AudioPlayback _ensurePlayer() {
    if (_player case final AudioPlayback player) return player;
    final AudioPlayback player = ref.read(chatAudioPlayerProvider)();
    _ended = player.finished.listen((_) {
      _ticker?.cancel();
      if (mounted) {
        setState(() {
          _playing = false;
          _paused = false;
          _at = Duration.zero;
        });
      }
    });
    return _player = player;
  }

  /// Follows the position while it plays.
  void _follow(AudioPlayback player) {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) async {
      try {
        final Duration at = await player.position();
        if (mounted && _playing) setState(() => _at = at);
      } catch (_) {
        // The next tick or the end of playback sets it right.
      }
    });
  }

  Future<void> _toggle(TalkSharedAudio audio) async {
    if (_starting) return;
    final AudioPlayback player = _ensurePlayer();
    try {
      if (_playing) {
        _ticker?.cancel();
        await player.pause();
        if (mounted) {
          setState(() {
            _playing = false;
            _paused = true;
          });
        }
      } else if (_paused) {
        await player.resume();
        if (mounted) {
          setState(() {
            _playing = true;
            _paused = false;
          });
        }
        _follow(player);
      } else {
        setState(() => _starting = true);
        final Duration from = _at;
        await player.play(audio.bytes);
        // Moved along the track before playing: start there.
        if (from > Duration.zero && from < audio.length) {
          await player.seek(from);
        }
        if (mounted) setState(() => _playing = true);
        _follow(player);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(communityFailureMessage(context.l10n, error))),
        );
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  /// While it plays or is paused, moves the playback; before that the
  /// track only remembers where to start.
  Future<void> _seek(Duration to) async {
    final AudioPlayback? player = _player;
    if (player == null || !_active) return;
    try {
      await player.seek(to);
    } catch (_) {
      // Playback ended meanwhile; nothing to move.
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    final AsyncValue<TalkSharedAudio?> state = ref.watch(
      talkSharedAudioProvider(widget.file),
    );
    if (state case AsyncData<TalkSharedAudio?>(value: null)) {
      return widget.fallback;
    }
    final TalkSharedAudio? audio = state.value;
    final bool voice = widget.file.isVoiceMessage;
    final Duration length = audio?.length ?? Duration.zero;
    final double max = length.inMilliseconds.toDouble();
    final double value = _at.inMilliseconds.toDouble().clamp(0, max);
    return SizedBox(
      width: AppSizes.audioMessageWidth,
      child: Row(
        children: <Widget>[
          Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              widget.avatar,
              if (voice)
                Positioned(
                  right: -AppSpacing.xs,
                  bottom: -AppSpacing.xs,
                  child: ExcludeSemantics(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.primary,
                        shape: BoxShape.circle,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.xxs),
                        child: Icon(
                          AppIcons.mic_outlined,
                          size: AppSizes.iconSmall - AppSpacing.xs,
                          color: colors.onPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          // The button sits level with the track, the time below the track.
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    IconButton(
                      tooltip: _playing
                          ? (voice
                                ? l10n.communityPauseVoice
                                : l10n.communityPauseAudio)
                          : (voice
                                ? l10n.communityPlayVoice
                                : l10n.communityPlayAudio),
                      icon: _starting || audio == null
                          ? const SizedBox.square(
                              dimension: AppSizes.iconSmall,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              _playing
                                  ? AppIcons.pause_outlined
                                  : AppIcons.play_outlined,
                            ),
                      onPressed: audio == null ? null : () => _toggle(audio),
                    ),
                    Expanded(
                      child: Semantics(
                        label: l10n.communityAudioPosition,
                        child: Slider(
                          // Neutral track: the bubble already carries the colour.
                          activeColor: colors.primary,
                          inactiveColor: colors.outline,
                          thumbColor: colors.primary,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm,
                            vertical: AppSpacing.md,
                          ),
                          value: max > 0 ? value : 0,
                          max: max > 0 ? max : 1,
                          semanticFormatterCallback: (double v) =>
                              _clock(Duration(milliseconds: v.round())),
                          onChanged: max > 0
                              ? (double v) => setState(
                                  () => _at = Duration(milliseconds: v.round()),
                                )
                              : null,
                          onChangeEnd: max > 0
                              ? (double v) =>
                                    _seek(Duration(milliseconds: v.round()))
                              : null,
                        ),
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    start: AppSizes.minTouchTarget + AppSpacing.sm,
                  ),
                  child: Text(
                    audio == null
                        ? '–:––'
                        : _clock(_active || _at > Duration.zero ? _at : length),
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The sender of a message as a small round picture: in a direct chat the
/// other person's Nextcloud picture (Talk serves it as the room's), else
/// their initials. Pictures of group members would need Nextcloud's general
/// avatar endpoint, which the app does not call. Decorative: the bubble names
/// the sender.
class _SenderAvatar extends StatelessWidget {
  const _SenderAvatar({required this.message, required this.room});

  final TalkMessage message;
  final TalkRoom? room;

  @override
  Widget build(BuildContext context) {
    if (room case final TalkRoom r
        when !message.isOwn && r.type == TalkRoomType.oneToOne) {
      return TalkRoomAvatar(room: r);
    }
    return ChatInitialsAvatar(
      name: message.authorName,
      // The bubble already has the plate's usual colour.
      color: context.colors.surface,
    );
  }
}
