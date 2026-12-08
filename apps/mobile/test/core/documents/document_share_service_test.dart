// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// A shared document is a plaintext copy outside the encrypted stores: a
/// grade report, a mail attachment. It must not stay on the device for good.
library;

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
