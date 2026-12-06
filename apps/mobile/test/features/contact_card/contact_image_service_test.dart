// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:typed_data';

import 'package:campus_koethen/features/contact_card/contact_image_service.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_account.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_contact_image.dart';
import 'package:campus_koethen/features/nextcloud/domain/nextcloud_failure.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late _Cloud cloud;
  late _Journal journal;
  late ContactImageService service;
  late NextcloudCredential? current;
  late int generation;
  late DateTime now;

  setUp(() {
    cloud = _Cloud();
    journal = _Journal();
    current = _account('demo');
    generation = 0;
    now = DateTime(2026, 12, 31, 23);
    service = ContactImageService(
      cloud: cloud,
      journal: journal,
      readCredential: () async => current,
      sessionGeneration: () => generation,
      now: () => now,
    );
  });

  test('tracks confirmation and expires three calendar days later', () async {
    final share = await service.publish(Uint8List(1));
    expect(share.expiry.value, '2027-01-03');
    expect(journal.entries.single.expiry, share.expiry);
    expect(cloud.events, ['upload', 'share']);
    await service.cleanup();
    expect(cloud.events, ['upload', 'share']);
    now = DateTime(2027, 1, 3, 12);
    await service.cleanup();
    expect(cloud.events, ['upload', 'share']);
    now = DateTime(2027, 1, 4);
    await service.cleanup();
    await service.cleanup();
    expect(cloud.events, ['upload', 'share', 'delete']);
    expect(journal.entries, isEmpty);
  });

  test('does not expose failed shares and retries pending cleanup', () async {
    cloud.failShare = true;
    cloud.failDelete = true;
    await expectLater(
      service.publish(Uint8List(1)),
      throwsA(isA<NextcloudFailure>()),
    );
    expect(journal.entries.single.expiry, isNull);
    expect(cloud.events, ['upload', 'share', 'delete']);
    current = _account('other-demo');
    await service.cleanup();
    current = null;
    await service.cleanup();
    expect(cloud.events, ['upload', 'share', 'delete']);
    current = _account('demo');
    cloud.failDelete = false;
    await service.cleanup();
    expect(journal.entries, isEmpty);
  });

  test(
    'upload failures prevent sharing and collisions are never deleted',
    () async {
      cloud.uploadFailure = NextcloudFailureKind.alreadyExists;
      await expectLater(
        service.publish(Uint8List(1)),
        throwsA(isA<NextcloudFailure>()),
      );
      expect(cloud.events, ['upload']);
      expect(journal.entries, isEmpty);
      cloud.uploadFailure = NextcloudFailureKind.timeout;
      await expectLater(
        service.publish(Uint8List(1)),
        throwsA(isA<NextcloudFailure>()),
      );
      expect(cloud.events, ['upload', 'upload', 'delete']);
    },
  );

  test(
    'account changes during upload leave the copy pending for its owner',
    () async {
      cloud.onUpload = () {
        current = _account('other-demo');
        generation++;
      };
      await expectLater(
        service.publish(Uint8List(1)),
        throwsA(isA<NextcloudFailure>()),
      );
      expect(cloud.events, ['upload']);
      await service.cleanup();
      expect(cloud.events, ['upload']);
      current = _account('demo');
      await service.cleanup();
      expect(cloud.events, ['upload', 'delete']);
    },
  );

  test('revocation and retry keep the folder of an older share', () async {
    final record = ContactImageRecord(
      owner: 'demo',
      filename: 'contact-card-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.png',
      folder: ContactImageFolder.legacy,
      expiry: ContactImageExpiry.afterCreation(now),
      shareId: 7,
    );
    await journal.putImage(record);
    cloud.failDelete = true;
    await expectLater(service.remove(record), throwsA(isA<NextcloudFailure>()));
    expect(journal.entries.single.folder, ContactImageFolder.legacy);
    cloud.failDelete = false;
    await service.cleanup();
    expect(cloud.events, ['revoke', 'delete', 'delete']);
    expect(cloud.deletedFolders, [
      ContactImageFolder.legacy,
      ContactImageFolder.legacy,
    ]);
    expect(journal.entries, isEmpty);
  });

  test(
    'confirmed early removal revokes share and retries the copy deletion',
    () async {
      await service.publish(Uint8List(1));
      cloud.failDelete = true;
      await expectLater(
        service.remove(journal.entries.single),
        throwsA(isA<NextcloudFailure>()),
      );
      expect(journal.entries.single.expiry, isNull);
      cloud.failDelete = false;
      await service.cleanup();
      expect(cloud.events, ['upload', 'share', 'revoke', 'delete', 'delete']);
      expect(journal.entries, isEmpty);
    },
  );
}

NextcloudCredential _account(String user) => NextcloudCredential(
  server: 'https://cloud.hs-anhalt.de',
  loginName: user,
  userId: user,
  appPassword: 'fixture-only',
);

class _Journal implements ContactImageJournal {
  final records = <String, ContactImageRecord>{};
  List<ContactImageRecord> get entries => records.values.toList();

  @override
  Future<List<ContactImageRecord>> readImages() async => entries;
  @override
  Future<void> putImage(ContactImageRecord record) async {
    records[record.filename] = record;
  }

  @override
  Future<void> deleteImage(ContactImageRecord record) async {
    records.remove(record.filename);
  }
}

class _Cloud implements NextcloudContactImages {
  final events = <String>[];
  final deletedFolders = <ContactImageFolder>[];
  NextcloudFailureKind? uploadFailure;
  bool failShare = false;
  bool failDelete = false;
  void Function()? onUpload;

  @override
  Future<String?> uploadContactImage(
    NextcloudCredential account,
    String filename,
    Uint8List bytes,
  ) async {
    events.add('upload');
    onUpload?.call();
    if (uploadFailure case final kind?) throw NextcloudFailure(kind);
    return '"demo-etag"';
  }

  @override
  Future<NextcloudContactShare> shareContactImage(
    NextcloudCredential account,
    String filename,
    ContactImageExpiry expiry,
  ) async {
    events.add('share');
    if (failShare) {
      throw const NextcloudFailure(NextcloudFailureKind.shareFailed);
    }
    return NextcloudContactShare(
      link: Uri.parse('https://cloud.hs-anhalt.de/s/DemoToken'),
      expiry: ContactImageExpiry.parse('${expiry.value} 23:59:59')!,
      shareId: 7,
    );
  }

  @override
  Future<void> revokeContactImageShare(
    NextcloudCredential account,
    int shareId,
  ) async {
    events.add('revoke');
  }

  @override
  Future<void> deleteContactImage(
    NextcloudCredential account,
    String filename, {
    String? expectedEtag,
    ContactImageFolder folder = ContactImageFolder.shared,
  }) async {
    events.add('delete');
    deletedFolders.add(folder);
    if (failDelete) throw const NextcloudFailure(NextcloudFailureKind.timeout);
  }

  @override
  Future<Uint8List> downloadContactImage(Uri link) async => Uint8List(0);
}
