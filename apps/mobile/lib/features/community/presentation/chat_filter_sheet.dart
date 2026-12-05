// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/widgets/section_header.dart';
import '../../../l10n/l10n.dart';
import '../application/chat_list_controller.dart';
import '../domain/chat_list.dart';

/// The filter in the Chats header. Changed settings show as a filled icon
/// with a dot and a tooltip that says so — never by colour alone.
class ChatFilterButton extends ConsumerWidget {
  const ChatFilterButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final bool active = !ref.watch(chatListOptionsProvider).isDefault;
    return IconButton(
      tooltip: active ? l10n.chatsFilterActive : l10n.chatsFilter,
      isSelected: active,
      icon: Badge(
        isLabelVisible: active,
        smallSize: AppSpacing.sm,
        child: Icon(
          active ? AppIcons.filter_alt : AppIcons.filter_alt_outlined,
        ),
      ),
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (BuildContext _) => const _FilterSheet(),
      ),
    );
  }
}

class _FilterSheet extends ConsumerWidget {
  const _FilterSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final ChatListOptions options = ref.watch(chatListOptionsProvider);
    final ChatListOptionsController controller = ref.read(
      chatListOptionsProvider.notifier,
    );
    const EdgeInsets inset = EdgeInsets.symmetric(horizontal: AppSpacing.xl);
    Widget heading(String label) => Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.lg,
        AppSpacing.xl,
        AppSpacing.xs,
      ),
      child: Eyebrow(label),
    );
    Widget sort(ChatSort value, String label) {
      final bool on = options.sort == value;
      return Semantics(
        inMutuallyExclusiveGroup: true,
        checked: on,
        child: ListTile(
          contentPadding: inset,
          leading: Icon(
            on
                ? AppIcons.radio_button_checked
                : AppIcons.radio_button_unchecked,
          ),
          title: Text(label),
          onTap: () => controller.update(options.copyWith(sort: value)),
        ),
      );
    }

    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: inset,
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        l10n.chatsFilter,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: options.isDefault ? null : controller.reset,
                    icon: const Icon(AppIcons.restart_alt),
                    label: Text(l10n.chatsFilterReset),
                  ),
                ],
              ),
            ),
            heading(l10n.chatsSortTitle),
            sort(ChatSort.activity, l10n.chatsSortActivity),
            sort(ChatSort.unreadFirst, l10n.chatsSortUnread),
            sort(ChatSort.name, l10n.chatsSortName),
            heading(l10n.chatsShowTitle),
            SwitchListTile(
              contentPadding: inset,
              title: Text(l10n.chatsUnreadOnly),
              value: options.unreadOnly,
              onChanged: (bool v) =>
                  controller.update(options.copyWith(unreadOnly: v)),
            ),
            SwitchListTile(
              contentPadding: inset,
              title: Text(l10n.chatsFavoritesFirst),
              value: options.favoritesFirst,
              onChanged: (bool v) =>
                  controller.update(options.copyWith(favoritesFirst: v)),
            ),
            SwitchListTile(
              contentPadding: inset,
              title: Text(l10n.chatsShowArchived),
              value: options.showArchived,
              onChanged: (bool v) =>
                  controller.update(options.copyWith(showArchived: v)),
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
        ),
      ),
    );
  }
}
