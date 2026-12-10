// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// A shared document is a plaintext copy outside the encrypted stores: a
/// grade report, a mail attachment. It must not stay on the device for good.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:campus_koethen/core/documents/app_document.dart';
import 'package:campus_koethen/core/documents/document_share_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart';

void main() {
  late Directory temp;
  late List<ShareParams> shared;
  late DocumentShareService service;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('document-share-');
    addTearDown(() => temp.deleteSync(recursive: true));
    shared = <ShareParams>[];
    service = DocumentShareService(
      temporaryDirectory: () async => temp,
      share: (ShareParams params) async => shared.add(params),
    );
  });

  AppDocument document(String filename) => AppDocument(
    filename: filename,
    mediaType: 'application/pdf',
    bytes: Uint8List.fromList(<int>[1, 2, 3]),
  );

  test('shares a copy under the document\'s safe name', () async {
    await service.share(document('../Notenspiegel.pdf'));

    final XFile file = shared.single.files!.single;
    expect(file.name, 'Notenspiegel.pdf');
    expect(file.mimeType, 'application/pdf');
    expect(File(file.path).readAsBytesSync(), <int>[1, 2, 3]);
    expect(File(file.path).parent.parent.path, temp.path);
  });

  test('a new share removes the copies of earlier ones', () async {
    final Directory pluginCopies = Directory('${temp.path}/share_plus')
      ..createSync();
    File('${pluginCopies.path}/older.pdf').writeAsBytesSync(<int>[9]);
    await service.share(document('erste.pdf'));
    final String first = shared.single.files!.single.path;

    await service.share(document('zweite.pdf'));

    expect(File(first).existsSync(), isFalse);
    expect(pluginCopies.existsSync(), isFalse);
    expect(File(shared.last.files!.single.path).existsSync(), isTrue);
  });

  test('a second tap while a share sheet is open is dropped', () async {
    // A double tap shared twice: the second share emptied the folder while
    // the first share sheet was still handing its copy to another app. Then
    // it waited instead, and a second share sheet opened once the first one
    // was closed.
    final Completer<void> firstOpened = Completer<void>();
    final Completer<void> firstSheet = Completer<void>();
    final List<String> handedOut = <String>[];
    final DocumentShareService slow = DocumentShareService(
      temporaryDirectory: () async => temp,
      share: (ShareParams params) async {
        handedOut.add(params.files!.single.path);
        if (handedOut.length == 1) {
          firstOpened.complete();
          await firstSheet.future;
        }
      },
    );

    // Writing the copy is real file I/O: wait for the sheet itself, not for
    // a number of event loop turns.
    final Future<void> first = slow.share(document('erste.pdf'));
    await firstOpened.future;
    await DocumentShareService(
      temporaryDirectory: () async => temp,
      share: (ShareParams params) async =>
          handedOut.add(params.files!.single.path),
    ).share(document('zweite.pdf'));

    expect(handedOut, hasLength(1));
    expect(File(handedOut.single).existsSync(), isTrue);

    firstSheet.complete();
    await first;
    expect(handedOut, hasLength(1));
    await service.share(document('dritte.pdf'));
    expect(shared, hasLength(1));
  });

  test(
    'a share sheet that never reports back blocks sharing only a while',
    () async {
      // share_plus does not always learn that its sheet was closed. Sharing
      // then stayed blocked until the app was restarted.
      final Completer<void> opened = Completer<void>();
      final DocumentShareService stuck = DocumentShareService(
        temporaryDirectory: () async => temp,
        share: (ShareParams params) {
          opened.complete();
          return Completer<void>().future;
        },
        sheetTimeout: const Duration(seconds: 1),
      );

      final Future<void> first = stuck.share(document('erste.pdf'));
      await opened.future;
      await service.share(document('zweite.pdf'));
      expect(shared, isEmpty);

      // Returns without an error: the sheet may well still be open.
      await first;
      await service.share(document('dritte.pdf'));
      expect(shared, hasLength(1));
    },
  );

  test('a failed share does not hold up the next one', () async {
    final DocumentShareService failing = DocumentShareService(
      temporaryDirectory: () async => temp,
      share: (ShareParams params) async =>
          throw const FileSystemException('demo'),
    );

    await expectLater(
      failing.share(document('erste.pdf')),
      throwsA(isA<FileSystemException>()),
    );
    expect(Directory('${temp.path}/campi_share').existsSync(), isFalse);
    await service.share(document('zweite.pdf'));

    expect(shared, hasLength(1));
  });

  test('a dismissed share removes the plaintext copy immediately', () async {
    final DocumentShareService dismissed = DocumentShareService(
      temporaryDirectory: () async => temp,
      shareResult: (ShareParams params) async {
        shared.add(params);
        return ShareResult.unavailable;
      },
    );
    await dismissed.share(document('vertraulich.pdf'));
    expect(File(shared.single.files!.single.path).existsSync(), isTrue);

    final DocumentShareService cancelled = DocumentShareService(
      temporaryDirectory: () async => temp,
      shareResult: (ShareParams params) async {
        shared.add(params);
        return const ShareResult('', ShareResultStatus.dismissed);
      },
    );
    await cancelled.share(document('vertraulich.pdf'));
    expect(File(shared.last.files!.single.path).existsSync(), isFalse);
  });

  test('clearing removes every copy and tolerates none being there', () async {
    await service.share(document('bericht.pdf'));
    final String copy = shared.single.files!.single.path;

    await clearSharedDocumentCopies(() async => temp);
    await clearSharedDocumentCopies(() async => temp);

    expect(File(copy).existsSync(), isFalse);
  });

  test('a temporary directory that cannot be found is no failure', () async {
    await clearSharedDocumentCopies(
      () async => throw const FileSystemException('demo'),
    );
  });
}
