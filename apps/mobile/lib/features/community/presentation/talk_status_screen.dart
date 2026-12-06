// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_metrics.dart';
import '../../../core/widgets/screen_scaffold.dart';
import '../../../core/widgets/section_header.dart';
import '../../../l10n/l10n.dart';
import '../application/community_controllers.dart';
import '../application/talk_status_controller.dart';
import '../domain/talk_capabilities.dart';
import '../domain/talk_user_status.dart';
import 'talk_status_widgets.dart';

/// The account's own status in Nextcloud's `user_status` app: the state at
/// once, the message on "save". Nothing of it is stored on the device.
class TalkStatusScreen extends ConsumerStatefulWidget {
  const TalkStatusScreen({super.key});

  @override
  ConsumerState<TalkStatusScreen> createState() => _TalkStatusScreenState();
}

class _TalkStatusScreenState extends ConsumerState<TalkStatusScreen> {
  final TextEditingController _icon = TextEditingController();
  final TextEditingController _message = TextEditingController();
  TalkStatusClear _clear = TalkStatusClear.never;

  /// The ready-made message the fields came from, while unchanged.
  TalkPredefinedStatus? _suggestion;
  bool _filled = false;
  bool _saving = false;

  @override
  void dispose() {
    _icon.dispose();
    _message.dispose();
    super.dispose();
  }

  TalkOwnStatusController get _status =>
      ref.read(talkOwnStatusProvider.notifier);

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _attempt(Future<void> Function() change, {String? done}) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await change();
      if (mounted && done != null) _say(done);
    } catch (_) {
      if (mounted) _say(context.l10n.chatStatusFailed);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _fill(TalkUserStatus status) {
    if (_filled) return;
    _filled = true;
    _icon.text = status.icon ?? '';
    _message.text = status.message ?? '';
  }

  void _use(TalkPredefinedStatus suggestion) => setState(() {
    _suggestion = suggestion;
    _icon.text = suggestion.icon;
    _message.text = suggestion.message;
    _clear = suggestion.clear;
  });

  Future<void> _save() async {
    final AppLocalizations l10n = context.l10n;
    final String icon = _icon.text.trim();
    final String message = _message.text.trim();
    if (!isValidStatusIcon(icon)) {
      _say(l10n.chatStatusEmojiInvalid);
      return;
    }
    final TalkPredefinedStatus? s = _suggestion;
    final bool unchanged = s != null && s.icon == icon && s.message == message;
    await _attempt(
      () => unchanged
          ? _status.setPredefined(s, clear: _clear)
          : _status.setMessage(icon: icon, message: message, clear: _clear),
      done: l10n.chatStatusSaved,
    );
  }

  Future<void> _remove() => _attempt(() async {
    await _status.clearMessage();
    if (!mounted) return;
    setState(() {
      _icon.clear();
      _message.clear();
      _suggestion = null;
      _clear = TalkStatusClear.never;
    });
  });

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final AsyncValue<TalkUserStatus?> state = ref.watch(talkOwnStatusProvider);
    final TalkCapabilities? caps = ref.watch(talkCapabilitiesProvider).value;
    final List<TalkPredefinedStatus> suggestions =
        ref.watch(talkPredefinedStatusesProvider).value ??
        const <TalkPredefinedStatus>[];
    final TalkUserStatus? status = state.value;
    if (status != null) _fill(status);

    final Widget body;
    if (status == null) {
      body = Center(
        child: state.isLoading
            ? const CircularProgressIndicator()
            : Padding(
                padding: EdgeInsets.all(context.metrics.screenPadding),
                child: Text(
                  l10n.chatStatusLoadFailed,
                  textAlign: TextAlign.center,
                ),
              ),
      );
    } else {
      body = ListView(
        padding: const EdgeInsets.only(bottom: AppSpacing.xxl),
        children: <Widget>[
          _Note(text: l10n.chatStatusVisibleNote),
          SectionHeader(label: l10n.chatStatusAvailability),
          _PresenceChoice(
            selected: status.presence,
            busy: caps?.userStatusBusy ?? false,
            enabled: !_saving,
            onChanged: (TalkPresence p) =>
                _attempt(() => _status.setPresence(p)),
          ),
          SectionHeader(label: l10n.chatStatusMessage),
          _MessageFields(
            icon: _icon,
            message: _message,
            emoji: caps?.userStatusEmoji ?? true,
            clear: _clear,
            clearAt: status.clearAt,
            onEdited: () {
              if (_suggestion != null) setState(() => _suggestion = null);
            },
            onClear: (TalkStatusClear c) => setState(() => _clear = c),
          ),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: context.metrics.screenPadding,
            ),
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: <Widget>[
                if (status.hasMessage)
                  OutlinedButton(
                    onPressed: _saving ? null : _remove,
                    child: Text(l10n.chatStatusRemove),
                  ),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(l10n.chatStatusSave),
                ),
              ],
            ),
          ),
          if (suggestions.isNotEmpty) ...<Widget>[
            SectionHeader(label: l10n.chatStatusSuggestions),
            for (final TalkPredefinedStatus s in suggestions)
              ListTile(
                contentPadding: EdgeInsets.symmetric(
                  horizontal: context.metrics.screenPadding,
                ),
                leading: ExcludeSemantics(
                  child: SizedBox(
                    width: AppSizes.listAvatar,
                    child: Center(
                      child: Text(
                        s.icon,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ),
                ),
                title: Text(s.message),
                subtitle: Text(statusClearLabel(l10n, s.clear)),
                selected: _suggestion == s,
                onTap: _saving ? null : () => _use(s),
              ),
          ],
        ],
      );
    }
    return ScreenScaffold(title: l10n.chatStatus, body: body);
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        context.metrics.screenPadding,
        AppSpacing.lg,
        context.metrics.screenPadding,
        0,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            AppIcons.public_outlined,
            size: AppSizes.iconSmall,
            color: colors.textSecondary,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              text,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

class _PresenceChoice extends StatelessWidget {
  const _PresenceChoice({
    required this.selected,
    required this.busy,
    required this.enabled,
    required this.onChanged,
  });

  final TalkPresence selected;
  final bool busy;
  final bool enabled;
  final ValueChanged<TalkPresence> onChanged;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    String? hint(TalkPresence p) => switch (p) {
      TalkPresence.dnd => l10n.chatPresenceDndHint,
      TalkPresence.invisible => l10n.chatPresenceInvisibleHint,
      _ => null,
    };
    return RadioGroup<TalkPresence>(
      // Offline is never chosen; nothing is marked until a choice is made.
      groupValue: selected.isChoosable ? selected : null,
      onChanged: (TalkPresence? p) {
        if (p != null && p != selected && enabled) onChanged(p);
      },
      child: Column(
        children: <Widget>[
          for (final TalkPresence p in TalkPresence.values)
            if (p.isChoosable && (p != TalkPresence.busy || busy))
              RadioListTile<TalkPresence>.adaptive(
                value: p,
                enabled: enabled,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: context.metrics.screenPadding - AppSpacing.sm,
                ),
                title: Text(presenceLabel(l10n, p)),
                subtitle: switch (hint(p)) {
                  final String text => Text(text),
                  null => null,
                },
                secondary: ExcludeSemantics(
                  child: Icon(
                    presenceIcon(p),
                    color: presenceColour(context, p),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

class _MessageFields extends StatelessWidget {
  const _MessageFields({
    required this.icon,
    required this.message,
    required this.emoji,
    required this.clear,
    required this.clearAt,
    required this.onEdited,
    required this.onClear,
  });

  static const double _emojiWidth = 72;

  final TextEditingController icon;
  final TextEditingController message;
  final bool emoji;
  final TalkStatusClear clear;
  final DateTime? clearAt;
  final VoidCallback onEdited;
  final ValueChanged<TalkStatusClear> onClear;

  String? _until(BuildContext context) {
    final DateTime? at = clearAt?.toLocal();
    if (at == null) return null;
    final String locale = Localizations.localeOf(context).toLanguageTag();
    final DateTime now = DateTime.now();
    final bool today =
        at.year == now.year && at.month == now.month && at.day == now.day;
    final String time = today
        ? DateFormat.Hm(locale).format(at)
        : DateFormat.MMMEd(locale).add_Hm().format(at);
    return context.l10n.chatStatusUntil(time);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final String? until = _until(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        context.metrics.screenPadding,
        0,
        context.metrics.screenPadding,
        AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (emoji) ...<Widget>[
                SizedBox(
                  width: _emojiWidth,
                  child: TextField(
                    controller: icon,
                    textAlign: TextAlign.center,
                    inputFormatters: <TextInputFormatter>[
                      LengthLimitingTextInputFormatter(kMaxStatusIconLength),
                    ],
                    decoration: InputDecoration(
                      labelText: l10n.chatStatusEmoji,
                    ),
                    onChanged: (_) => onEdited(),
                  ),
                ),
                const SizedBox(width: AppSpacing.fieldGapInline),
              ],
              Expanded(
                child: TextField(
                  controller: message,
                  maxLength: kMaxStatusMessageLength,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: l10n.chatStatusMessage,
                    hintText: l10n.chatStatusMessageHint,
                    helperText: until,
                  ),
                  onChanged: (_) => onEdited(),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.fieldGap),
          DropdownButtonFormField<TalkStatusClear>(
            // A suggestion sets its own time; the key takes it over.
            key: ValueKey<TalkStatusClear>(clear),
            initialValue: clear,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: l10n.chatStatusClearAfter,
              prefixIcon: const Icon(AppIcons.timelapse_outlined),
            ),
            items: <DropdownMenuItem<TalkStatusClear>>[
              for (final TalkStatusClear c in TalkStatusClear.values)
                DropdownMenuItem<TalkStatusClear>(
                  value: c,
                  child: Text(statusClearLabel(l10n, c)),
                ),
            ],
            onChanged: (TalkStatusClear? c) {
              if (c != null) onClear(c);
            },
          ),
        ],
      ),
    );
  }
}
