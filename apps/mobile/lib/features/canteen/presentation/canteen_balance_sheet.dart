// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/locale/formatters.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/widgets/sheet_body.dart';
import '../../../l10n/l10n.dart';
import '../application/canteen_balance_providers.dart';
import '../data/canteen_balance_history.dart';
import '../domain/canteen_balance_apdu.dart';
import '../domain/canteen_balance_reader.dart';

Future<void> showCanteenBalanceSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (BuildContext _) => const CanteenBalanceSheet(),
    );

enum _BalanceSheetState {
  checking,
  reading,
  success,
  failure,
  notSupported,
  disabled,
}

/// Checks the card when opened explicitly and labels any earlier reading.
class CanteenBalanceSheet extends ConsumerStatefulWidget {
  const CanteenBalanceSheet({super.key});

  @override
  ConsumerState<CanteenBalanceSheet> createState() =>
      _CanteenBalanceSheetState();
}

class _CanteenBalanceSheetState extends ConsumerState<CanteenBalanceSheet> {
  _BalanceSheetState _state = _BalanceSheetState.checking;
  CanteenBalance? _balance;
  CanteenBalanceFailure? _failure;
  late final CanteenBalanceReader _reader;
  bool _cancelRequested = false;

  late final CanteenBalanceHistory _history;
  SavedCanteenBalance? _lastRead;

  @override
  void initState() {
    super.initState();
    _reader = ref.read(canteenBalanceReaderProvider);
    _history = ref.read(canteenBalanceHistoryProvider);
    unawaited(_restoreLastRead());
    unawaited(_checkAvailability());
  }

  Future<void> _restoreLastRead() async {
    final SavedCanteenBalance? saved = await _history.read();
    if (mounted && saved != null && _balance == null) {
      setState(() => _lastRead = saved);
    }
  }

  @override
  void dispose() {
    if (_state == _BalanceSheetState.reading && !_cancelRequested) {
      unawaited(_cancelSilently());
    }
    super.dispose();
  }

  Future<void> _checkAvailability() async {
    final CanteenBalanceAvailability availability;
    try {
      availability = await _reader.availability();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _state = _BalanceSheetState.failure;
        _failure = CanteenBalanceFailure.unknown;
      });
      return;
    }
    if (!mounted) return;
    if (availability == CanteenBalanceAvailability.available) {
      setState(() => _state = _BalanceSheetState.reading);
      unawaited(_read());
      return;
    }
    setState(() {
      _state = availability == CanteenBalanceAvailability.disabled
          ? _BalanceSheetState.disabled
          : _BalanceSheetState.notSupported;
    });
  }

  Future<void> _read() async {
    if (_state != _BalanceSheetState.reading) {
      setState(() {
        _state = _BalanceSheetState.reading;
        _balance = null;
        _failure = null;
      });
    }
    try {
      final CanteenBalance balance = await _reader.read(
        prompt: context.l10n.canteenBalanceScanPrompt,
      );
      unawaited(_history.write(balance, DateTime.now()));
      if (!mounted) return;
      setState(() {
        _balance = balance;
        _state = _BalanceSheetState.success;
      });
    } on CanteenBalanceReadException catch (error) {
      if (!mounted) return;
      setState(() {
        _failure = error.reason;
        _state = switch (error.reason) {
          CanteenBalanceFailure.notSupported => _BalanceSheetState.notSupported,
          CanteenBalanceFailure.disabled => _BalanceSheetState.disabled,
          _ => _BalanceSheetState.failure,
        };
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failure = CanteenBalanceFailure.unknown;
        _state = _BalanceSheetState.failure;
      });
    }
  }

  Future<void> _cancel() async {
    _cancelRequested = true;
    try {
      await _reader.cancel();
    } catch (_) {
      // Closing the transient surface is still the safe local outcome.
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _cancelSilently() async {
    try {
      await _reader.cancel();
    } catch (_) {
      // The sheet is already being removed; no UI remains for this failure.
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.xl + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SheetBody(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Semantics(
              header: true,
              child: Text(l10n.canteenBalanceTitle, style: text.headlineSmall),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(l10n.canteenBalanceExplanation, style: text.bodyLarge),
            const SizedBox(height: AppSpacing.sm),
            Text(
              l10n.canteenBalancePrivacy,
              style: text.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
            ),
            if (_lastRead case final SavedCanteenBalance saved
                when _state != _BalanceSheetState.success) ...<Widget>[
              const SizedBox(height: AppSpacing.md),
              Text(
                l10n.canteenCardLastRead(
                  DateFormat.yMMMd(
                    l10n.localeName,
                  ).add_jm().format(saved.readAt.toLocal()),
                ),
              ),
              Text(
                _formattedBalance(context, saved.balance),
                style: text.titleMedium,
              ),
            ],
            const SizedBox(height: AppSpacing.xl),
            Semantics(
              liveRegion: true,
              container: true,
              child: _status(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _status(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;

    return switch (_state) {
      _BalanceSheetState.checking => const Center(
        child: CircularProgressIndicator(),
      ),
      _BalanceSheetState.reading => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const SizedBox.square(
                dimension: AppSizes.icon,
                child: CircularProgressIndicator(strokeWidth: AppSizes.rule),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Text(
                  l10n.canteenBalanceReading,
                  style: text.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          OutlinedButton(
            onPressed: _cancel,
            child: Text(l10n.canteenBalanceCancel),
          ),
        ],
      ),
      _BalanceSheetState.success => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(l10n.canteenBalanceResultTitle, style: text.titleMedium),
          const SizedBox(height: AppSpacing.xs),
          Text(
            _formattedBalance(context, _balance!),
            style: text.displaySmall?.copyWith(
              color: colors.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.actionClose),
            ),
          ),
        ],
      ),
      _BalanceSheetState.notSupported => _UnavailableStatus(
        icon: AppIcons.nfc_off,
        title: l10n.canteenBalanceNotSupportedTitle,
        message: l10n.canteenBalanceNotSupportedMessage,
      ),
      _BalanceSheetState.disabled => _UnavailableStatus(
        icon: AppIcons.nfc_off,
        title: l10n.canteenBalanceDisabledTitle,
        message: l10n.canteenBalanceDisabledMessage,
      ),
      _BalanceSheetState.failure => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            l10n.canteenBalanceFailureTitle,
            style: text.titleMedium?.copyWith(color: colors.error),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(_failureMessage(l10n, _failure)),
          const SizedBox(height: AppSpacing.lg),
          FilledButton.icon(
            onPressed: _read,
            icon: const Icon(AppIcons.refresh),
            label: Text(l10n.actionRetry),
          ),
        ],
      ),
    };
  }

  static String _formattedBalance(
    BuildContext context,
    CanteenBalance balance,
  ) =>
      MoneyFormatter.format(
        amount: balance.euroAmount,
        currencyCode: 'EUR',
        locale: Localizations.localeOf(context).languageCode,
      ) ??
      balance.euroAmount;

  static String _failureMessage(
    AppLocalizations l10n,
    CanteenBalanceFailure? failure,
  ) => switch (failure) {
    CanteenBalanceFailure.cancelled => l10n.canteenBalanceCancelled,
    CanteenBalanceFailure.tagLost => l10n.canteenBalanceTagLost,
    CanteenBalanceFailure.unsupportedTag => l10n.canteenBalanceUnsupportedTag,
    CanteenBalanceFailure.invalidResponse => l10n.canteenBalanceInvalidResponse,
    CanteenBalanceFailure.busy => l10n.canteenBalanceBusy,
    _ => l10n.canteenBalanceUnknown,
  };
}

class _UnavailableStatus extends StatelessWidget {
  const _UnavailableStatus({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      Icon(icon, size: AppSizes.illustrationIcon),
      const SizedBox(height: AppSpacing.sm),
      Text(title, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: AppSpacing.xs),
      Text(message),
    ],
  );
}
