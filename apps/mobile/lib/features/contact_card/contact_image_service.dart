// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:math';
import 'dart:typed_data';

import '../nextcloud/domain/nextcloud_account.dart';
import '../nextcloud/domain/nextcloud_contact_image.dart';
import '../nextcloud/domain/nextcloud_failure.dart';

class ContactImageRecord {
  const ContactImageRecord({
    required this.owner,
    required this.filename,
    this.expiry,
    this.shareId,
    this.etag,
  });

  final String owner;
  final String filename;
  // An entry without an expiry is eligible for cleanup immediately. It is
  // written before upload so an interrupted request cannot orphan the copy.
  final ContactImageExpiry? expiry;
  final int? shareId;
  final String? etag;
}

abstract interface class ContactImageJournal {
  Future<List<ContactImageRecord>> readImages();
  Future<void> putImage(ContactImageRecord record);
  Future<void> deleteImage(ContactImageRecord record);
}

class ContactImageService {
  ContactImageService({
    required this._cloud,
    required this._journal,
    required this._readCredential,
    required this._sessionGeneration,
    this._isSessionCurrent,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final NextcloudContactImages _cloud;
  final ContactImageJournal _journal;
  final Future<NextcloudCredential?> Function() _readCredential;
  final int Function() _sessionGeneration;

  /// Whether work begun in a session may go on; by default, while that
  /// session's generation is current. The app also stops once a logout has
  /// begun, before the generation moves.
  final bool Function(int generation)? _isSessionCurrent;
  final DateTime Function() _now;
  Future<void> _tail = Future.value();

  Future<NextcloudContactShare> publish(Uint8List png) => _serial(() async {
    final session = await _session();
    final filename = 'contact-card-${newContactCardId()}.png';
    var record = ContactImageRecord(
      owner: session.account.userId,
      filename: filename,
    );
    await _journal.putImage(record);
    _checkSession(session);
    final String? etag;
    try {
      etag = await _cloud.uploadContactImage(session.account, filename, png);
    } on NextcloudFailure catch (failure) {
      if (failure.kind == NextcloudFailureKind.alreadyExists) {
        // A confirmed conflict belongs to another operation. Never delete it.
        await _journal.deleteImage(record);
      } else {
        await _tryDelete(session, record);
      }
      rethrow;
    }
    record = ContactImageRecord(
      owner: record.owner,
      filename: filename,
      etag: etag,
    );
    try {
      if (etag != null) await _journal.putImage(record);
      _checkSession(session);
      final expiry = ContactImageExpiry.afterCreation(_now());
      final share = await _cloud.shareContactImage(
        session.account,
        filename,
        expiry,
      );
      record = ContactImageRecord(
        owner: record.owner,
        filename: filename,
        shareId: share.shareId,
        etag: etag,
      );
      _checkSession(session);
      if (share.expiry.value != expiry.value ||
          expiry != ContactImageExpiry.afterCreation(_now())) {
        throw const NextcloudFailure(NextcloudFailureKind.shareFailed);
      }
      await _journal.putImage(
        ContactImageRecord(
          owner: record.owner,
          filename: filename,
          expiry: share.expiry,
          shareId: share.shareId,
          etag: etag,
        ),
      );
      _checkSession(session);
      return share;
    } catch (_) {
      await _tryDelete(session, record);
      rethrow;
    }
  });

  Future<void> cleanup() => _serial(() async {
    try {
      final session = await _session();
      final entries = await _journal.readImages();
      final due = entries.where(
        (record) => record.expiry?.isDue(_now()) ?? true,
      );
      for (final record in due) {
        if (record.owner == session.account.userId) {
          await _tryDelete(session, record);
        }
      }
    } catch (_) {
      // Startup remains usable and a later launch can try again.
    }
  });

  Future<void> remove(ContactImageRecord record) => _serial(() async {
    final session = await _session();
    final records = await _journal.readImages();
    for (final stored in records) {
      if (stored.filename != record.filename ||
          stored.owner != session.account.userId) {
        continue;
      }
      await _delete(
        session,
        ContactImageRecord(
          owner: stored.owner,
          filename: stored.filename,
          shareId: stored.shareId,
          etag: stored.etag,
        ),
      );
      return;
    }
    throw const NextcloudFailure(NextcloudFailureKind.notConnected);
  });

  Future<Uint8List> download(Uri link) => _cloud.downloadContactImage(link);

  Future<void> _tryDelete(_Session session, ContactImageRecord record) async {
    try {
      await _delete(session, record);
    } catch (_) {
      // Leave the journal entry for the next start or explicit retry.
    }
  }

  Future<void> _delete(_Session session, ContactImageRecord record) async {
    _checkSession(session);
    if (record.owner != session.account.userId ||
        !isContactImageName(record.filename)) {
      throw const NextcloudFailure(NextcloudFailureKind.invalidResponse);
    }
    final id = record.shareId;
    if (record.expiry == null && id != null) {
      await _journal.putImage(record);
      _checkSession(session);
      await _cloud.revokeContactImageShare(session.account, id);
      record = ContactImageRecord(
        owner: record.owner,
        filename: record.filename,
        etag: record.etag,
      );
      await _journal.putImage(record);
      _checkSession(session);
    }
    await _cloud.deleteContactImage(
      session.account,
      record.filename,
      expectedEtag: record.etag,
    );
    await _journal.deleteImage(record);
  }

  Future<_Session> _session() async {
    final generation = _sessionGeneration();
    final account = await _readCredential();
    if (account == null) {
      throw const NextcloudFailure(NextcloudFailureKind.notConnected);
    }
    final session = (generation: generation, account: account);
    _checkSession(session);
    return session;
  }

  void _checkSession(_Session session) {
    final bool current =
        _isSessionCurrent?.call(session.generation) ??
        _sessionGeneration() == session.generation;
    if (!current) {
      throw const NextcloudFailure(NextcloudFailureKind.notConnected);
    }
  }

  Future<T> _serial<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}

typedef _Session = ({int generation, NextcloudCredential account});

String newContactCardId() {
  final random = Random.secure();
  return List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}
