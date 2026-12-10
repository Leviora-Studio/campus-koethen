// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/attachment_store.dart';
import '../domain/idempotency_key.dart';
import '../domain/request_drafts.dart';
import '../domain/request_gateway.dart';
import '../domain/request_store.dart';
import '../domain/submitted_case.dart';
import 'requests_providers.dart';
import 'submissions_controller.dart';

/// What an attempt to submit ended in, from the app's point of view.
///
/// Wraps the gateway's answer with the two outcomes only this layer can
/// produce: the case was safely recorded, or the endpoint accepted it and the
/// device could not keep the link.
sealed class SubmitOutcome {
  const SubmitOutcome();
}

/// Accepted **and** stored. The draft is gone; the case is trackable.
class SubmitRecorded extends SubmitOutcome {
  const SubmitRecorded(this.submitted);

  final SubmittedCase submitted;
}

/// The endpoint accepted it, but local storage refused to keep the link.
///
/// The worst case in this whole area: the case exists and the only way back to
/// it may be lost. The draft is deliberately **kept** — with its key, so a
/// retry replays rather than files a second one — and the user is told
/// plainly.
class SubmitStoreFailed extends SubmitOutcome {
  const SubmitStoreFailed();
}

/// Nothing was sent: the stored case list could not be read.
///
/// Sending first and then failing to record the answer would strand the one
/// status link the endpoint hands out, so the attempt stops before the
/// network is touched.
class SubmitStoreUnavailable extends SubmitOutcome {
  const SubmitStoreUnavailable();
}

/// Nothing was sent: this draft is already being submitted.
///
/// A second form on the same draft must not start a parallel request under
/// the same key.
class SubmitInFlight extends SubmitOutcome {
  const SubmitInFlight();
}

/// The attempt ended in a way that requires the draft to be kept frozen, and
/// storage refused to keep it.
///
/// The freeze still holds for this session; the user is told that the draft
/// must not be changed before it is sent again.
class SubmitDraftStoreFailed extends SubmitOutcome {
  const SubmitDraftStoreFailed(this.result);

  final SubmissionResult result;
}

/// Everything the gateway itself reported.
class SubmitGatewaySaid extends SubmitOutcome {
  const SubmitGatewaySaid(this.result);

  final SubmissionResult result;
}

/// The draft is frozen after an ambiguous attempt and its key has outlived the
/// server's 30-day retention.
///
/// Sending now would file a **second** case, and generating a fresh key would
/// do the same thing while hiding it. So the app does neither on its own: it
/// stops and asks.
class SubmitKeyExpired extends SubmitOutcome {
  const SubmitKeyExpired(this.firstAttemptAt);

  final DateTime firstAttemptAt;
}

/// The frozen draft no longer matches what was sent.
///
/// Should be unreachable — the editor refuses edits while frozen — so this is
/// the guard that turns a bug into a stop rather than a duplicate case.
class SubmitPayloadChanged extends SubmitOutcome {
  const SubmitPayloadChanged();
}

/// The requests data on this device was wiped while this attempt ran.
///
/// Whatever the attempt produced — a status link, a frozen draft — is
/// dropped rather than written back into the store the person just emptied.
class SubmitDiscarded extends SubmitOutcome {
  const SubmitDiscarded();
}

/// Locally stored drafts, newest first.
///
/// Feedback drafts are written, sent and released here. An application draft
/// that an earlier version stored is only listed and deleted: new finance
/// applications are filed in the browser (AGENTS.md §2).
class RequestsController extends AsyncNotifier<List<RequestDraft>> {
  RequestStore get _store => ref.read(requestStoreProvider);
  AttachmentStore get _attachments => ref.read(attachmentStoreProvider);
  Future<void> _tail = Future<void>.value();

  int get _generation => ref.read(requestsDataGenerationProvider);

  Future<void> _serialized(
    Future<void> Function(List<RequestDraft> current, _DraftScope scope)
    mutation,
  ) {
    if (!ref.mounted) {
      return Future<void>.error(const RequestStoreUnavailable());
    }
    final _DraftScope scope = (store: _store, generation: _generation);
    final Future<void> result = _tail.then((_) async {
      _checkCurrent(scope);
      final List<RequestDraft> current = await _loaded();
      _checkCurrent(scope);
      await mutation(current, scope);
    });
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  void _checkCurrent(_DraftScope scope) {
    if (!ref.mounted || _generation != scope.generation) {
      throw const RequestStoreUnavailable();
    }
  }

  static RequestDraft? _findIn(List<RequestDraft> drafts, String id) {
    for (final RequestDraft draft in drafts) {
      if (draft.id == id) return draft;
    }
    return null;
  }

  @override
  Future<List<RequestDraft>> build() async =>
      _sorted(await _store.readDrafts());

  static List<RequestDraft> _sorted(List<RequestDraft> drafts) =>
      drafts.toList()..sort(
        (RequestDraft a, RequestDraft b) => b.updatedAt.compareTo(a.updatedAt),
      );

  List<RequestDraft> get _current => state.value ?? const <RequestDraft>[];

  /// The stored drafts — waiting for a load in progress, refusing a failed
  /// one. Writing an empty stand-in would replace every stored draft.
  Future<List<RequestDraft>> _loaded() async {
    try {
      await future;
    } catch (_) {
      throw const RequestStoreUnavailable();
    }
    if (!ref.mounted) throw const RequestStoreUnavailable();
    final AsyncValue<List<RequestDraft>> current = state;
    if (current.hasError || !current.hasValue) {
      throw const RequestStoreUnavailable();
    }
    return current.requireValue;
  }

  RequestDraft? byId(String id) {
    for (final RequestDraft draft in _current) {
      if (draft.id == id) return draft;
    }
    return null;
  }

  /// Creates an empty feedback draft.
  ///
  /// Not persisted yet: an editor the user opens and immediately leaves should
  /// not litter the list with blanks. [save] is what writes.
  FeedbackDraft createFeedback({required DateTime now}) => FeedbackDraft(
    id: 'draft-${now.microsecondsSinceEpoch}',
    createdAt: now,
    updatedAt: now,
    // Once, here — so a retry after a timeout carries the same key and the
    // receiving system replays instead of filing a second case.
    idempotencyKey: IdempotencyKey.generate(),
  );

  /// Inserts or replaces a draft.
  ///
  /// A completely blank draft is *removed* instead of stored — leaving the
  /// editor without typing anything should leave no trace. A **frozen** draft
  /// is refused: its bytes are the retry payload, and changing them under the
  /// same key is what turns a replay into a conflict or a duplicate.
  Future<void> save(FeedbackDraft draft, {required DateTime now}) {
    if (!ref.mounted) {
      return Future<void>.error(const RequestStoreUnavailable());
    }
    if (_isInFlight(draft.id)) return Future<void>.value();
    return _serialized((List<RequestDraft> current, _DraftScope scope) async {
      if (_isInFlight(draft.id)) return;
      final RequestDraft? existing = _findIn(current, draft.id);
      if (existing != null && existing.isFrozen) return;

      final List<RequestDraft> next = current
          .where((RequestDraft d) => d.id != draft.id)
          .toList();
      if (!draft.isEmpty) next.add(draft.copyWith(updatedAt: now));
      await _persist(next, scope);
    });
  }

  /// Deletes a draft — and, for an application draft of an earlier version,
  /// the files stored with it.
  ///
  /// Refused while the draft is being sent: an unclear outcome would freeze
  /// it again, and a deleted draft must not be brought back by that.
  Future<void> delete(String id) {
    if (!ref.mounted) {
      return Future<void>.error(const RequestStoreUnavailable());
    }
    if (_isInFlight(id)) return Future<void>.value();
    return _serialized((List<RequestDraft> current, _DraftScope scope) async {
      if (_isInFlight(id)) return;
      final RequestDraft? draft = _findIn(current, id);
      if (draft is FinanceApplicationDraft && draft.files.isNotEmpty) {
        // Remove the encrypted files first so a cleanup failure keeps the draft
        // visible for retry instead of orphaning sensitive copies on disk.
        await _attachments.deleteAll(draft.files.values);
        _checkCurrent(scope);
      }
      await _persist(
        current.where((RequestDraft d) => d.id != id).toList(),
        scope,
      );
    });
  }

  bool _isInFlight(String id) =>
      ref.read(requestsInFlightProvider).contains(id);

  /// Submits a draft and records the result.
  ///
  /// The order is the whole point:
  ///
  /// 1. send;
  /// 2. on success, **store the case first** — the status link is the only way
  ///    back and cannot be recovered from anywhere;
  /// 3. only then remove the draft.
  ///
  /// Any failure short of that leaves the draft exactly where it was. Nothing
  /// the user typed is ever lost to an error.
  ///
  /// While it runs, the draft is **in flight** ([requestsInFlightProvider]):
  /// saving, deleting, unfreezing and a second submit are all refused, from
  /// this screen or any other. And it never throws — a storage failure is an
  /// outcome the form has to show, not a crash that leaves its spinner
  /// running.
  Future<SubmitOutcome> submit(
    FeedbackDraft draft, {
    required DateTime now,
    SubmissionCancelToken? cancel,
  }) async {
    if (!ref.mounted) return const SubmitDiscarded();
    final RequestsInFlight inFlight = ref.read(
      requestsInFlightProvider.notifier,
    );
    if (inFlight.isWiping) return const SubmitDiscarded();
    // Claimed before the first await, so two taps cannot both get past it.
    if (inFlight.contains(draft.id)) return const SubmitInFlight();
    final int dataGeneration = _generation;
    final SubmissionCancelToken token = cancel ?? SubmissionCancelToken();
    final int generation = inFlight.start(draft.id, token);
    bool isCurrent() =>
        ref.mounted &&
        !inFlight.isWiping &&
        inFlight.isCurrent(generation) &&
        _generation == dataGeneration;
    try {
      final SubmitOutcome outcome = await _submit(
        draft,
        now: now,
        cancel: token,
        isCurrent: isCurrent,
      );
      return isCurrent() ? outcome : const SubmitDiscarded();
    } finally {
      inFlight.finish(draft.id, token);
    }
  }

  /// [isCurrent] turns false once the local requests data was wiped while
  /// this attempt ran. From then on nothing is written: no case, no frozen
  /// draft — the store the person just emptied stays empty.
  Future<SubmitOutcome> _submit(
    FeedbackDraft draft, {
    required DateTime now,
    required SubmissionCancelToken cancel,
    required bool Function() isCurrent,
  }) async {
    // Before anything goes out: an accepted case has to be recordable, and
    // the case list is what it is recorded into.
    try {
      await ref.read(submissionsProvider.future);
    } catch (_) {
      return isCurrent()
          ? const SubmitStoreUnavailable()
          : const SubmitDiscarded();
    }
    if (!isCurrent()) return const SubmitDiscarded();
    if (ref.read(submissionsProvider).hasError) {
      return const SubmitStoreUnavailable();
    }

    final PendingSubmission? pending = draft.pending;
    if (pending != null) {
      // A frozen draft may only be retried with byte-identical data.
      if (pending.fingerprint != draft.payloadFingerprint) {
        return const SubmitPayloadChanged();
      }
      if (pending.isExpiredAt(now)) {
        return SubmitKeyExpired(pending.firstAttemptAt);
      }
    }

    final RequestGateway gateway = ref.read(requestGatewayProvider);
    SubmissionResult result;
    try {
      result = await gateway.submitFeedback(draft, cancel: cancel);
    } catch (_) {
      // Whatever the client threw, the bytes may already have left. Unknown,
      // not failed: the draft freezes and a retry replays under the same key.
      result = const SubmissionOutcomeUnknown('client-error');
    }

    if (!isCurrent()) return const SubmitDiscarded();
    if (result is SubmissionAccepted) {
      return _record(draft, result, now, isCurrent);
    }

    if (result is SubmissionOutcomeUnknown) {
      // Freeze: the case may exist. The key and the exact payload have to
      // survive unchanged so a retry can replay instead of filing a second.
      if (!await _freezeSafely(draft, now, isCurrent)) {
        return SubmitDraftStoreFailed(result);
      }
    }
    return SubmitGatewaySaid(result);
  }

  Future<SubmitOutcome> _record(
    FeedbackDraft draft,
    SubmissionAccepted accepted,
    DateTime now,
    bool Function() isCurrent,
  ) async {
    final SubmittedCase submitted = SubmittedCase(
      id: draft.id,
      kind: draft.kind,
      submittedAt: now,
      statusUrl: accepted.statusUrl,
      receiptPdfUrl: accepted.receiptPdfUrl,
      number: accepted.number,
      localTitle: draft.feedback.trim(),
      wasReplay: accepted.wasReplay,
    );

    try {
      await ref.read(submissionsProvider.notifier).add(submitted);
    } catch (_) {
      // ANY failure to store, not just the store's own exception type: the
      // case exists and its link may now be lost, so the draft — with its key
      // — is kept rather than deleted on the way past a crash. And frozen:
      // the endpoint holds this key now, so only a byte-identical replay can
      // fetch the link again; an edited retry would end in a 409.
      if (!isCurrent()) return const SubmitDiscarded();
      await _freezeSafely(draft, now, isCurrent);
      return const SubmitStoreFailed();
    }
    if (!isCurrent()) return const SubmitDiscarded();

    try {
      await _serialized((List<RequestDraft> current, _DraftScope scope) async {
        if (!isCurrent()) return;
        await _persist(
          current.where((RequestDraft d) => d.id != draft.id).toList(),
          scope,
        );
      });
    } catch (_) {
      // The case is safely recorded — that is what counts. A replay of the
      // leftover draft under the same key files nothing new.
      return SubmitRecorded(submitted);
    }
    return SubmitRecorded(submitted);
  }

  /// [_freeze], reporting a storage failure instead of throwing it.
  ///
  /// The freeze is in this session's state either way ([_persist] publishes
  /// before it writes), so the form stays locked even when the disk refused.
  Future<bool> _freezeSafely(
    FeedbackDraft draft,
    DateTime now,
    bool Function() isCurrent,
  ) async {
    try {
      await _freeze(draft, now, isCurrent);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _freeze(
    FeedbackDraft draft,
    DateTime now,
    bool Function() isCurrent,
  ) => _serialized((List<RequestDraft> current, _DraftScope scope) async {
    if (!isCurrent()) return;
    final PendingSubmission pending = PendingSubmission(
      // The clock starts at the FIRST attempt: a later retry must not extend
      // a window the server measures from the original.
      firstAttemptAt: draft.pending?.firstAttemptAt ?? now,
      fingerprint: draft.payloadFingerprint,
    );
    await _persist(
      <RequestDraft>[
        ...current.where((RequestDraft d) => d.id != draft.id),
        draft.copyWith(pending: pending),
      ],
      scope,
      publishBeforeWrite: true,
    );
  });

  /// Lets the user abandon a frozen draft and send it as a **new** case.
  ///
  /// Used when the key has expired, or the replay was refused outright, and
  /// they decide to go on. Deliberately explicit: this is the one path that
  /// can produce a duplicate, and it must be a decision rather than a side
  /// effect.
  ///
  /// The draft gets a fresh idempotency key (docs/requests.md §4): it may be
  /// edited now, and under the old key a server that still knows it would
  /// answer the changed payload with a 409 instead of a new case.
  Future<void> unfreeze(String id) {
    if (!ref.mounted) {
      return Future<void>.error(const RequestStoreUnavailable());
    }
    if (_isInFlight(id)) return Future<void>.value();
    return _serialized((List<RequestDraft> current, _DraftScope scope) async {
      if (_isInFlight(id)) return;
      final RequestDraft? draft = _findIn(current, id);
      // An application draft cannot be sent from here any more, so there is
      // nothing to release it for.
      if (draft is! FeedbackDraft) return;
      await _persist(<RequestDraft>[
        ...current.where((RequestDraft d) => d.id != id),
        draft.asNewCase(idempotencyKey: IdempotencyKey.generate()),
      ], scope);
    });
  }

  Future<void> _persist(
    List<RequestDraft> drafts,
    _DraftScope scope, {
    bool publishBeforeWrite = false,
  }) async {
    final List<RequestDraft> sorted = _sorted(drafts);
    if (publishBeforeWrite) {
      _publish(sorted, scope);
      await scope.store.writeDrafts(sorted);
      return;
    }
    await scope.store.writeDrafts(sorted);
    _publish(sorted, scope);
  }

  void _publish(List<RequestDraft> next, _DraftScope scope) {
    if (ref.mounted && _generation == scope.generation) {
      state = AsyncData<List<RequestDraft>>(next);
    }
  }
}

/// The store a draft write was queued for, and the generation it belongs to.
typedef _DraftScope = ({RequestStore store, int generation});

/// The ids of drafts whose submission is running right now.
///
/// Also the handle a local wipe uses on them: [abandonAll] cancels every
/// running request and makes its result stale, so nothing it returns is
/// written back into the emptied store.
class RequestsInFlight extends Notifier<Set<String>> {
  final Map<String, SubmissionCancelToken> _tokens =
      <String, SubmissionCancelToken>{};
  int _generation = 0;
  int _wipingCount = 0;

  @override
  Set<String> build() => const <String>{};

  bool contains(String id) => state.contains(id);

  /// True while a local requests wipe is actively clearing storage.
  bool get isWiping => _wipingCount > 0;

  /// Marks [id] as being sent; returns the generation the attempt belongs to.
  int start(String id, [SubmissionCancelToken? cancel]) {
    if (cancel != null) _tokens[id] = cancel;
    state = <String>{...state, id};
    return _generation;
  }

  void finish(String id, [SubmissionCancelToken? token]) {
    if (token != null &&
        _tokens.containsKey(id) &&
        !identical(_tokens[id], token)) {
      return;
    }
    _tokens.remove(id);
    if (!ref.mounted) return;
    state = <String>{...state.where((String other) => other != id)};
  }

  /// Whether an attempt started in [generation] may still write its result.
  bool isCurrent(int generation) => generation == _generation;

  /// Blocks new submissions from starting and cancels all running ones until
  /// [endWipe] balances this call.
  void beginWipe() {
    _wipingCount++;
    abandonAll();
  }

  void endWipe() {
    if (_wipingCount > 0) _wipingCount--;
  }

  /// Cancels every running request and discards what they return.
  void abandonAll() {
    _generation++;
    for (final SubmissionCancelToken token in _tokens.values.toList()) {
      token.cancel();
    }
  }
}

final NotifierProvider<RequestsInFlight, Set<String>> requestsInFlightProvider =
    NotifierProvider<RequestsInFlight, Set<String>>(RequestsInFlight.new);

final AsyncNotifierProvider<RequestsController, List<RequestDraft>>
requestsProvider =
    AsyncNotifierProvider<RequestsController, List<RequestDraft>>(
      RequestsController.new,
      // A failed read stays an error the screen can show and retry, instead
      // of a "loading" state every write would wait on.
      retry: (_, _) => null,
    );
