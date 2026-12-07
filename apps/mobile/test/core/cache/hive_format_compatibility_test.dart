// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';

/// Boxes written by hive_ce 2.19.3, the version the store builds shipped
/// with: a plain and an AES-encrypted one, each with an overwritten and a
/// deleted key in the file. An update must open them as they are, or every
/// cache, saved event and to-do on the device would be gone after it.
///
/// The fixture key is the synthetic sequence 0..31, never a real device key.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('hive_compat_');
    for (final String name in <String>['plain_cache', 'encrypted_cache']) {
      await File('test/fixtures/hive_2_19/$name.hive')
          .copy('${dir.path}/$name.hive');
    }
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  final List<int> key = List<int>.generate(32, (int i) => i);

  for (final (String how, Future<void> Function(String path) init)
      in <(String, Future<void> Function(String))>[
        ('Hive.init', (String path) async => Hive.init(path)),
        // What the app calls on a device. hive_ce_flutter 2.6 then computes
        // the frame checksums through zlib instead of in Dart; a checksum
        // that came out different would cut every box short on open.
        (
          'Hive.initFlutter, as on a device',
          (String path) => Hive.initFlutter(path),
        ),
      ]) {
    group(how, () {
      setUp(() => init(dir.path));

      for (final (String name, HiveCipher? Function() cipher)
          in <(String, HiveCipher? Function())>[
            ('plain_cache', () => null),
            ('encrypted_cache', () => HiveAesCipher(key)),
          ]) {
        test('reads the $name box written by hive_ce 2.19.3', () async {
          final Box<String> box = await Hive.openBox<String>(
            name,
            encryptionCipher: cipher(),
          );

          expect(box.keys.toSet(), <String>{'news:de', 'overwritten', 'large'});
          expect(
            box.get('news:de'),
            '{"titel":"Prüfungsanmeldung – Demo","ß":"äöü €"}',
          );
          expect(box.get('overwritten'), 'second');
          expect(box.containsKey('deleted'), isFalse);
          expect(
            box.get('large'),
            List<String>.filled(9000, 'demo-zeile').join('\n'),
          );

          // Still writable in place, and the write survives a reopen.
          await box.put('after-update', 'ok');
          await box.close();
          final Box<String> reopened = await Hive.openBox<String>(
            name,
            encryptionCipher: cipher(),
          );
          expect(reopened.get('after-update'), 'ok');
          expect(reopened.get('overwritten'), 'second');
        });
      }
    });
  }
}
