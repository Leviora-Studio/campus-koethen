// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../l10n/l10n.dart';
import '../../settings/domain/direct_service.dart';
import '../application/university_service_connector.dart';
import 'university_account_setup_sheet.dart';

class UniversityPasswordDialog extends ConsumerStatefulWidget {
  const UniversityPasswordDialog({super.key});

  @override
  ConsumerState<UniversityPasswordDialog> createState() =>
      _UniversityPasswordDialogState();
}

class _UniversityPasswordDialogState
    extends ConsumerState<UniversityPasswordDialog> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  String? _error;
  UniversityPasswordUpdateResult? _result;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    final previousFailures = _result?.failed ?? const <DirectService>{};
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _result = null;
    });
    try {
      final attempt = await ref
          .read(universityServiceConnectorProvider)
          .updatePassword(_password.text);
      if (!mounted) return;
      final failed = {...previousFailures, ...attempt.failed}
        ..removeAll(attempt.updated);
      final result = UniversityPasswordUpdateResult(
        updated: attempt.updated,
        failed: failed,
        savedPasswordUpdateFailed: attempt.savedPasswordUpdateFailed,
      );
      if (result.isComplete) {
        Navigator.of(context).pop(result);
      } else {
        setState(() => _result = result);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = universityAccountErrorMessage(
          context.l10n,
          DirectService.mail,
          error,
        );
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final result = _result;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        scrollable: true,
        title: Text(l10n.universityAccountChangePassword),
        content: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.universityAccountChangePasswordBody),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _password,
                enabled: !_busy,
                obscureText: _obscure,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: l10n.universityAccountNewPassword,
                  suffixIcon: IconButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() => _obscure = !_obscure),
                    tooltip: _obscure
                        ? l10n.mailShowPassword
                        : l10n.mailHidePassword,
                    icon: Icon(
                      _obscure
                          ? AppIcons.visibility_outlined
                          : AppIcons.visibility_off_outlined,
                    ),
                  ),
                ),
                validator: (value) => (value ?? '').isEmpty
                    ? l10n.universityAccountPasswordRequired
                    : null,
                onFieldSubmitted: (_) => _submit(),
              ),
              if (_busy) ...[
                const SizedBox(height: AppSpacing.md),
                LinearProgressIndicator(
                  semanticsLabel: l10n.universityAccountSetupBusy,
                ),
              ],
              if (_error != null) _status(context, _error!),
              if (result != null && result.failed.isNotEmpty)
                _status(
                  context,
                  l10n.universityAccountPasswordServicesFailed(
                    result.failed
                        .map((service) => universityServiceLabel(l10n, service))
                        .join(', '),
                  ),
                ),
              if (result?.savedPasswordUpdateFailed ?? false)
                _status(context, l10n.universityAccountPasswordStorageFailed),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(result),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: Text(l10n.mailAccountSave),
          ),
        ],
      ),
    );
  }

  Widget _status(BuildContext context, String message) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.md),
    child: Semantics(
      liveRegion: true,
      child: Text(
        message,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    ),
  );
}
