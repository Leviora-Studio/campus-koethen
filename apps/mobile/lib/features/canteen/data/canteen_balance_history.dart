// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';

import '../../../core/security/app_secure_storage.dart';
import '../domain/canteen_balance_apdu.dart';

typedef SavedCanteenBalance = ({CanteenBalance balance, DateTime readAt});

class CanteenBalanceHistory {
  const CanteenBalanceHistory();

  static const String _key = 'canteen.card.last_balance.v1';

  Future<SavedCanteenBalance?> read() async {
    try {
      final String? stored = await appSecureStorage().read(key: _key);
      if (stored == null) return null;
      if (jsonDecode(stored) case {
        'cents': final int cents,
        'readAt': final String timestamp,
      }) {
        final DateTime? readAt = DateTime.tryParse(timestamp);
        if (readAt != null) {
          return (
            balance: CanteenBalance(milliEuros: cents * 10),
            readAt: readAt,
          );
        }
      }
    } on Object {
      // The card can still be read when the device store is unavailable.
    }
    return null;
  }

  Future<void> write(CanteenBalance balance, DateTime readAt) async {
    final int cents = (balance.milliEuros.abs() + 5) ~/ 10;
    try {
      await appSecureStorage().write(
        key: _key,
        value: jsonEncode(<String, Object>{
          'cents': balance.milliEuros < 0 ? -cents : cents,
          'readAt': readAt.toUtc().toIso8601String(),
        }),
      );
    } on Object {
      // Storage failure must not hide a successful reading.
    }
  }
}
