// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_metrics.dart';
import '../../../core/widgets/screen_scaffold.dart';
import '../../../core/widgets/state_views.dart';
import '../../../l10n/l10n.dart';
import '../application/talk_chat_controller.dart';
import '../domain/talk_poll.dart';
import 'community_messages.dart';

/// Talk polls (spreed `poll` API): create one in a group, vote, see the
/// results and, for its author or a moderator, end it.
class TalkPollFormScreen extends ConsumerStatefulWidget {
  const TalkPollFormScreen({required this.token, super.key});

  final String token;

  @override
  ConsumerState<TalkPollFormScreen> createState() => _TalkPollFormScreenState();
}

class _TalkPollFormScreenState extends ConsumerState<TalkPollFormScreen> {
  final TextEditingController _question = TextEditingController();
  final List<TextEditingController> _options = <TextEditingController>[
    TextEditingController(),
    TextEditingController(),
  ];
  bool _multiple = false;
  bool _hidden = false;
  bool _busy = false;
  bool _showErrors = false;

  @override
  void dispose() {
    _question.dispose();
    for (final TextEditingController c in _options) {
      c.dispose();
    }
    super.dispose();
  }

  List<String> get _answers => <String>[
    for (final TextEditingController c in _options)
      if (c.text.trim().isNotEmpty) c.text.trim(),
  ];

  String? _optionsError(AppLocalizations l10n) {
    final List<String> answers = _answers;
    if (answers.length < 2) return l10n.communityPollOptionsRequired;
    if (answers.toSet().length != answers.length) {
      return l10n.communityPollOptionsDistinct;
    }
    return null;
  }

  Future<void> _create() async {
    final AppLocalizations l10n = context.l10n;
    if (_question.text.trim().isEmpty || _optionsError(l10n) != null) {
      setState(() => _showErrors = true);
      return;
    }
    setState(() => _busy = true);
    try {
      await ref
          .read(talkChatControllerProvider(widget.token).notifier)
          .createPoll(
            question: _question.text,
            options: _answers,
            hiddenResults: _hidden,
            multipleChoice: _multiple,
          );
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(communityFailureMessage(l10n, error))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _addOption() => setState(() => _options.add(TextEditingController()));

  void _removeOption(int index) {
    final TextEditingController removed = _options[index];
    setState(() => _options.removeAt(index));
    removed.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final TextTheme text = Theme.of(context).textTheme;
    final String? optionsError = _showErrors ? _optionsError(l10n) : null;
    return ScreenScaffold(
      title: l10n.communityPollCreateTitle,
      body: ListView(
        padding: EdgeInsets.symmetric(
          horizontal: context.metrics.screenPadding,
          vertical: AppSpacing.lg,
        ),
        children: <Widget>[
          TextField(
            controller: _question,
            enabled: !_busy,
            maxLength: kMaxPollQuestionLength,
            minLines: 1,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: l10n.communityPollQuestion,
              errorText: _showErrors && _question.text.trim().isEmpty
                  ? l10n.communityPollQuestionRequired
                  : null,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppSpacing.fieldGap),
          for (int i = 0; i < _options.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.fieldGap),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _options[i],
                      enabled: !_busy,
                      maxLength: kMaxPollOptionLength,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        labelText: l10n.communityPollOption(i + 1),
                        counterText: '',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  if (_options.length > 2)
                    IconButton(
                      tooltip: l10n.communityPollRemoveOption(i + 1),
                      icon: const Icon(AppIcons.remove_circle_outline),
                      onPressed: _busy ? null : () => _removeOption(i),
                    ),
                ],
              ),
            ),
          if (optionsError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Text(
                optionsError,
                style: text.bodySmall?.copyWith(color: context.colors.error),
              ),
            ),
          if (_options.length < kMaxPollOptions)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: _busy ? null : _addOption,
                icon: const Icon(AppIcons.add),
                label: Text(l10n.communityPollAddOption),
              ),
            ),
          const SizedBox(height: AppSpacing.sm),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _multiple,
            onChanged: _busy ? null : (bool v) => setState(() => _multiple = v),
            title: Text(l10n.communityPollMultiple),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _hidden,
            onChanged: _busy ? null : (bool v) => setState(() => _hidden = v),
            title: Text(l10n.communityPollHidden),
            subtitle: Text(
              _hidden
                  ? l10n.communityPollHiddenHint
                  : l10n.communityPollPublicHint,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          FilledButton.icon(
            onPressed: _busy ? null : _create,
            icon: _busy
                ? const SizedBox.square(
                    dimension: AppSizes.iconSmall,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(AppIcons.poll_outlined),
            label: Text(l10n.communityPollCreate),
          ),
        ],
      ),
    );
  }
}

/// A poll in the chat: its question and a button that opens it.
class TalkPollCard extends StatelessWidget {
  const TalkPollCard({required this.poll, required this.onOpen, super.key});

  final TalkPollRef poll;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final TextTheme text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            const Icon(AppIcons.poll_outlined, size: AppSizes.iconSmall),
            const SizedBox(width: AppSpacing.xs),
            Text(l10n.communityPollLabel, style: text.labelMedium),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(poll.question, style: text.titleSmall),
        const SizedBox(height: AppSpacing.xs),
        OutlinedButton(onPressed: onOpen, child: Text(l10n.communityPollOpen)),
      ],
    );
  }
}

/// Opens [ref] in a sheet: vote, results, end.
Future<void> showTalkPollSheet(
  BuildContext context, {
  required String token,
  required TalkPollRef ref,
  required bool isModerator,
}) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (BuildContext _) =>
      _PollSheet(token: token, pollRef: ref, isModerator: isModerator),
);

class _PollSheet extends ConsumerStatefulWidget {
  const _PollSheet({
    required this.token,
    required this.pollRef,
    required this.isModerator,
  });

  final String token;
  final TalkPollRef pollRef;
  final bool isModerator;

  @override
  ConsumerState<_PollSheet> createState() => _PollSheetState();
}

class _PollSheetState extends ConsumerState<_PollSheet> {
  TalkPoll? _poll;
  Object? _error;
  bool _busy = false;

  /// The reader chose to vote again.
  bool _changing = false;
  Set<int> _choice = <int>{};

  TalkChatController get _chat =>
      ref.read(talkChatControllerProvider(widget.token).notifier);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final TalkPoll poll = await _chat.loadPoll(widget.pollRef.id);
      if (mounted) _show(poll);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  void _show(TalkPoll poll) => setState(() {
    _poll = poll;
    _choice = <int>{...poll.votedSelf};
    _changing = false;
  });

  Future<void> _run(Future<TalkPoll> Function() action) async {
    setState(() => _busy = true);
    try {
      final TalkPoll poll = await action();
      if (mounted) _show(poll);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(communityFailureMessage(context.l10n, error))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _end() async {
    final AppLocalizations l10n = context.l10n;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialog) => AlertDialog(
        title: Text(l10n.communityPollEndConfirmTitle),
        content: Text(l10n.communityPollEndConfirmBody),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(l10n.communityCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(l10n.communityPollEndConfirm),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      await _run(() => _chat.closePoll(widget.pollRef.id));
    }
  }

  void _toggle(TalkPoll poll, int option) => setState(() {
    if (!poll.multipleChoice) {
      _choice = <int>{option};
    } else if (!_choice.remove(option)) {
      if (poll.maxVotes == 0 || _choice.length < poll.maxVotes) {
        _choice.add(option);
      }
    }
  });

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final TalkPoll? poll = _poll;
    final Widget body;
    if (poll != null) {
      body = _content(context, poll);
    } else if (_error case final Object error) {
      body = EmptyView(
        icon: AppIcons.error_outline,
        message: communityFailureMessage(l10n, error),
        action: FilledButton.icon(
          onPressed: _load,
          icon: const Icon(AppIcons.refresh),
          label: Text(l10n.actionRetry),
        ),
      );
    } else {
      body = const Padding(
        padding: EdgeInsets.all(AppSpacing.xl),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xl,
            0,
            AppSpacing.xl,
            AppSpacing.xl,
          ),
          child: body,
        ),
      ),
    );
  }

  Widget _content(BuildContext context, TalkPoll poll) {
    final AppLocalizations l10n = context.l10n;
    final TextTheme text = Theme.of(context).textTheme;
    final AppColors colors = context.colors;
    final bool voting = poll.isOpen && (!poll.hasVoted || _changing);
    final bool resultsShown = !voting && poll.votes != null;
    final List<String> facts = <String>[
      if (!poll.isOpen) l10n.communityPollClosed,
      poll.multipleChoice
          ? l10n.communityPollSeveral
          : l10n.communityPollSingle,
      if (poll.isOpen && poll.hiddenResults) l10n.communityPollResultsLater,
      if (poll.authorName.isNotEmpty) l10n.communityPollBy(poll.authorName),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            const Icon(AppIcons.poll_outlined, size: AppSizes.iconSmall),
            const SizedBox(width: AppSpacing.xs),
            Text(l10n.communityPollLabel, style: text.labelMedium),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Semantics(
          header: true,
          child: Text(poll.question, style: text.titleMedium),
        ),
        const SizedBox(height: AppSpacing.xs),
        for (final String fact in facts)
          Text(
            fact,
            style: text.bodySmall?.copyWith(color: colors.textSecondary),
          ),
        const SizedBox(height: AppSpacing.md),
        if (voting)
          ..._voting(context, poll)
        else if (resultsShown)
          ..._results(context, poll)
        else if (poll.hasVoted)
          Text(l10n.communityPollVotedHidden),
        if (poll.isOpen && poll.hasVoted && !_changing) ...<Widget>[
          const SizedBox(height: AppSpacing.md),
          OutlinedButton(
            onPressed: _busy ? null : () => setState(() => _changing = true),
            child: Text(l10n.communityPollChangeVote),
          ),
        ],
        if (poll.isOpen && (poll.isOwn || widget.isModerator)) ...<Widget>[
          const SizedBox(height: AppSpacing.sm),
          TextButton(
            onPressed: _busy ? null : _end,
            child: Text(l10n.communityPollEnd),
          ),
        ],
      ],
    );
  }

  List<Widget> _voting(BuildContext context, TalkPoll poll) {
    final AppLocalizations l10n = context.l10n;
    final List<Widget> options = <Widget>[
      for (int i = 0; i < poll.options.length; i++)
        poll.multipleChoice
            ? CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _choice.contains(i),
                onChanged: _busy ? null : (_) => _toggle(poll, i),
                title: Text(poll.options[i]),
              )
            : RadioListTile<int>(
                contentPadding: EdgeInsets.zero,
                value: i,
                enabled: !_busy,
                title: Text(poll.options[i]),
              ),
    ];
    return <Widget>[
      if (poll.multipleChoice)
        ...options
      else
        RadioGroup<int>(
          groupValue: _choice.isEmpty ? null : _choice.first,
          onChanged: (int? v) {
            if (v != null && !_busy) _toggle(poll, v);
          },
          child: Column(children: options),
        ),
      const SizedBox(height: AppSpacing.md),
      FilledButton(
        onPressed: _busy || _choice.isEmpty
            ? null
            : () => _run(() => _chat.vote(poll.id, (_choice.toList()..sort()))),
        child: Text(l10n.communityPollVote),
      ),
    ];
  }

  List<Widget> _results(BuildContext context, TalkPoll poll) {
    final AppLocalizations l10n = context.l10n;
    final TextTheme text = Theme.of(context).textTheme;
    final AppColors colors = context.colors;
    final NumberFormat percent = NumberFormat.percentPattern(
      Localizations.localeOf(context).toLanguageTag(),
    );
    final int total = poll.totalVotes;
    return <Widget>[
      for (int i = 0; i < poll.options.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  if (poll.votedSelf.contains(i)) ...<Widget>[
                    Icon(
                      AppIcons.check_circle_outline,
                      size: AppSizes.iconSmall,
                      color: colors.primary,
                      semanticLabel: l10n.communityPollOwnChoice,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                  ],
                  Expanded(child: Text(poll.options[i], style: text.bodyLarge)),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.badge),
                child: LinearProgressIndicator(
                  value: total == 0 ? 0 : poll.votesFor(i) / total,
                  minHeight: AppSpacing.sm,
                  backgroundColor: colors.surfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                '${l10n.communityPollVotes(poll.votesFor(i))} · '
                '${percent.format(total == 0 ? 0 : poll.votesFor(i) / total)}',
                style: text.bodySmall?.copyWith(color: colors.textSecondary),
              ),
            ],
          ),
        ),
      if (poll.numVoters case final int voters)
        Text(l10n.communityPollVoters(voters), style: text.bodySmall),
    ];
  }
}
