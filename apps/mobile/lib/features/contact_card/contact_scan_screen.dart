// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:app_settings/app_settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_zxing/scanner.dart';

import '../../core/theme/app_dimensions.dart';
import '../../core/widgets/screen_scaffold.dart';
import '../../l10n/l10n.dart';
import 'contact_card.dart';
import 'contact_card_widgets.dart';

class ContactScanScreen extends StatefulWidget {
  const ContactScanScreen({super.key});

  @override
  State<ContactScanScreen> createState() => _ContactScanScreenState();
}

class _ContactScanScreenState extends State<ContactScanScreen> {
  late final _controller = ScannerController(
    formats: const {BarcodeFormat.qrCode},
    detection: DetectionMode.distinct,
  );
  bool _invalid = false;
  bool _done = false;

  void _onDetect(BarcodeCapture capture) {
    if (_done || !mounted || ModalRoute.of(context)?.isCurrent != true) return;
    try {
      final card = ContactCard.decode(capture.barcode.text);
      _done = true;
      Navigator.pop(context, card);
    } on FormatException {
      if (!_invalid) setState(() => _invalid = true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ScreenScaffold(
      title: l10n.contactScan,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: _invalid
                ? ContactStatus(l10n.contactInvalidQr)
                : Text(l10n.contactScanHint),
          ),
          Expanded(
            child: BarcodeScanner(
              controller: _controller,
              onDetect: _onDetect,
              errorBuilder: (context, _) => Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ContactStatus(l10n.contactScanError),
                      OutlinedButton(
                        onPressed: AppSettings.openAppSettings,
                        child: Text(l10n.moreSettings),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
