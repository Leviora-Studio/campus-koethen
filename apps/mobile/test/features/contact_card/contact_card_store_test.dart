// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:campus_koethen/core/cache/encrypted_box.dart';
import 'package:campus_koethen/features/contact_card/contact_card.dart';
import 'package:campus_koethen/features/contact_card/contact_card_store.dart';
import 'package:campus_koethen/features/contact_card/contact_image_service.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_contact_image.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

EncryptedBox _box() => EncryptedBox(
  boxName: 'contact-test',
  keyStorageKey: 'contact-test-key',
  initializeHive: () async {},
  discardUnreadable: false,
);

ContactCardStore _store() => ContactCardStore(_box());

void main() {
  test(
    'previously saved cards remain readable after removing profile links',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'contact-card-legacy-test-',
      );
      addTearDown(() async {
        await Hive.close();
        await directory.delete(recursive: true);
      });
      Hive.init(directory.path);
      FlutterSecureStorage.setMockInitialValues({});
      final box = _box();
      await box.writeChecked(
        'profile',
        jsonEncode({
          'fields': {'name': 'Demo', 'profile': 'https://example.invalid/demo'},
        }),
      );
      await box.writeChecked(
        'contact/demo',
        jsonEncode({
          'payload': 'CKC:1:{"profile":"https://example.invalid/demo"}',
        }),
      );

      await box.writeChecked(
        'publication/contact-card-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.png',
        jsonEncode({'owner': 'demo', 'expiry': '2027-01-03'}),
      );
      await box.writeChecked(
        'publication-v2/contact-card-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.png',
        jsonEncode({'owner': 'demo', 'expiry': '2027-01-03'}),
      );
      final store = ContactCardStore(box);
      final oldPublications = await store.readImages();
      expect(
        {
          for (final r in oldPublications)
            r.filename.substring(13, 14): r.folder,
        },
        {
          'a': ContactImageFolder.legacy,
          // The hidden folder of the previous version stays its copies' home.
          'b': ContactImageFolder.hidden,
        },
      );
      expect((await store.readProfile()).card.fields, {
        ContactField.name: 'Demo',
      });
      final legacy = (await store.readContacts()).single;
      expect(legacy.card.fields, isEmpty);
      expect(legacy.savedAt, isNull);
      await store.deleteContact(legacy.id);
      expect(await store.readContacts(), isEmpty);
    },
  );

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

      final card = ContactCard(
        {ContactField.name: 'Offline Demo'},
        talkId: talkId,
        imageLink: link,
      );
      await store.saveContact(contactId, card, picture);
      const category = 'Demo · Projektgruppe';
      await store.setCategory(contactId, ' $category ');
      await store.saveContact(contactId, card, picture);
      expect((await store.readContacts()).single.card.encode(), card.encode());
      final expiry = ContactImageExpiry.parse('2027-01-03 23:59:59')!;
      await store.putImage(
        ContactImageRecord(
          owner: 'demo',
          filename: 'contact-card-00000000000000000000000000000000.png',
          expiry: expiry,
        ),
      );
      await Hive.close();

      final encryptedBytes = await File(
        '${directory.path}/contact-test.hive',
      ).readAsBytes();
      final onDisk = latin1.decode(encryptedBytes);
      expect(onDisk, isNot(contains(category)));
      expect(onDisk, isNot(contains(link)));
      expect(onDisk, isNot(contains(talkId)));
      expect(onDisk, isNot(contains(base64Encode(picture))));

      final reopened = _store();
      final record = (await reopened.readImages()).single;
      expect(record.expiry, expiry);
      expect(record.folder, ContactImageFolder.shared);
      expect(record.expiry!.isDue(DateTime(2027, 1, 3, 12)), isFalse);
      final contact = (await reopened.readContacts()).single;
      expect(contact.id, contactId);
      expect(contact.card.talkId, talkId);
      expect(contact.category, category);
      expect(await reopened.readPicture(contactId), isA<Uint8List>());
      expect(await reopened.readPicture(contactId), picture);
      await reopened.setCategory(contactId, '');
      expect((await reopened.readContacts()).single.category, isNull);
      expect(await reopened.readPicture(contactId), picture);
      await reopened.deleteContact(contactId);
      expect(await reopened.readContacts(), isEmpty);
      expect(await reopened.readPicture(contactId), isNull);
    },
  );

  test('a saved card keeps the time it was first saved', () async {
    final directory = await Directory.systemTemp.createTemp(
      'contact-card-time-test-',
    );
    addTearDown(() async {
      await Hive.close();
      await directory.delete(recursive: true);
    });
    Hive.init(directory.path);
    FlutterSecureStorage.setMockInitialValues({});
    final store = _store();
    const id = 'demo-saved-at';
    final card = ContactCard({ContactField.name: 'Demo · Zeitpunkt'});
    final first = DateTime.utc(2026, 12, 1, 9, 30);

    await store.saveContact(id, card, null, now: first);
    await store.saveContact(id, card, null, now: DateTime.utc(2026, 12, 5));
    await store.setCategory(id, 'Demo · Gruppe');

    expect((await store.readContacts()).single.savedAt, first);
    await Hive.close();
    expect((await _store().readContacts()).single.savedAt, first);
  });

  test('one unreadable saved card does not hide the others', () async {
    final directory = await Directory.systemTemp.createTemp(
      'contact-card-unreadable-test-',
    );
    addTearDown(() async {
      await Hive.close();
      await directory.delete(recursive: true);
    });
    Hive.init(directory.path);
    FlutterSecureStorage.setMockInitialValues({});
    final box = _box();
    await box.writeChecked(
      'contact/broken',
      jsonEncode({'payload': 'not a contact card'}),
    );
    final store = ContactCardStore(box);
    await store.saveContact(
      'demo-readable',
      ContactCard({ContactField.name: 'Demo · Lesbar'}),
      null,
    );

    expect((await store.readContacts()).map((c) => c.id), ['demo-readable']);
  });
}
