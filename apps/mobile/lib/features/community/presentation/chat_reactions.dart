// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../l10n/l10n.dart';
import '../domain/chat_layout.dart';
import '../domain/talk_message.dart';
import 'community_messages.dart';

/// The reactions a double tap offers first, as in most messengers.
const List<String> kQuickReactions = <String>[
  '👍',
  '❤️',
  '😂',
  '😮',
  '😢',
  '🙏',
];

/// What [showReactionBar] answers when the plus was chosen.
const String kMoreReactions = '+';

/// Size of an emoji in the bar and the picker.
const double _emojiSize = 26;

/// Opens the reaction bar beside [anchor] (a bubble's rectangle in global
/// coordinates): the quick reactions and a plus for any other emoji. Answers
/// the emoji chosen, [kMoreReactions] for the plus, or `null`.
Future<String?> showReactionBar(
  BuildContext context, {
  required Rect anchor,
  required Set<String> own,
}) {
  HapticFeedback.selectionClick();
  return showGeneralDialog<String>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 160),
    pageBuilder: (BuildContext dialog, _, _) =>
        _ReactionBarLayout(anchor: anchor, own: own),
    transitionBuilder: (_, Animation<double> animation, _, Widget child) =>
        FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.85, end: 1).animate(
              CurvedAnimation(parent: animation, curve: Curves.easeOutBack),
            ),
            child: child,
          ),
        ),
  );
}

class _ReactionBarLayout extends StatelessWidget {
  const _ReactionBarLayout({required this.anchor, required this.own});

  final Rect anchor;
  final Set<String> own;

  @override
  Widget build(BuildContext context) {
    final Size screen = MediaQuery.sizeOf(context);
    final EdgeInsets safe = MediaQuery.paddingOf(context);
    const double height = AppSizes.minTouchTarget + AppSpacing.sm * 2;
    // Above the bubble when it fits, else below it.
    final bool above = anchor.top - height - AppSpacing.sm > safe.top;
    final double top = above
        ? anchor.top - height - AppSpacing.sm
        : (anchor.bottom + AppSpacing.sm).clamp(
            safe.top,
            screen.height - safe.bottom - height,
          );
    return Stack(
      children: <Widget>[
        Positioned(
          top: top,
          left: AppSpacing.md,
          right: AppSpacing.md,
          child: Align(
            alignment: anchor.center.dx > screen.width / 2
                ? Alignment.centerRight
                : Alignment.centerLeft,
            child: ReactionRow(
              own: own,
              onPick: (String emoji) => Navigator.of(context).pop(emoji),
              elevated: true,
            ),
          ),
        ),
      ],
    );
  }
}

/// The quick reactions and a plus, in a pill. Used by the double-tap bar
/// and at the top of a message's actions.
class ReactionRow extends StatelessWidget {
  const ReactionRow({
    required this.own,
    required this.onPick,
    this.elevated = false,
    super.key,
  });

  final Set<String> own;
  final ValueChanged<String> onPick;
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    return Material(
      color: elevated ? colors.surface : colors.surfaceVariant,
      elevation: elevated ? 6 : 0,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (final String emoji in kQuickReactions)
                EmojiButton(
                  emoji: emoji,
                  selected: own.contains(emoji),
                  onTap: () => onPick(emoji),
                ),
              IconButton(
                tooltip: l10n.chatReactionMore,
                icon: const Icon(AppIcons.add_reaction_outlined),
                onPressed: () => onPick(kMoreReactions),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One emoji to pick, 48 dp square. A chosen one sits on a round plate and
/// says so to screen readers.
class EmojiButton extends StatelessWidget {
  const EmojiButton({
    required this.emoji,
    required this.onTap,
    this.selected = false,
    super.key,
  });

  final String emoji;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: selected ? context.l10n.chatReactionSelected(emoji) : emoji,
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: AppSizes.minTouchTarget / 2,
        child: SizedBox.square(
          dimension: AppSizes.minTouchTarget,
          child: Center(
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? colors.primaryContainer : null,
                border: selected
                    ? Border.all(color: colors.primary, width: AppSizes.rule)
                    : null,
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xs),
                child: Text(
                  emoji,
                  style: const TextStyle(fontSize: _emojiSize, height: 1.15),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A reaction under a message: emoji and count. Tap toggles the own
/// reaction, a long press shows who reacted. The own one has a heavier
/// outline and a bold count, not only another colour.
class ReactionPill extends StatelessWidget {
  const ReactionPill({
    required this.emoji,
    required this.count,
    required this.own,
    required this.onTap,
    required this.onLongPress,
    super.key,
  });

  final String emoji;
  final int count;
  final bool own;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      button: true,
      selected: own,
      label: own
          ? l10n.communityReactionOwn(emoji, count)
          : l10n.communityReaction(emoji, count),
      onLongPressHint: l10n.chatReactorsHint,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        customBorder: const StadiumBorder(),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSizes.minTouchTarget),
          child: Center(
            widthFactor: 1,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: own ? colors.primaryContainer : colors.surface,
                shape: StadiumBorder(
                  side: BorderSide(
                    color: own ? colors.primary : colors.outline,
                    width: own ? AppSizes.rule : AppSizes.hairline,
                  ),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xxs,
                ),
                child: Text.rich(
                  TextSpan(
                    children: <InlineSpan>[
                      TextSpan(
                        text: emoji,
                        style: const TextStyle(fontSize: AppSizes.iconSmall),
                      ),
                      if (count > 1) ...<InlineSpan>[
                        const WidgetSpan(child: SizedBox(width: AppSpacing.xs)),
                        TextSpan(
                          text: '$count',
                          style: text.labelMedium?.copyWith(
                            color: own
                                ? colors.onPrimaryContainer
                                : colors.textPrimary,
                            fontWeight: own ? FontWeight.w700 : null,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A curated set per category; anything else comes from the keyboard.
List<(String Function(AppLocalizations), String, List<String>)> _categories =
    <(String Function(AppLocalizations), String, List<String>)>[
      (
        (AppLocalizations l) => l.chatEmojiSmileys,
        '😀',
        _split(
          '😀 😃 😄 😁 😆 😅 🤣 😂 🙂 🙃 😉 😊 😇 🥰 😍 🤩 😘 😋 😛 😜 🤪 😝 '
          '🤗 🤭 🤫 🤔 🤐 🤨 😐 😑 😶 😏 😒 🙄 😬 😌 😔 😪 😴 😷 🤒 🤕 🤢 '
          '🤧 🥵 🥶 🥴 😵 🤯 🥳 😎 🤓 🧐 😕 😟 🙁 😮 😯 😲 😳 🥺 😦 😧 😨 '
          '😰 😥 😢 😭 😱 😖 😣 😞 😓 😩 😫 🥱 😤 😡 😠 🤬 😈 💀 🤡 👻 👽 🤖',
        ),
      ),
      (
        (AppLocalizations l) => l.chatEmojiPeople,
        '👍',
        _split(
          '👍 👎 👌 🤌 🤏 ✌️ 🤞 🤟 🤘 🤙 👈 👉 👆 👇 ☝️ ✋ 🤚 🖐️ 🖖 👋 👏 '
          '🙌 👐 🤲 🤝 🙏 ✍️ 💪 🦾 🧠 👀 👁️ 🫶 🙋 🙆 🙅 🤷 🤦 🙇 💁 🧑‍🎓 '
          '🧑‍🏫 🧑‍💻 🧑‍🔬 🏃 🚶 💃 🕺 👯 🧘',
        ),
      ),
      (
        (AppLocalizations l) => l.chatEmojiNature,
        '🐶',
        _split(
          '🐶 🐱 🐭 🐹 🐰 🦊 🐻 🐼 🐨 🐯 🦁 🐮 🐷 🐸 🐵 🐔 🐧 🐦 🦆 🦉 🐝 '
          '🦋 🐌 🐞 🐢 🐍 🐙 🐬 🐳 🦒 🦔 🌵 🌲 🌳 🌴 🌱 🌿 🍀 🍁 🍂 🌷 🌹 '
          '🌻 🌸 🌞 🌝 🌙 ⭐ 🌟 ⚡ 🔥 🌈 ☀️ ⛅ 🌧️ ⛄ ❄️ 🌊',
        ),
      ),
      (
        (AppLocalizations l) => l.chatEmojiFood,
        '🍕',
        _split(
          '🍏 🍎 🍐 🍊 🍋 🍌 🍉 🍇 🍓 🍒 🍑 🥭 🍍 🥥 🥝 🍅 🥑 🥦 🥕 🌽 🥔 '
          '🥐 🥖 🥨 🧀 🥚 🍳 🥞 🧇 🥓 🍔 🍟 🍕 🌭 🥪 🌮 🌯 🥗 🍝 🍜 🍲 🍛 '
          '🍣 🍱 🥟 🍦 🍰 🎂 🧁 🍩 🍪 🍫 🍬 ☕ 🍵 🧃 🥤 🧋 🍺 🍻 🥂 🍷',
        ),
      ),
      (
        (AppLocalizations l) => l.chatEmojiActivities,
        '🎓',
        _split(
          '🎓 📚 📖 📝 ✏️ 📎 📌 📅 ⏰ 💻 🖥️ 📱 🔬 🧪 📊 💡 🎯 🏆 🥇 🎉 🎊 '
          '🎈 🎁 🎮 🎲 🎸 🎧 🎤 🎬 📷 ⚽ 🏀 🏐 🎾 🏓 🚴 🏊 🧗 🚌 🚆 🚲 🛴 '
          '🚗 ✈️ 🗺️ 🏠 🏫 🏛️ ⛺ 🎡',
        ),
      ),
      (
        (AppLocalizations l) => l.chatEmojiSymbols,
        '❤️',
        _split(
          '❤️ 🧡 💛 💚 💙 💜 🖤 🤍 🤎 💔 ❣️ 💕 💞 💓 💗 💖 💘 💯 ✅ ☑️ ✔️ '
          '❌ ❎ ➕ ➖ ❓ ❗ ‼️ ⁉️ 💤 💬 💭 🗯️ 🔔 🔕 ⚠️ 🚫 ⭕ 🆗 🆒 🆕 🔝 '
          '⬆️ ⬇️ ➡️ ⬅️ 🔁 🔄 ⏳ ⌛ 🏁 🚩 🇩🇪 🇪🇺 🏳️‍🌈',
        ),
      ),
    ];

List<String> _split(String list) => List<String>.unmodifiable(
  list.split(' ').where((String e) => e.isNotEmpty),
);

/// The whole emoji choice: the emojis used last in this chat, the curated
/// categories, and the keyboard for anything else. Answers one emoji.
Future<String?> showChatEmojiPicker(
  BuildContext context, {
  List<String> inChat = const <String>[],
}) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (BuildContext sheet) => FractionallySizedBox(
    heightFactor: 0.7,
    child: _EmojiPicker(inChat: inChat),
  ),
);

class _EmojiPicker extends StatefulWidget {
  const _EmojiPicker({required this.inChat});

  final List<String> inChat;

  @override
  State<_EmojiPicker> createState() => _EmojiPickerState();
}

class _EmojiPickerState extends State<_EmojiPicker> {
  final TextEditingController _typed = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  /// The keyboard's emoji: taken as soon as exactly one is typed.
  void _onTyped(String value) {
    final String emoji = value.trim();
    if (emoji.isEmpty) {
      setState(() => _error = null);
    } else if (isSingleEmoji(emoji)) {
      Navigator.of(context).pop(emoji);
    } else {
      setState(() => _error = context.l10n.chatEmojiInvalid);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    // The recent ones carry a clock, as keyboards mark them; every other
    // category shows one of its own emojis.
    final List<(String, Widget, List<String>)> tabs =
        <(String, Widget, List<String>)>[
          if (widget.inChat.isNotEmpty)
            (
              l10n.chatEmojiRecent,
              const Icon(AppIcons.schedule_outlined),
              widget.inChat,
            ),
          for (final (String Function(AppLocalizations), String, List<String>) c
              in _categories)
            (
              c.$1(l10n),
              Text(c.$2, style: const TextStyle(fontSize: _emojiSize)),
              c.$3,
            ),
        ];
    return DefaultTabController(
      length: tabs.length,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.gutter,
              0,
              AppSpacing.gutter,
              AppSpacing.sm,
            ),
            child: Text(
              l10n.chatEmojiPickerTitle,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
            child: TextField(
              controller: _typed,
              onChanged: _onTyped,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                hintText: l10n.chatEmojiTypeHint,
                errorText: _error,
                prefixIcon: const Icon(AppIcons.add_reaction_outlined),
              ),
            ),
          ),
          TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: <Widget>[
              for (final (String label, Widget icon, List<String> _) in tabs)
                Tab(
                  child: Semantics(
                    label: label,
                    excludeSemantics: true,
                    child: Tooltip(message: label, child: icon),
                  ),
                ),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: <Widget>[
                for (final (String _, Widget _, List<String> emojis) in tabs)
                  GridView.extent(
                    maxCrossAxisExtent: AppSizes.minTouchTarget + AppSpacing.sm,
                    padding: const EdgeInsets.all(AppSpacing.md),
                    children: <Widget>[
                      for (final String e in emojis)
                        EmojiButton(
                          emoji: e,
                          onTap: () => Navigator.of(context).pop(e),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Who reacted with what, loaded from Talk when the sheet opens.
Future<void> showReactorsSheet(
  BuildContext context,
  Future<Map<String, List<TalkReactor>>> Function() load,
) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (BuildContext sheet) => _Reactors(load: load),
);

class _Reactors extends StatefulWidget {
  const _Reactors({required this.load});

  final Future<Map<String, List<TalkReactor>>> Function() load;

  @override
  State<_Reactors> createState() => _ReactorsState();
}

class _ReactorsState extends State<_Reactors> {
  late final Future<Map<String, List<TalkReactor>>> _future = widget.load();

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final TextTheme text = Theme.of(context).textTheme;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.6,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.gutter,
              0,
              AppSpacing.gutter,
              AppSpacing.sm,
            ),
            child: Text(l10n.chatReactorsTitle, style: text.titleMedium),
          ),
          Flexible(
            child: FutureBuilder<Map<String, List<TalkReactor>>>(
              future: _future,
              builder:
                  (
                    BuildContext context,
                    AsyncSnapshot<Map<String, List<TalkReactor>>> snap,
                  ) {
                    if (snap.hasError) {
                      return Padding(
                        padding: const EdgeInsets.all(AppSpacing.gutter),
                        child: Text(communityFailureMessage(l10n, snap.error!)),
                      );
                    }
                    final Map<String, List<TalkReactor>>? who = snap.data;
                    if (who == null) {
                      return const Padding(
                        padding: EdgeInsets.all(AppSpacing.xl),
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }
                    return ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
                      children: <Widget>[
                        for (final MapEntry<String, List<TalkReactor>> e
                            in who.entries)
                          for (final TalkReactor r in e.value)
                            ListTile(
                              leading: Text(
                                e.key,
                                style: const TextStyle(fontSize: _emojiSize),
                              ),
                              title: Text(_name(l10n, r)),
                              minTileHeight: AppSizes.minTouchTarget,
                            ),
                      ],
                    );
                  },
            ),
          ),
        ],
      ),
    );
  }

  static String _name(AppLocalizations l10n, TalkReactor r) {
    if (r.isSelf) return l10n.communityYou;
    final String name = r.displayName.isEmpty
        ? l10n.chatReactorUnknown
        : r.displayName;
    return r.isGuest ? l10n.chatReactorGuest(name) : name;
  }
}
