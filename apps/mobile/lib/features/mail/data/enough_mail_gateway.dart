// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:enough_mail/enough_mail.dart';
import 'package:meta/meta.dart';

import '../../../core/isolates/run_isolated.dart';
import '../../../core/text/truncate.dart';
import '../domain/hsa_mail_profile.dart';
import '../domain/mail_credentials.dart' as domain;
import '../domain/mail_failure.dart';
import '../domain/mail_folder.dart';
import '../domain/mail_gateway.dart';
import '../domain/mail_message.dart' as model;
import '../domain/mail_notification_check.dart';
import 'html_to_text.dart';
import 'mime_content_id.dart';

import '../domain/mail_image_source.dart';
import 'mail_html_vetting.dart';
import 'mail_mime_builder.dart';

/// The single boundary to enough_mail.
///
/// Security posture, enforced here and nowhere else:
///  - IMAP uses implicit TLS on 993; SMTP uses mandatory STARTTLS on 587. There
///    is no plaintext path and no fallback to 143 / 25 / 465.
///  - `onBadCertificate` is NEVER supplied, so `SecureSocket` performs full
///    certificate AND hostname validation and rejects anything invalid.
///  - `isLogEnabled` is NEVER set, so enough_mail's protocol logging — which
///    would print credentials and message content — stays off.
///  - Request methods open, use and close their own connections. The sole
///    exception is the explicitly cancellable foreground [watchInbox] stream.
///  - Raw exceptions are converted to a [MailFailure] classification; server
///    responses and credentials never escape this class.
/// The slowest throughput a transfer is given time for: 64 KiB/s (about
/// 0.5 Mbit/s, a weak mobile link). Transfers that carry a message body —
/// fetching it, submitting it, storing the Sent copy — get the normal command
/// timeout plus the time this rate needs for their size, instead of one fixed
/// limit that a large attachment can never meet.
const int kMailMinTransferBytesPerSecond = 64 * 1024;

class EnoughMailGateway implements MailGateway {
  factory EnoughMailGateway(
    HsaMailProfile profile, {
    Duration connectionTimeout = const Duration(seconds: 20),
    Duration commandTimeout = const Duration(seconds: 20),
    Duration cleanupTimeout = const Duration(seconds: 2),
    Duration verificationTimeout = const Duration(seconds: 25),
    int minTransferBytesPerSecond = kMailMinTransferBytesPerSecond,
    @visibleForTesting SmtpClient Function()? smtpClientFactory,
    @visibleForTesting ImapClient Function()? imapClientFactory,
    @visibleForTesting Duration htmlCheckTimeLimit = mailHtmlVettingTimeLimit,
  }) => EnoughMailGateway._(
    profile,
    connectionTimeout,
    commandTimeout,
    cleanupTimeout,
    verificationTimeout,
    minTransferBytesPerSecond,
    smtpClientFactory,
    imapClientFactory,
    htmlCheckTimeLimit,
  );

  EnoughMailGateway._(
    this._profile,
    this._connectionTimeout,
    this._commandTimeout,
    this._cleanupTimeout,
    this._verificationTimeout,
    this._minTransferBytesPerSecond,
    this._smtpClientFactory,
    this._imapClientFactory,
    this._htmlCheckTimeLimit,
  );

  final HsaMailProfile _profile;
  final Duration _connectionTimeout;
  final Duration _commandTimeout;
  final Duration _cleanupTimeout;
  final Duration _verificationTimeout;
  final int _minTransferBytesPerSecond;
  final SmtpClient Function()? _smtpClientFactory;
  final ImapClient Function()? _imapClientFactory;

  /// How long the background check of one message's HTML may take
  /// ([checkMailHtml]).
  final Duration _htmlCheckTimeLimit;

  /// No onBadCertificate, no isLogEnabled: defaults give full TLS validation
  /// and silence.
  ImapClient _newImapClient() =>
      _imapClientFactory?.call() ??
      ImapClient(
        isLogEnabled: false,
        defaultWriteTimeout: _commandTimeout,
        defaultResponseTimeout: _commandTimeout,
      );

  // --- IMAP -----------------------------------------------------------------

  Future<T> _withImap<T>(
    domain.MailCredentials credentials,
    Future<T> Function(ImapClient client) body, {
    Duration? operationTimeout,
  }) async {
    final ImapClient client = _newImapClient();
    bool timedOut = false;
    // Set once this call has returned or thrown. Its cleanup cannot close a
    // socket whose handshake is still running (enough_mail's `disconnect`
    // does nothing before the connection exists), so the abandoned attempt
    // checks this itself and must not log in afterwards.
    bool settled = false;
    Future<void> stopIfSettled() async {
      if (!settled) return;
      try {
        await client.disconnect().timeout(_cleanupTimeout);
      } catch (_) {}
      throw TimeoutException('abandoned IMAP connection');
    }

    try {
      final Future<T> operation = () async {
        // The library's connection timeout covers opening the socket, but not a
        // server that accepts it and never sends its greeting. The outer timeout
        // bounds both parts.
        await client
            .connectToServer(
              _profile.imapHost,
              _profile.imapPort,
              isSecure: _profile.imapImplicitTls, // implicit TLS
              timeout: _connectionTimeout,
            )
            .timeout(_connectionTimeout);
        await stopIfSettled();
        await client.login(credentials.emailAddress, credentials.password);
        await stopIfSettled();
        return body(client);
      }();
      return await (operationTimeout == null
          ? operation
          : operation.timeout(operationTimeout));
    } on TimeoutException {
      timedOut = true;
      rethrow;
    } finally {
      settled = true;
      // A timed-out command must not be followed by another protocol command:
      // close the socket directly so the abandoned Future cannot keep the
      // login alive in the background. Normal logout stays best effort only.
      if (!timedOut && _abandoned[client] != true) {
        try {
          await client.logout().timeout(_cleanupTimeout);
        } catch (_) {}
      }
      try {
        await client.disconnect().timeout(_cleanupTimeout);
      } catch (_) {}
    }
  }

  /// IMAP connections a request gave up on after a timed-out command while
  /// still returning a partial result: they are closed without LOGOUT, like a
  /// timed-out request.
  final Expando<bool> _abandoned = Expando<bool>('abandoned IMAP connection');

  // --- SMTP -----------------------------------------------------------------

  Future<T> _withSmtp<T>(
    domain.MailCredentials credentials,
    Future<T> Function(SmtpClient client) body, {
    Duration? operationTimeout,
  }) async {
    final SmtpClient client =
        _smtpClientFactory?.call() ??
        SmtpClient(_hostnameForEhlo, isLogEnabled: false);
    bool timedOut = false;
    // As in _withImap: an attempt abandoned during its handshake must close
    // the socket itself and must not authenticate afterwards.
    bool settled = false;
    Future<void> stopIfSettled() async {
      if (!settled) return;
      try {
        await client.disconnect().timeout(_cleanupTimeout);
      } catch (_) {}
      throw TimeoutException('abandoned SMTP connection');
    }

    try {
      final Future<T> operation = () async {
        await client
            .connectToServer(
              _profile.smtpHost,
              _profile.smtpPort,
              isSecure: false, // submission port, TLS via STARTTLS
              timeout: _connectionTimeout,
            )
            .timeout(_connectionTimeout);
        await stopIfSettled();
        await client.ehlo().timeout(_commandTimeout);
        if (!client.serverInfo.supportsStartTls) {
          // The contract: abort rather than continue in the clear.
          throw const MailFailure(MailFailureKind.tls);
        }
        // enough_mail performs the mandatory second EHLO inside startTls().
        // Only a 2xx reply upgrades the socket; enough_mail 3 refuses any
        // other reply with an SmtpException, which here means TLS never
        // started.
        final SmtpResponse upgrade;
        try {
          upgrade = await client.startTls().timeout(_commandTimeout);
        } on SmtpException {
          throw const MailFailure(MailFailureKind.tls);
        }
        // Kept as a second line: the password must never follow an upgrade
        // that did not happen, whatever a later library version returns.
        if (!upgrade.isOkStatus) throw const MailFailure(MailFailureKind.tls);
        await stopIfSettled();
        await client
            .authenticate(
              credentials.emailAddress,
              credentials.password,
              AuthMechanism.login,
            )
            .timeout(_commandTimeout);
        await stopIfSettled();
        return body(client);
      }();
      return await (operationTimeout == null
          ? operation
          : operation.timeout(operationTimeout));
    } on TimeoutException {
      timedOut = true;
      rethrow;
    } finally {
      settled = true;
      if (!timedOut) {
        try {
          await client.quit().timeout(_cleanupTimeout);
        } catch (_) {}
      }
      try {
        await client.disconnect().timeout(_cleanupTimeout);
      } catch (_) {}
    }
  }

  /// A neutral EHLO identifier. Never a personal or campus hostname.
  static const String _hostnameForEhlo = 'campi-anhalt.localhost';

  /// Selects [mailboxPath], taking the cheap INBOX shortcut when possible.
  ///
  /// With [expectedUidValidity], fails closed when the mailbox reports another
  /// UIDVALIDITY: the caller's UID may then name a different message, so no
  /// command addressing it may follow.
  Future<void> _select(
    ImapClient client,
    String mailboxPath, {
    int? expectedUidValidity,
  }) async {
    final Mailbox selected = mailboxPath == kInboxPath
        ? await client.selectInbox()
        : await client.selectMailboxByPath(mailboxPath);
    if (expectedUidValidity != null &&
        selected.uidValidity != expectedUidValidity) {
      throw const MailFailure(MailFailureKind.mailboxChanged);
    }
  }

  /// Runs `TEXT` search declaring `CHARSET "UTF-8"` (quoted — the astring
  /// form every real IMAP server expects; an earlier, unquoted `CHARSET
  /// UTF-8` was rejected outright by the search folder's server for every
  /// query, regardless of content). If the server still cannot honour ANY
  /// explicit charset (`NO [BADCHARSET ...]`), retry once using its own
  /// default charset instead of surfacing a blanket protocol error — a
  /// documented, compatible fallback where non-ASCII terms may then not
  /// match, but ASCII search still works.
  Future<SearchImapResult> _searchText(ImapClient client, String safe) async {
    try {
      return await client.uidSearchMessages(
        searchCriteria: 'CHARSET "UTF-8" TEXT "$safe"',
        responseTimeout: _commandTimeout,
      );
    } on ImapException catch (e) {
      if (!_isUnsupportedCharset(e)) rethrow;
      return client.uidSearchMessages(
        searchCriteria: 'TEXT "$safe"',
        responseTimeout: _commandTimeout,
      );
    }
  }

  bool _isUnsupportedCharset(ImapException e) {
    final String detail = e.message?.toLowerCase() ?? '';
    return detail.contains('badcharset') || detail.contains('charset');
  }

  // --- Public API -----------------------------------------------------------

  @override
  Future<List<MailFolder>> fetchMailboxes(
    domain.MailCredentials credentials,
  ) async {
    return _guard(() async {
      return _withImap<List<MailFolder>>(credentials, (
        ImapClient client,
      ) async {
        final List<Mailbox> boxes = await client.listMailboxes(recursive: true);
        return boxes.map(_toFolder).toList();
      });
    });
  }

  @override
  Future<void> verifyConnection(domain.MailCredentials credentials) async {
    await _guard(() async {
      final DateTime deadline = DateTime.now().add(_verificationTimeout);
      // IMAP: connect + login proves the mailbox credentials.
      await _withImap(credentials, (ImapClient client) async {
        await client.selectInbox();
      }, operationTimeout: _remainingUntil(deadline));
      // SMTP: connect + STARTTLS + AUTH proves submission works, with no side
      // effect (no test mail is ever sent).
      await _withSmtp(
        credentials,
        (SmtpClient _) async {},
        operationTimeout: _remainingUntil(deadline),
      );
    });
  }

  Duration _remainingUntil(DateTime deadline) {
    final Duration remaining = deadline.difference(DateTime.now());
    if (remaining <= Duration.zero) throw TimeoutException('mail verification');
    return remaining;
  }

  /// Checks a bounded UID range in the read-only inbox. No message content or
  /// flags are fetched, and a new arrival during the search belongs to the
  /// next snapshot.
  Future<MailNotificationChanges> fetchInboxChanges(
    domain.MailCredentials credentials,
    MailNotificationCursor? previous,
  ) => _guard(
    () => _withImap(credentials, (ImapClient client) async {
      final Mailbox inbox = await client.examineMailbox(
        Mailbox(
          encodedName: kInboxPath,
          encodedPath: kInboxPath,
          flags: <MailboxFlag>[MailboxFlag.inbox],
          pathSeparator: '/',
        ),
      );
      final int? validity = inbox.uidValidity;
      final int? next = inbox.uidNext;
      const int maxUid = 0xffffffff;
      if (validity == null ||
          validity < 1 ||
          validity > maxUid ||
          next == null ||
          next < 1 ||
          next > maxUid) {
        throw const MailFailure(MailFailureKind.protocol);
      }
      final MailNotificationCursor cursor = (
        uidValidity: validity,
        lastUid: next - 1,
      );
      List<int> newUids = const <int>[];
      if (previous != null &&
          previous.uidValidity == validity &&
          previous.lastUid < cursor.lastUid &&
          inbox.messagesExists > 0) {
        final int firstUid = previous.lastUid + 1;
        final SearchImapResult search = await client.uidSearchMessages(
          searchCriteria: 'UID $firstUid:${cursor.lastUid}',
          responseTimeout: _commandTimeout,
        );
        final MessageSequence? matches = search.matchingSequence;
        if (matches == null || search.isPartial) {
          throw const MailFailure(MailFailureKind.protocol);
        }
        newUids = matches.toList();
        if (newUids.any((int uid) => uid < firstUid || uid > cursor.lastUid)) {
          throw const MailFailure(MailFailureKind.protocol);
        }
      }
      return MailNotificationChanges(cursor: cursor, newUids: newUids);
    }, operationTimeout: const Duration(seconds: 18)),
  );

  @override
  Future<MailHeaderPage> fetchHeaders(
    domain.MailCredentials credentials, {
    String mailboxPath = kInboxPath,
    int limit = 50,
    String? beforeId,
  }) async {
    return _guard(() async {
      return _withImap<MailHeaderPage>(credentials, (ImapClient client) async {
        final Mailbox inbox = mailboxPath == kInboxPath
            ? await client.selectInbox()
            : await client.selectMailboxByPath(mailboxPath);
        // EXISTS and UIDVALIDITY come from this very SELECT, so the caller can
        // tell a complete mailbox from a window and a reused UID from the
        // message it cached under that UID.
        MailHeaderPage pageOf(List<model.MailMessageHeader> headers) =>
            MailHeaderPage(
              headers: headers,
              messagesExists: inbox.messagesExists,
              uidValidity: inbox.uidValidity,
            );
        if (inbox.messagesExists == 0) {
          return pageOf(<model.MailMessageHeader>[]);
        }

        if (beforeId != null) {
          final int? beforeUid = int.tryParse(beforeId);
          if (beforeUid == null) {
            throw const MailFailure(MailFailureKind.protocol);
          }
          if (beforeUid <= 1) return pageOf(<model.MailMessageHeader>[]);
          final SearchImapResult search = await client.uidSearchMessages(
            searchCriteria: 'UID 1:${beforeUid - 1}',
            responseTimeout: _commandTimeout,
          );
          final MessageSequence? matches = search.matchingSequence;
          if (matches == null || matches.isEmpty) {
            return pageOf(<model.MailMessageHeader>[]);
          }
          final List<int> uids = matches.toList()..sort();
          final List<int> page = uids.reversed.take(limit).toList();
          final FetchImapResult result = await client.uidFetchMessages(
            MessageSequence.fromIds(page, isUid: true),
            '(UID FLAGS ENVELOPE BODYSTRUCTURE)',
            responseTimeout: _commandTimeout,
          );
          return pageOf(
            result.messages.map(_toHeader).toList()..sort(_newestFirst),
          );
        }

        final int upper = inbox.messagesExists;
        final int lower = (upper - limit + 1).clamp(1, upper);
        final FetchImapResult result = await client.fetchMessages(
          MessageSequence.fromRange(lower, upper),
          // Headers + flags only. BODY.PEEK avoids marking anything \Seen; no
          // full body and no attachment is downloaded.
          '(UID FLAGS ENVELOPE BODYSTRUCTURE)',
          responseTimeout: _commandTimeout,
        );
        return pageOf(
          result.messages.map(_toHeader).toList()..sort(_newestFirst),
        );
      });
    });
  }

  @override
  Future<List<model.MailMessageHeader>> searchMessages(
    domain.MailCredentials credentials, {
    String mailboxPath = kInboxPath,
    required String query,
    int limit = 50,
  }) async {
    final String safe = _sanitizeImapSearchTerm(query);
    if (safe.isEmpty) return const <model.MailMessageHeader>[];
    final int boundedLimit = limit.clamp(1, 500);
    return _guard(() async {
      return _withImap<List<model.MailMessageHeader>>(credentials, (
        ImapClient client,
      ) async {
        await _select(client, mailboxPath);
        final SearchImapResult result = await _searchText(client, safe);
        final MessageSequence? matches = result.matchingSequence;
        if (matches == null || matches.isEmpty) {
          return <model.MailMessageHeader>[];
        }
        // Fetch only the newest [boundedLimit] matches to bound the work.
        final List<int> uids = matches.toList()..sort();
        final List<int> newest = uids.reversed.take(boundedLimit).toList();
        final FetchImapResult fetched = await client.uidFetchMessages(
          MessageSequence.fromIds(newest, isUid: true),
          '(UID FLAGS ENVELOPE BODYSTRUCTURE)',
          responseTimeout: _commandTimeout,
        );
        return fetched.messages.map(_toHeader).toList()..sort(_newestFirst);
      });
    });
  }

  static const int _maxSearchQueryRunes = 256;
  static final RegExp _imapUnsafeControls = RegExp(
    r'[\x00-\x1F\x7F-\x9F\u2028\u2029]+',
  );

  /// Strips CR/LF/NUL/control characters (preventing IMAP command-framing and
  /// `enough_mail` continuation-literal injection), bounds length, and escapes
  /// `\` and `"` for an IMAP quoted-string `TEXT` operand.
  static String _sanitizeImapSearchTerm(String query) {
    final String cleaned = query
        .replaceAll(_imapUnsafeControls, ' ')
        .replaceAll(RegExp(r' {2,}'), ' ')
        .trim();
    if (cleaned.isEmpty) return '';
    final String bounded = cleaned.runes.length > _maxSearchQueryRunes
        ? String.fromCharCodes(cleaned.runes.take(_maxSearchQueryRunes))
        : cleaned;
    return bounded.replaceAll('\\', r'\\').replaceAll('"', r'\"');
  }

  @override
  Future<model.MailMessageDetail> fetchMessage(
    domain.MailCredentials credentials, {
    String mailboxPath = kInboxPath,
    required String id,
    bool includeAttachmentBytes = false,
  }) async {
    return _guard(() async {
      return _withImap<model.MailMessageDetail>(credentials, (
        ImapClient client,
      ) async {
        await _select(client, mailboxPath);
        final int uid = int.parse(id);
        final MimeMessage? structure = (await _fetchStructures(client, <int>[
          uid,
        ]))[uid];
        if (structure == null) {
          throw const MailFailure(MailFailureKind.protocol);
        }
        final MimeMessage? message = await _fetchContent(
          client,
          structure,
          includeAttachmentBytes: includeAttachmentBytes,
        );
        if (message == null) {
          throw const MailFailure(MailFailureKind.protocol);
        }
        return await _toDetail(message, includeAttachmentBytes);
      });
    });
  }

  @override
  Future<List<model.MailMessageDetail>> fetchMessages(
    domain.MailCredentials credentials, {
    String mailboxPath = kInboxPath,
    required List<String> ids,
    bool includeAttachmentBytes = false,
  }) async {
    if (ids.isEmpty) return const <model.MailMessageDetail>[];
    return _guard(() async {
      return _withImap<List<model.MailMessageDetail>>(credentials, (
        ImapClient client,
      ) async {
        await _select(client, mailboxPath);
        final List<int> uids = ids
            .map(int.tryParse)
            .whereType<int>()
            .where((int uid) => uid > 0)
            .toList(growable: false);
        if (uids.isEmpty) return const <model.MailMessageDetail>[];
        final Map<int, MimeMessage> structures = await _fetchStructures(
          client,
          uids,
        );
        // Smallest first: one huge message can no longer keep every other
        // message of the batch from being prefetched.
        final List<int> bySize = uids.where(structures.containsKey).toList()
          ..sort(
            (int a, int b) =>
                (structures[a]!.size ?? 0).compareTo(structures[b]!.size ?? 0),
          );
        final Map<int, model.MailMessageDetail> details =
            <int, model.MailMessageDetail>{};
        for (final int uid in bySize) {
          try {
            final MimeMessage? message = await _fetchContent(
              client,
              structures[uid]!,
              includeAttachmentBytes: includeAttachmentBytes,
            );
            if (message != null) {
              details[uid] = await _toDetail(message, includeAttachmentBytes);
            }
          } catch (error) {
            // A refused or unparseable message only costs itself: it is
            // skipped and loads on demand when opened.
            if (!_isConnectionFailure(error)) continue;
            // The connection is unusable now. Without any result this is the
            // batch's failure; otherwise keep what arrived and close the socket
            // without another protocol command.
            if (details.isEmpty) rethrow;
            _abandoned[client] = true;
            break;
          }
        }
        return <model.MailMessageDetail>[
          for (final int uid in uids)
            if (details[uid] != null) details[uid]!,
        ];
      });
    });
  }

  /// Size (`RFC822.SIZE`) and MIME structure of [uids] in one cheap round
  /// trip, keyed by UID. Nothing of the content is downloaded.
  Future<Map<int, MimeMessage>> _fetchStructures(
    ImapClient client,
    List<int> uids,
  ) async {
    final FetchImapResult result = await client.uidFetchMessages(
      MessageSequence.fromIds(uids, isUid: true),
      '(UID RFC822.SIZE BODYSTRUCTURE)',
      responseTimeout: _commandTimeout,
    );
    return <int, MimeMessage>{
      for (final MimeMessage message in result.messages)
        if (message.uid != null) message.uid!: message,
    };
  }

  /// Downloads the content of one message described by [structure].
  ///
  /// Without [includeAttachmentBytes] only the text parts and the images (for
  /// the inline preview) of a multipart message are fetched — attachment files
  /// stay on the server until a tap asks for them. The time limit follows the
  /// size of what is actually transferred.
  Future<MimeMessage?> _fetchContent(
    ImapClient client,
    MimeMessage structure, {
    required bool includeAttachmentBytes,
  }) async {
    final int uid = structure.uid!;
    final MessageSequence sequence = MessageSequence.fromRange(
      uid,
      uid,
      isUidSequence: true,
    );
    final BodyPart? body = structure.body;
    final List<BodyPart>? parts = (includeAttachmentBytes || body == null)
        ? null
        : _partsWithoutFiles(body);
    if (parts == null) {
      final FetchImapResult result = await client
          .uidFetchMessages(sequence, '(UID FLAGS ENVELOPE BODY.PEEK[])')
          .timeout(_transferTimeout(structure.size ?? 0));
      return result.messages.firstOrNull;
    }

    final int bytes = parts.fold<int>(
      _headerAllowanceBytes,
      (int total, BodyPart part) => total + (part.size ?? 0),
    );
    final List<String> items = <String>[
      'UID',
      'FLAGS',
      'BODY.PEEK[HEADER]',
      for (final BodyPart part in parts) 'BODY.PEEK[${part.fetchId}]',
    ];
    final String criteria = '(${items.join(' ')})';
    final FetchImapResult result = await client
        .uidFetchMessages(sequence, criteria)
        .timeout(_transferTimeout(bytes));
    final MimeMessage? fetched = result.messages.firstOrNull;
    if (fetched == null) return null;
    // The structure goes in first: copying the parts afterwards gives each one
    // its MIME type and transfer encoding from it.
    return MimeMessage()
      ..uid = uid
      ..flags = fetched.flags
      ..body = body
      ..headers = fetched.headers
      ..copyIndividualParts(fetched);
  }

  /// Room for the message header on top of the fetched part sizes.
  static const int _headerAllowanceBytes = 64 * 1024;

  /// The parts to download while attachment files stay on the server: every
  /// text part that is not an attachment (the body and its alternatives) and
  /// every image. Null when nothing would be left out, or for structures the
  /// partial path leaves alone (a single part, an embedded message) — those
  /// are fetched whole, as before.
  static List<BodyPart>? _partsWithoutFiles(BodyPart body) {
    if (!(body.contentType?.mediaType.isMultipart ?? false)) return null;
    final List<BodyPart> leaves = <BodyPart>[];
    if (!_collectLeafParts(body, leaves)) return null;
    final List<BodyPart> wanted = leaves.where((BodyPart part) {
      final MediaType? media = part.contentType?.mediaType;
      if (media == null || media.isImage) return true;
      return media.isText &&
          part.contentDisposition?.disposition != ContentDisposition.attachment;
    }).toList();
    if (wanted.length == leaves.length ||
        wanted.any((BodyPart part) => part.fetchId == null)) {
      return null;
    }
    return wanted;
  }

  /// Collects the leaves below multipart containers. False when the tree
  /// holds an embedded message, whose part numbering the partial path does
  /// not handle.
  static bool _collectLeafParts(BodyPart part, List<BodyPart> leaves) {
    final MediaType? media = part.contentType?.mediaType;
    if (media?.isMessage ?? false) return false;
    if (media?.isMultipart ?? false) {
      for (final BodyPart child in part.parts ?? const <BodyPart>[]) {
        if (!_collectLeafParts(child, leaves)) return false;
      }
      return true;
    }
    leaves.add(part);
    return true;
  }

  /// Whether [error] leaves the IMAP connection unusable for further
  /// commands (as opposed to one message being refused or unparseable).
  static bool _isConnectionFailure(Object error) {
    if (error is TimeoutException ||
        error is SocketException ||
        error is TlsException) {
      return true;
    }
    return error is ImapException &&
        (error.message ?? '').toLowerCase().contains('timeout');
  }

  @override
  Future<void> markSeen(
    domain.MailCredentials credentials, {
    String mailboxPath = kInboxPath,
    required String id,
    int? expectedUidValidity,
  }) async {
    await _guard(() async {
      await _withImap(credentials, (ImapClient client) async {
        await _select(
          client,
          mailboxPath,
          expectedUidValidity: expectedUidValidity,
        );
        final int uid = int.parse(id);
        await client.uidMarkSeen(
          MessageSequence.fromRange(uid, uid, isUidSequence: true),
        );
      });
    });
  }

  /// Folder names that mean "trash" on servers that flag no special use,
  /// compared case-insensitively. Exchange localises them.
  static const Set<String> _trashFolderNames = <String>{
    'trash',
    'deleted items',
    'deleted messages',
    'gelöschte elemente',
    'gelöschte objekte',
    'gelöschte nachrichten',
    'papierkorb',
  };

  static String _folderKey(Mailbox box) => box.name.trim().toLowerCase();

  @override
  Future<void> deleteMessage(
    domain.MailCredentials credentials, {
    String mailboxPath = kInboxPath,
    required String id,
    int? expectedUidValidity,
  }) async {
    await _guard(() async {
      await _withImap(credentials, (ImapClient client) async {
        final int uid = _uidOf(id);
        final List<Mailbox> boxes = await _step(
          'list',
          () => client.listMailboxes(recursive: true),
        );
        // Exchange marks no special-use folder and names its trash by locale.
        Mailbox? trash = boxes.where((Mailbox box) => box.isTrash).firstOrNull;
        trash ??= boxes
            .where((Mailbox box) => _trashFolderNames.contains(_folderKey(box)))
            .firstOrNull;
        await _step(
          'select',
          () => _select(
            client,
            mailboxPath,
            expectedUidValidity: expectedUidValidity,
          ),
        );
        // A message already in the trash is removed for good.
        final Mailbox? target =
            trash != null && trash.encodedPath != mailboxPath ? trash : null;
        await _relocate(client, uid, target);
      });
    });
  }

  @override
  Future<void> moveMessage(
    domain.MailCredentials credentials, {
    String mailboxPath = kInboxPath,
    required String id,
    required String targetPath,
    int? expectedUidValidity,
  }) async {
    await _guard(() async {
      await _withImap(credentials, (ImapClient client) async {
        final int uid = _uidOf(id);
        if (targetPath == mailboxPath) {
          throw const MailFailure(MailFailureKind.protocol, step: 'target');
        }
        final List<Mailbox> boxes = await _step(
          'list',
          () => client.listMailboxes(recursive: true),
        );
        final Mailbox? target = boxes
            .where((Mailbox box) => box.encodedPath == targetPath)
            .firstOrNull;
        if (target == null || target.isNotSelectable) {
          throw const MailFailure(MailFailureKind.protocol, step: 'target');
        }
        await _step(
          'select',
          () => _select(
            client,
            mailboxPath,
            expectedUidValidity: expectedUidValidity,
          ),
        );
        await _relocate(client, uid, target);
      });
    });
  }

  /// The decoded path of [box], for COPY, MOVE and APPEND.
  ///
  /// enough_mail encodes the path of those commands (modified UTF-7) itself.
  /// Handing it a `Mailbox` passes the already-encoded path, which gets
  /// encoded a second time: "Gel&APY-schte Elemente" becomes
  /// "Gel&-APY-schte Elemente", a folder that does not exist
  /// (`[TRYCREATE]`). Folders with an umlaut, such as the German Exchange
  /// trash and sent folders, failed that way.
  static String _plainPath(Mailbox box) => box.path;

  static int _uidOf(String id) {
    final int? uid = int.tryParse(id);
    if (uid == null || uid <= 0) {
      throw const MailFailure(MailFailureKind.protocol, step: 'id');
    }
    return uid;
  }

  /// Moves the selected mailbox's message [uid] to [target], or removes it for
  /// good when [target] is `null`. Every server step is named, so a refusal
  /// says which one it was.
  ///
  /// enough_mail sets no response timeout for MOVE/COPY, hence the explicit
  /// ones; on timeout [_withImap] closes the socket instead of sending LOGOUT.
  Future<void> _relocate(ImapClient client, int uid, Mailbox? target) async {
    final MessageSequence sequence = MessageSequence.fromRange(
      uid,
      uid,
      isUidSequence: true,
    );
    if (target != null) {
      if (client.serverInfo.supportsMove) {
        try {
          await _step(
            'move',
            () => client
                .uidMove(sequence, targetMailboxPath: _plainPath(target))
                .timeout(_commandTimeout),
          );
          return;
        } on MailFailure catch (e) {
          // Some servers advertise MOVE and still refuse it for a folder
          // (permissions, a virtual trash). Copy-and-delete does the same job;
          // a timeout, a dropped connection or a rejected login is not retried.
          if (e.kind != MailFailureKind.protocol) rethrow;
        }
      }
      await _step(
        'copy',
        () => client
            .uidCopy(sequence, targetMailboxPath: _plainPath(target))
            .timeout(_commandTimeout),
      );
    }
    await _step('flag', () => client.uidMarkDeleted(sequence, silent: true));
    if (client.serverInfo.supportsUidPlus) {
      await _step('expunge', () => client.uidExpunge(sequence));
      return;
    }
    // Without UIDPLUS only a plain EXPUNGE exists, and it removes every
    // message flagged \Deleted — also ones another client flagged. It runs
    // only when this message is the single one flagged.
    final SearchImapResult flagged = await _step(
      'search',
      () => client.uidSearchMessages(
        searchCriteria: 'DELETED',
        responseTimeout: _commandTimeout,
      ),
    );
    final List<int> ids = flagged.matchingSequence?.toList() ?? <int>[];
    if (ids.length != 1 || ids.single != uid) {
      throw const MailFailure(MailFailureKind.protocol, step: 'expunge-unsafe');
    }
    await _step('expunge', () => client.expunge());
  }

  /// Runs one server step. A refusal or an unparseable answer becomes a
  /// [MailFailure] that names the step and carries the server's short reason;
  /// timeouts and connection errors pass through for [_guard] to classify.
  Future<T> _step<T>(String step, Future<T> Function() run) async {
    try {
      return await run();
    } on MailFailure {
      rethrow;
    } on TimeoutException {
      rethrow;
    } on HandshakeException {
      rethrow;
    } on TlsException {
      rethrow;
    } on SocketException {
      rethrow;
    } on ImapException catch (e) {
      throw MailFailure(
        _classifyImap(e),
        step: step,
        detail: _shortReason(e.message),
      );
    } catch (_) {
      throw MailFailure(MailFailureKind.protocol, step: step);
    }
  }

  static String? _shortReason(String? message) {
    final String text = (message ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isEmpty) return null;
    return text.length <= 80 ? text : '${truncateText(text, 80)}…';
  }

  @override
  Stream<MailLiveSignal> watchInbox(domain.MailCredentials credentials) {
    late final StreamController<MailLiveSignal> controller;
    ImapClient? client;
    Timer? keepAlive;
    final List<StreamSubscription<dynamic>> subscriptions =
        <StreamSubscription<dynamic>>[];
    bool idle = false;
    bool closing = false;
    bool restarting = false;

    Future<void> cleanup() async {
      if (closing) return;
      closing = true;
      keepAlive?.cancel();
      for (final StreamSubscription<dynamic> subscription in subscriptions) {
        await subscription.cancel();
      }
      final ImapClient? active = client;
      if (active == null) return;
      if (idle) {
        try {
          await active.idleDone().timeout(_cleanupTimeout);
        } catch (_) {}
      }
      try {
        await active.logout().timeout(_cleanupTimeout);
      } catch (_) {}
      try {
        await active.disconnect().timeout(_cleanupTimeout);
      } catch (_) {}
    }

    MailFailure safeFailure(Object error) {
      if (error is MailFailure) return error;
      if (error is TimeoutException) {
        return const MailFailure(MailFailureKind.timeout);
      }
      if (error is HandshakeException || error is TlsException) {
        return const MailFailure(MailFailureKind.tls);
      }
      if (error is SocketException) {
        return const MailFailure(MailFailureKind.serverUnreachable);
      }
      if (error is ImapException) {
        return MailFailure(_classifyImap(error));
      }
      return const MailFailure(MailFailureKind.protocol);
    }

    Future<void> fail(Object error) async {
      if (closing || controller.isClosed) return;
      controller.addError(safeFailure(error));
      await controller.close();
    }

    void changed() {
      if (!closing && !controller.isClosed) {
        controller.add(MailLiveSignal.changed);
      }
    }

    Future<void> restartIdle() async {
      final ImapClient? active = client;
      if (active == null || closing || restarting) return;
      restarting = true;
      try {
        await active.idleDone().timeout(_commandTimeout);
        idle = false;
        await active.idleStart().timeout(_commandTimeout);
        idle = true;
      } catch (error) {
        await fail(error);
      } finally {
        restarting = false;
      }
    }

    Future<void> poll() async {
      final ImapClient? active = client;
      if (active == null || closing || restarting) return;
      restarting = true;
      try {
        await active.noop().timeout(_commandTimeout);
        changed();
      } catch (error) {
        await fail(error);
      } finally {
        restarting = false;
      }
    }

    /// For a stop that came while [connect] was still opening the socket:
    /// [cleanup] could not close a connection that did not exist yet, so the
    /// connect step closes it itself instead of continuing.
    Future<bool> abandonIfClosing(ImapClient active) async {
      if (!closing) return false;
      if (active.isLoggedIn) {
        try {
          await active.logout().timeout(_cleanupTimeout);
        } catch (_) {}
      }
      try {
        await active.disconnect().timeout(_cleanupTimeout);
      } catch (_) {}
      return true;
    }

    Future<void> connect() async {
      try {
        final ImapClient active = _newImapClient();
        client = active;
        await active
            .connectToServer(
              _profile.imapHost,
              _profile.imapPort,
              isSecure: _profile.imapImplicitTls,
              timeout: _connectionTimeout,
            )
            .timeout(_connectionTimeout);
        if (await abandonIfClosing(active)) return;
        await active.login(credentials.emailAddress, credentials.password);
        if (await abandonIfClosing(active)) return;
        await active.selectInbox();
        if (await abandonIfClosing(active)) return;

        subscriptions.add(
          active.eventStream.listen((ImapEvent event) {
            switch (event) {
              case ImapMessagesExistEvent():
                if (event.newMessagesExists > event.oldMessagesExists) {
                  changed();
                }
              case ImapMessagesRecentEvent():
                if (event.newMessagesRecent > event.oldMessagesRecent) {
                  changed();
                }
              case ImapExpungeEvent() ||
                  ImapVanishedEvent() ||
                  ImapFetchEvent():
                changed();
              case ImapConnectionLostEvent():
                unawaited(
                  fail(const MailFailure(MailFailureKind.serverUnreachable)),
                );
              default:
                break;
            }
          }),
        );

        if (active.serverInfo.supportsIdle) {
          await active.idleStart().timeout(_commandTimeout);
          // The listener may have left while IDLE was starting. Its cleanup
          // has already run and found no timer to cancel — one created now
          // would outlive the screen, holding the credentials in its closure.
          if (closing) return;
          idle = true;
          controller.add(MailLiveSignal.connected);
          // RFC 2177 recommends ending IDLE before the common 30-minute
          // server timeout. Restarting keeps one authenticated foreground
          // session without periodic full mailbox downloads.
          keepAlive = Timer.periodic(
            const Duration(minutes: 25),
            (_) => unawaited(restartIdle()),
          );
        } else {
          controller.add(MailLiveSignal.pollingFallback);
          keepAlive = Timer.periodic(
            const Duration(minutes: 1),
            (_) => unawaited(poll()),
          );
        }
      } catch (error) {
        await fail(error);
      }
    }

    controller = StreamController<MailLiveSignal>(
      onListen: () => unawaited(connect()),
      onCancel: cleanup,
    );
    return controller.stream;
  }

  @override
  Future<void> send(
    domain.MailCredentials credentials,
    model.OutgoingMessage message,
  ) async {
    // SMTP send only. Storing a Sent copy is a separate call so the UI is not
    // blocked on a second IMAP round trip.
    bool submitting = false;
    try {
      await _guard(() async {
        final MimeMessage mime = buildOutgoingMime(credentials, message);
        await _withSmtp(credentials, (SmtpClient client) async {
          submitting = true;
          // Bounded by size: a stalled submission must not hold the compose
          // screen forever. On timeout [_withSmtp] closes the socket without
          // another protocol command.
          await client
              .sendMessage(mime)
              .timeout(_transferTimeout(_estimatedWireBytes(message)));
        });
      });
    } on MailFailure catch (failure) {
      if (submitting && failure.kind == MailFailureKind.timeout) {
        // The message data may already be with the server. Never report this
        // as "not sent", which invites a duplicate, and never retry here.
        throw const MailFailure(MailFailureKind.sendOutcomeUnknown);
      }
      rethrow;
    }
  }

  /// The command timeout plus the time [bytes] need at the minimum assumed
  /// throughput ([kMailMinTransferBytesPerSecond] by default).
  Duration _transferTimeout(int bytes) =>
      _commandTimeout +
      Duration(
        milliseconds: (bytes * 1000 / _minTransferBytesPerSecond).ceil(),
      );

  /// An upper estimate of the message on the wire: base64 grows attachments and
  /// inline images by a third, plus room for headers, HTML and MIME boundaries.
  static int _estimatedWireBytes(model.OutgoingMessage message) {
    int bytes = 64 * 1024 + utf8.encode(message.text).length;
    final String? html = message.html;
    if (html != null) {
      bytes += utf8.encode(html).length;
    }
    for (final model.OutgoingInlineImage image in message.inlineImages) {
      bytes += (image.bytes.length * 4 / 3).ceil();
    }
    for (final model.OutgoingAttachment attachment in message.attachments) {
      bytes += (attachment.bytes.length * 4 / 3).ceil();
    }
    return bytes;
  }

  @override
  Future<SentCopyResult> appendToSent(
    domain.MailCredentials credentials,
    model.OutgoingMessage message,
  ) async {
    // Never throws: the message has already been sent, so a copy failure is a
    // reported outcome, not an error.
    try {
      return await _appendMimeToSent(
        credentials,
        buildOutgoingMime(credentials, message),
      );
    } catch (_) {
      return SentCopyResult.appendFailed;
    }
  }

  Future<SentCopyResult> _appendMimeToSent(
    domain.MailCredentials credentials,
    MimeMessage mime,
  ) async {
    return _withImap<SentCopyResult>(credentials, (ImapClient client) async {
      final List<Mailbox> boxes = await client.listMailboxes();
      // Prefer the \Sent special-use flag; fall back to conservative names.
      Mailbox? sent = boxes
          .where((Mailbox b) => b.flags.contains(MailboxFlag.sent))
          .firstOrNull;
      sent ??= boxes
          .where(
            (Mailbox b) =>
                b.name == 'Sent' ||
                b.name == 'Gesendet' ||
                b.name == 'Sent Items',
          )
          .firstOrNull;
      if (sent == null) {
        // Never create a folder unprompted.
        return SentCopyResult.noSentFolder;
      }
      // Rendered once here (appendMessage would render it again) so the
      // upload can be bounded by its size; enough_mail sets no limit itself.
      final String text = mime.renderMessage();
      await client
          .appendMessageText(
            text,
            targetMailboxPath: _plainPath(sent),
            flags: <String>[MessageFlags.seen],
          )
          .timeout(_transferTimeout(utf8.encode(text).length));
      return SentCopyResult.appended;
    });
  }

  // --- Mapping --------------------------------------------------------------

  /// Sorts headers newest first; messages without a date sink to the end.
  static int _newestFirst(
    model.MailMessageHeader a,
    model.MailMessageHeader b,
  ) {
    final DateTime? da = a.date;
    final DateTime? db = b.date;
    if (da == null && db == null) return 0;
    if (da == null) return 1;
    if (db == null) return -1;
    return db.compareTo(da);
  }

  model.MailMessageHeader _toHeader(MimeMessage m) {
    final MailAddress? from = m.from?.firstOrNull ?? m.sender;
    return model.MailMessageHeader(
      id: (m.uid ?? m.sequenceId ?? 0).toString(),
      subject: m.decodeSubject() ?? '',
      from: model.MailAddress(
        email: from?.email ?? '',
        name: from?.personalName,
      ),
      to: _addresses([...?m.to, ...?m.cc, ...?m.bcc]),
      date: m.decodeDate(),
      isSeen: m.isSeen,
      // A picture the HTML embeds (a signature logo, a banner) is part of the
      // text, not a file: alone it does not earn the paperclip.
      hasAttachments: _attachmentParts(m)
          .any((_MimeLeaf leaf) => !leaf.isEmbeddedResource),
    );
  }

  List<model.MailAddress> _addresses(List<MailAddress>? addresses) => [
    for (final address in addresses ?? const <MailAddress>[])
      model.MailAddress(email: address.email, name: address.personalName),
  ];

  Future<model.MailMessageDetail> _toDetail(
    MimeMessage m,
    bool includeAttachmentBytes,
  ) async {
    final MailAddress? from = m.from?.firstOrNull ?? m.sender;
    final String? plain = m.decodeTextPlainPart();
    final String? decodedHtml = m.decodeTextHtmlPart();
    final String? boundedHtml =
        decodedHtml != null &&
            decodedHtml.trim().isNotEmpty &&
            decodedHtml.length <= 1024 * 1024
        ? decodedHtml
        : null;
    // Only HTML whose parsed tree the background check found sane is kept —
    // for its pictures here, for the renderer later. Anything else still
    // yields the text body, through the linear stripper, and is shown as
    // that text. Both read up to a mebibyte any sender chose, so both run
    // in the background, side by side. A check that could not finish
    // decides nothing: the message is shown as text and checked again the
    // next time it is opened.
    final bool hasPlain = plain != null && plain.trim().isNotEmpty;
    final (MailHtmlVetting vetting, String? htmlText) = await (
      boundedHtml == null
          ? Future<MailHtmlVetting>.value(const MailHtmlVetting.refused())
          : checkMailHtml(boundedHtml, timeLimit: _htmlCheckTimeLimit),
      hasPlain ? Future<String?>.value() : _plainTextOf(boundedHtml),
    ).wait;
    final List<String>? imageSources = vetting.imageSources;
    final String? html = imageSources == null ? null : boundedHtml;
    final String body = hasPlain ? normalizeMailBody(plain) : htmlText ?? '';
    final Map<String, Uint8List> inlineImages = _inlineImages(
      m,
      imageSources ?? const <String>[],
    );
    return model.MailMessageDetail(
      id: (m.uid ?? m.sequenceId ?? 0).toString(),
      subject: m.decodeSubject() ?? '',
      from: model.MailAddress(
        email: from?.email ?? '',
        name: from?.personalName,
      ),
      replyTo: _addresses(m.replyTo),
      to: _addresses(m.to),
      cc: _addresses(m.cc),
      date: m.decodeDate(),
      body: body,
      html: html,
      richBodyChecked: vetting.decided && (hasPlain || htmlText != null),
      inlineImages: inlineImages,
      attachments: _attachmentsOf(
        m,
        includeAttachmentBytes,
        shownInline: inlineImages.keys.toSet(),
      ),
    );
  }

  /// The text of a message's [html] ([htmlToPlainText]), read in the
  /// background — or `null` when that could not finish.
  Future<String?> _plainTextOf(String? html) async {
    if (html == null) return '';
    try {
      return await runIsolated(
        htmlToPlainText,
        html,
        timeLimit: mailHtmlVettingTimeLimit,
      );
    } on IsolatedWorkFailed {
      return null;
    }
  }

  Map<String, Uint8List> _inlineImages(
    MimeMessage message,
    List<String> imageSources,
  ) {
    final images = <String, Uint8List>{};
    int remainingBytes = 8 * 1024 * 1024;
    for (final String source in imageSources) {
      final String? id = mailImageContentId(source);
      if (id == null || images.containsKey(id)) continue;
      final MimePart? part = findMimePartByContentId(message, id);
      if (!isSupportedMailImage(part?.mediaType.text)) continue;
      final Uint8List? bytes = part?.decodeContentBinary();
      if (bytes == null || bytes.isEmpty || bytes.length > remainingBytes) {
        continue;
      }
      images[id] = bytes;
      remainingBytes -= bytes.length;
    }
    return images;
  }

  /// Extracts attachment metadata. Bytes are decoded from the already downloaded
  /// message (no extra fetch, no network, no file written): images always (for
  /// the inline preview) and — when [includeFiles] — other types too, so a
  /// downloaded attachment is available offline.
  ///
  /// Parts whose `Content-ID` is in [shownInline] are already drawn inside the
  /// HTML text and are therefore not listed a second time as a file.
  List<model.MailAttachment> _attachmentsOf(
    MimeMessage m,
    bool includeFiles, {
    Set<String> shownInline = const <String>{},
  }) {
    return _attachmentParts(m)
        .where(
          (_MimeLeaf leaf) =>
              !shownInline.contains(normalizeContentId(leaf.info.cid)),
        )
        .map((_MimeLeaf leaf) {
          final ContentInfo info = leaf.info;
          final String type =
              info.mediaType?.text ?? 'application/octet-stream';
          final Uint8List? bytes = (info.isImage || includeFiles)
              ? (leaf.isRoot ? m : m.getPart(info.fetchId))
                    ?.decodeContentBinary()
              : null;
          return model.MailAttachment(
            filename: info.fileName ?? info.fetchId,
            mediaType: type,
            sizeBytes: info.size ?? bytes?.length,
            bytes: bytes,
          );
        })
        .toList();
  }

  /// Every part of [m] the app offers as an attachment, in message order.
  ///
  /// Not only `Content-Disposition: attachment`: mailers such as Apple Mail
  /// send files `inline`, others omit the disposition altogether. Any such
  /// non-text part counts, as does a text part with its own file name — except
  /// the text the reader already shows as the message body. Works on a
  /// downloaded message (`BODY[]`) and on a bare `BODYSTRUCTURE` alike.
  List<_MimeLeaf> _attachmentParts(MimeMessage m) {
    final BodyPart? structure = m.body;
    final List<_MimeLeaf> leaves = <_MimeLeaf>[];
    if (structure != null) {
      _collectStructureLeaves(structure, leaves, isRoot: true);
    } else {
      _collectMimeLeaves(m, null, leaves);
    }
    final Set<String> bodyIds = <String>{};
    for (final MediaSubtype subtype in <MediaSubtype>[
      MediaSubtype.textPlain,
      MediaSubtype.textHtml,
    ]) {
      final _MimeLeaf? first = leaves
          .where(
            (_MimeLeaf leaf) =>
                !leaf.isExplicitAttachment &&
                leaf.info.mediaType?.sub == subtype,
          )
          .firstOrNull;
      if (first != null) bodyIds.add(first.info.fetchId);
    }

    final List<_MimeLeaf> result = <_MimeLeaf>[
      for (final _MimeLeaf leaf in leaves)
        if (leaf.isExplicitAttachment ||
            (!leaf.isEmbeddedMessage &&
                !bodyIds.contains(leaf.info.fetchId) &&
                (!(leaf.info.mediaType?.isText ?? true) ||
                    leaf.info.fileName != null)))
          leaf,
    ];
    // Explicit attachments nested inside forwarded messages are found by the
    // library's own walk, as before.
    final Set<String> listed = result
        .map((_MimeLeaf leaf) => leaf.info.fetchId)
        .toSet();
    for (final ContentInfo info in m.findContentInfo()) {
      if (info.fetchId.isNotEmpty && listed.add(info.fetchId)) {
        result.add(_MimeLeaf(info, isRoot: false));
      }
    }
    return result;
  }

  static void _collectStructureLeaves(
    BodyPart part,
    List<_MimeLeaf> leaves, {
    required bool isRoot,
    bool inRelated = false,
  }) {
    final MediaType? media = part.contentType?.mediaType;
    final List<BodyPart>? children = part.parts;
    if ((media?.isMultipart ?? false) ||
        (children != null &&
            children.isNotEmpty &&
            !(media?.isMessage ?? false))) {
      for (final BodyPart child in children ?? const <BodyPart>[]) {
        _collectStructureLeaves(
          child,
          leaves,
          isRoot: false,
          inRelated: media?.sub == MediaSubtype.multipartRelated,
        );
      }
      return;
    }
    leaves.add(
      _MimeLeaf(
        ContentInfo(part.fetchId ?? '1')
          ..contentType = part.contentType
          ..contentDisposition = part.contentDisposition
          ..cid = part.cid,
        isRoot: isRoot,
        inRelated: inRelated,
      ),
    );
  }

  static void _collectMimeLeaves(
    MimePart part,
    String? fetchId,
    List<_MimeLeaf> leaves, {
    bool inRelated = false,
  }) {
    final MediaType media = part.mediaType;
    final List<MimePart>? children = part.parts;
    if (media.isMultipart ||
        (children != null && children.isNotEmpty && !media.isMessage)) {
      final List<MimePart> parts = children ?? const <MimePart>[];
      for (int i = 0; i < parts.length; i++) {
        _collectMimeLeaves(
          parts[i],
          fetchId == null ? '${i + 1}' : '$fetchId.${i + 1}',
          leaves,
          inRelated: media.sub == MediaSubtype.multipartRelated,
        );
      }
      return;
    }
    leaves.add(
      _MimeLeaf(
        ContentInfo(fetchId ?? '1')
          ..contentType = part.getHeaderContentType()
          ..contentDisposition = part.getHeaderContentDisposition()
          ..cid = part.getHeaderValue('content-id'),
        isRoot: fetchId == null,
        inRelated: inRelated,
      ),
    );
  }

  MailFolder _toFolder(Mailbox box) => MailFolder(
    path: box.encodedPath,
    name: box.name,
    role: _roleOf(box),
    isSelectable: !box.isNotSelectable,
  );

  MailFolderRole _roleOf(Mailbox box) {
    if (box.isInbox) return MailFolderRole.inbox;
    if (box.isSent) return MailFolderRole.sent;
    if (box.isDrafts) return MailFolderRole.drafts;
    if (box.isTrash) return MailFolderRole.trash;
    if (box.isJunk) return MailFolderRole.junk;
    if (box.isArchive) return MailFolderRole.archive;
    return MailFolderRole.plain;
  }

  // --- Error handling -------------------------------------------------------

  /// Runs [body], converting every raw failure into a typed [MailFailure] so no
  /// server text or credential can reach the UI.
  Future<T> _guard<T>(Future<T> Function() body) async {
    try {
      return await body();
    } on MailFailure {
      rethrow;
    } on model.MailAttachmentLimitException {
      rethrow;
    } on TimeoutException {
      throw const MailFailure(MailFailureKind.timeout);
    } on HandshakeException {
      throw const MailFailure(MailFailureKind.tls);
    } on TlsException {
      throw const MailFailure(MailFailureKind.tls);
    } on SocketException {
      throw const MailFailure(MailFailureKind.serverUnreachable);
    } on ImapException catch (e) {
      throw MailFailure(_classifyImap(e));
    } on SmtpException catch (e) {
      throw MailFailure(_classifySmtp(e));
    } catch (_) {
      throw const MailFailure(MailFailureKind.protocol);
    }
  }

  /// SMTP reply codes that genuinely mean "these credentials are wrong".
  ///
  /// 534 and 538 ask for a different mechanism, 535 rejects the credentials
  /// outright. Everything else — including the 4xx family, where 454 is
  /// literally *temporary* authentication failure — is a server condition,
  /// and telling someone to check a password they typed correctly sends them
  /// off to reset a working university account.
  static const Set<int> _smtpAuthRejected = <int>{534, 535, 538};

  /// IMAP has no reply code on its exception, only free text, so the match has
  /// to stay textual. It is kept as narrow as the protocol allows: RFC 3501
  /// spells the authentication rejections `AUTHENTICATIONFAILED`,
  /// `AUTHORIZATIONFAILED` and `[PRIVACYREQUIRED]`, and the bare words "auth"
  /// or "login" appear in far too much unrelated server chatter — they are
  /// what made an overloaded server report itself as a wrong password.
  static final RegExp _imapAuthRejected = RegExp(
    r'authenticationfailed|authorizationfailed|invalid credentials|'
    r'authentication failed|login failed',
    caseSensitive: false,
  );

  MailFailureKind _classifyImap(ImapException e) {
    final String detail = e.message ?? '';
    if (detail.toLowerCase().contains('timeout')) {
      return MailFailureKind.timeout;
    }
    if (_imapAuthRejected.hasMatch(detail)) {
      return MailFailureKind.invalidCredentials;
    }
    return MailFailureKind.protocol;
  }

  MailFailureKind _classifySmtp(SmtpException e) {
    // The structured code, not the prose around it.
    final int? code = e.response.code;
    if (code != null && _smtpAuthRejected.contains(code)) {
      return MailFailureKind.invalidCredentials;
    }
    if (e.response.type == SmtpResponseType.temporaryError) {
      // 4xx: come back later. Not a credential problem, whatever the text says.
      return MailFailureKind.serverUnreachable;
    }
    return MailFailureKind.protocol;
  }
}

/// One leaf of a message's MIME tree, described by its [ContentInfo].
class _MimeLeaf {
  _MimeLeaf(this.info, {required this.isRoot, this.inRelated = false});

  final ContentInfo info;

  /// The part sits directly in a `multipart/related` container: a resource
  /// of the HTML next to it rather than a file of its own.
  final bool inRelated;

  /// A picture the HTML body embeds by `cid:` — Outlook's signature logos
  /// are the everyday case. Only these leave the attachment marker alone; an
  /// image without a Content-ID, or one sent as `attachment`, stays a file.
  bool get isEmbeddedResource =>
      inRelated &&
      !isExplicitAttachment &&
      (info.mediaType?.isImage ?? false) &&
      normalizeContentId(info.cid) != null;

  /// The whole message is this single part (no multipart container), so its
  /// content is the message's own body rather than a numbered sub-part.
  final bool isRoot;

  bool get isExplicitAttachment =>
      info.contentDisposition?.disposition == ContentDisposition.attachment;

  bool get isEmbeddedMessage => info.mediaType?.isMessage ?? false;
}
