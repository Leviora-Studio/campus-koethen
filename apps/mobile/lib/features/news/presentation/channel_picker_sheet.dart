// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import "package:campus_koethen/core/theme/app_icons.dart";

import '../../../core/network/loaded.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_metrics.dart';
import '../../../core/theme/hex_color.dart';
import '../../../core/widgets/state_views.dart';
import '../../../l10n/l10n.dart';
import '../application/channel_subscriptions.dart';
import '../application/news_providers.dart';
import '../data/news_models.dart';

/// Lets the user subscribe to and unsubscribe from channels.
///
/// The list is built entirely from the API response — there is no hard-coded
/// channel anywhere in the app.
///
/// Used in two places: inside the feed's filter sheet, and full-screen from the
/// settings. The filter sheet carries its own heading, so [showTitle] is what
/// keeps the settings page from losing one.
class ChannelPickerList extends ConsumerWidget {
  const ChannelPickerList({
    this.showTitle = false,
    this.location,
    this.embedded = false,
    super.key,
  });

  final bool showTitle;
  final String? location;
  final bool embedded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final AsyncValue<Loaded<List<NewsChannel>>> channels = ref.watch(
      newsChannelsProvider,
    );
    final ChannelSubscriptionState subscriptions = ref.watch(
      channelSubscriptionProvider,
    );

    return switch (channels) {
      AsyncLoading<Loaded<List<NewsChannel>>>() when !channels.hasValue =>
        const Padding(
          padding: EdgeInsets.all(AppSpacing.xl),
          child: LoadingView(),
        ),
      AsyncError<Loaded<List<NewsChannel>>>(:final Object error) => Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: ErrorView(
          failure: error,
          onRetry: () => ref.invalidate(newsChannelsProvider),
        ),
      ),
      _ => _buildList(
        context,
        ref,
        l10n,
        channels.requireValue.value
            .where(
              (channel) =>
                  location == null || channel.location?.slug == location,
            )
            .toList(),
        subscriptions,
      ),
    };
  }

  Widget _buildList(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    List<NewsChannel> channels,
    ChannelSubscriptionState subscriptions,
  ) {
    if (channels.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: EmptyView(
          icon: AppIcons.rss_feed_outlined,
          title: l10n.newsNoChannelsAvailableTitle,
          message: l10n.newsNoChannelsAvailableMessage,
        ),
      );
    }

    final Widget list = ListView.builder(
      shrinkWrap: true,
      primary: false,
      physics: embedded ? const NeverScrollableScrollPhysics() : null,
      itemCount: channels.length,
      itemBuilder: (BuildContext context, int index) {
        final NewsChannel channel = channels[index];
        final bool subscribed = subscriptions.isSubscribed(channel.slug);
        return SwitchListTile(
          value: subscribed,
          title: Text(channel.name),
          secondary: switch (parseHexColor(channel.colorHex)) {
            final Color color => Icon(
              AppIcons.circle_outlined,
              color: color,
              size: AppSizes.iconSmall,
            ),
            null => null,
          },
          // The subscription state is spelled out in words, so it is
          // never communicated by the switch colour alone.
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (channel.location case final location?) Text(location.name),
              if (channel.description != null) Text(channel.description!),
              Text(
                subscribed
                    ? l10n.newsChannelSelected(channel.name)
                    : l10n.newsChannelDeselected(channel.name),
              ),
            ],
          ),
          onChanged: (bool value) => ref
              .read(channelSubscriptionProvider.notifier)
              .setSubscribed(channel.slug, subscribed: value),
        );
      },
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (showTitle)
          Padding(
            padding: EdgeInsets.fromLTRB(
              context.metrics.screenPadding,
              0,
              context.metrics.screenPadding,
              AppSpacing.sm,
            ),
            child: Semantics(
              header: true,
              child: Text(
                l10n.newsChannelPickerTitle,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
          ),
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: context.metrics.screenPadding,
          ),
          child: Text(
            l10n.newsChannelCountLabel(
              subscriptions.selectedAmong(channels).length,
            ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (embedded) list else Flexible(child: list),
      ],
    );
  }
}
