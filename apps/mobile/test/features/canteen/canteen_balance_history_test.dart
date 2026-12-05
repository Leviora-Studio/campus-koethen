// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/features/canteen/data/canteen_balance_history.dart';
import 'package:campus_koethen/features/canteen/domain/canteen_balance_apdu.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'reads and replaces the encrypted balance saved by earlier versions',
    () async {
      const String key = 'canteen.card.last_balance.v1';
      FlutterSecureStorage.setMockInitialValues(<String, String>{
        key: '{"cents":1250,"readAt":"2026-07-01T10:00:00.000Z"}',
      });

      const CanteenBalanceHistory history = CanteenBalanceHistory();
      final SavedCanteenBalance? previous = await history.read();
      expect(previous?.balance.euroAmount, '12.50');
      expect(previous?.readAt, DateTime.utc(2026, 7, 1, 10));

      final DateTime now = DateTime.utc(2026, 7, 2, 9);
      await history.write(const CanteenBalance(milliEuros: -1234), now);

      final SavedCanteenBalance? saved = await history.read();
      expect(saved?.balance.euroAmount, '-1.23');
      expect(saved?.readAt, now);
    },
  );
}
