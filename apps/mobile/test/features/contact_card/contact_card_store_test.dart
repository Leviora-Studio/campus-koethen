// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:campus_koethen/core/cache/encrypted_box.dart';
import 'package:campus_koethen/features/contact_card/contact_card.dart';
import 'package:campus_koethen/features/contact_card/contact_card_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

ContactCardStore _store() => ContactCardStore(
  EncryptedBox(
    boxName: 'contact-test',
    keyStorageKey: 'contact-test-key',
    initializeHive: () async {},
    discardUnreadable: false,
  ),
);

void main() {
  test(
    'saved contacts reopen offline with an encrypted picture copy and can be deleted',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'contact-card-test-',
      );
      addTearDown(() async {
        await Hive.close();
        await directory.delete(recursive: true);
      });
      Hive.init(directory.path);
      FlutterSecureStorage.setMockInitialValues({});
      final store = _store();
      const link = 'https://cloud.hs-anhalt.de/s/DemoToken';
      const talkId = 'offline-demo-id';
      const contactId = 'demo-local-contact';
      final picture = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a+YQAAAAASUVORK5CYII=',
      );

      await store.saveContact(
        contactId,
        ContactCard(
          {ContactField.name: 'Offline Demo'},
          talkId: talkId,
          imageLink: link,
        ),
        picture,
      );
      await Hive.close();

      final encryptedBytes = await File(
        '${directory.path}/contact-test.hive',
      ).readAsBytes();
      final onDisk = latin1.decode(encryptedBytes);
      expect(onDisk, isNot(contains(link)));
      expect(onDisk, isNot(contains(talkId)));
      expect(onDisk, isNot(contains(base64Encode(picture))));

      final reopened = _store();
      final contact = (await reopened.readContacts()).single;
      expect(contact.id, contactId);
      expect(contact.card.talkId, talkId);
      expect(await reopened.readPicture(contactId), isA<Uint8List>());
      expect(await reopened.readPicture(contactId), picture);
      await reopened.deleteContact(contactId);
      expect(await reopened.readContacts(), isEmpty);
      expect(await reopened.readPicture(contactId), isNull);
    },
  );
}
