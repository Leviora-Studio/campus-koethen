// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:html/dom.dart' as dom;

import '../../../core/images/bounded_image.dart';
import '../../../core/isolates/run_isolated.dart';
import '../../../core/links/safe_link_launcher.dart';
import '../../../core/locale/formatters.dart';
import '../../../core/media/memory_audio_player.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/text/html_in_background.dart';
import '../../../core/text/unbroken_runs.dart';
import '../../../core/theme/app_icons.dart';
import '../../../l10n/l10n.dart';
import '../application/moodle_providers.dart';
import '../domain/moodle_content.dart';
import '../domain/moodle_downloader.dart';
import '../domain/moodle_embedded_image.dart';
import '../domain/moodle_failure.dart';
import '../domain/moodle_profile.dart';

/// Renders a restricted subset of untrusted Moodle HTML without executing it.
/// Images from Moodle are fetched only when the user explicitly requests them.
///
/// The HTML is parsed on the spot only when it is short and cheap to parse,
/// otherwise in the background, its fallback shown meanwhile
/// ([parseHtmlFragmentInline]). A long text is laid out a part at a time:
/// the rest follows on request.
class MoodleRichText extends ConsumerStatefulWidget {
  const MoodleRichText({
    required this.htmlSource,
    required this.fallback,
    this.fileBaseUri,
    super.key,
  });

  final String? htmlSource;
  final String fallback;
  final Uri? fileBaseUri;

  @override
  ConsumerState<MoodleRichText> createState() => _MoodleRichTextState();
}

/// A paragraph is closed at the next block once it holds this many spans,
/// so that a long text becomes parts that can be laid out one by one.
const int _spansPerParagraph = 200;

/// How much is laid out at first, and with each request for more: spans of
/// text, and one for each other block. An ordinary description stays far
/// below it; a few thousand paragraphs take a moment each step.
const int _spansPerStep = 2000;

/// Maximum embedded Moodle images auto-fetched per rich-text document.
/// Additional images stay unloaded until the user explicitly loads them.
const int _maxAutoLoadedMoodleImages = 32;

/// Maximum embedded Moodle images fetched in parallel across a session.
const int _maxConcurrentMoodleImages = 3;

final _moodleImageLoadQueueProvider = Provider<_MoodleImageLoadQueue>((
  Ref ref,
) {
  ref.watch(moodleSessionGenerationProvider);
  final queue = _MoodleImageLoadQueue(
    maxConcurrent: _maxConcurrentMoodleImages,
  );
  ref.onDispose(queue.cancelPending);
  return queue;
});

class _MoodleImageLoadQueue {
  _MoodleImageLoadQueue({required this.maxConcurrent});

  final int maxConcurrent;
  int _active = 0;
  final Queue<_ImageQueueWaiter> _waiters = Queue<_ImageQueueWaiter>();

  Future<bool> acquire(MoodleDownloadCancel cancel) {
    if (cancel.isCancelled) return Future<bool>.value(false);
    if (_active < maxConcurrent) {
      _active++;
      return Future<bool>.value(true);
    }
    final waiter = _ImageQueueWaiter(cancel);
    _waiters.addLast(waiter);
    return waiter.completer.future;
  }

  void cancelWaiting(MoodleDownloadCancel cancel) {
    _waiters.removeWhere((waiter) {
      if (identical(waiter.cancel, cancel)) {
        if (!waiter.completer.isCompleted) waiter.completer.complete(false);
        return true;
      }
      return false;
    });
  }

  void release() {
    while (_waiters.isNotEmpty) {
      final waiter = _waiters.removeFirst();
      if (!waiter.cancel.isCancelled && !waiter.completer.isCompleted) {
        waiter.completer.complete(true);
        return;
      }
      if (!waiter.completer.isCompleted) waiter.completer.complete(false);
    }
    if (_active > 0) _active--;
  }

  void cancelPending() {
    while (_waiters.isNotEmpty) {
      final waiter = _waiters.removeFirst();
      if (!waiter.completer.isCompleted) waiter.completer.complete(false);
    }
  }
}

class _ImageQueueWaiter {
  _ImageQueueWaiter(this.cancel);
  final MoodleDownloadCancel cancel;
  final Completer<bool> completer = Completer<bool>();
}

class _MoodleRichTextState extends ConsumerState<MoodleRichText> {
  /// How many steps of [_spansPerStep] the reader has asked for.
  int _steps = 1;

  /// The source found too costly to parse on the spot, which is not tried
  /// there again while its background parse runs.
  String? _deferred;

  String? get htmlSource => widget.htmlSource;
  String get fallback => widget.fallback;
  Uri? get fileBaseUri => widget.fileBaseUri;

  @override
  void didUpdateWidget(covariant MoodleRichText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.htmlSource != oldWidget.htmlSource) _steps = 1;
  }

  /// [source] parsed, or `null` when it is to be shown as text — for now,
  /// while it is parsed in the background, or for good.
  dom.DocumentFragment? _fragmentOf(String source) {
    final MoodleParsedHtml parsed = ref.watch(moodleParsedHtmlProvider);
    if (parsed.contains(source)) return parsed.lookup(source);
    if (_deferred != source) {
      if (parseHtmlFragmentInline(source) case (
        tree: final dom.DocumentFragment? fragment,
      )) {
        return parsed.remember(source, fragment);
      }
      _deferred = source;
    }
    return ref.watch(_parsedInBackground(source)).value;
  }

  @override
  Widget build(BuildContext context) {
    final String? source = htmlSource;
    if (source == null || source.isEmpty) {
      return Text(breakUnbrokenRuns(fallback));
    }
    final dom.DocumentFragment? fragment = _fragmentOf(source);
    if (fragment == null) return Text(breakUnbrokenRuns(fallback));
    final List<InlineSpan> spans = <InlineSpan>[];
    final List<Widget> blocks = <Widget>[];
    // What laying out each of [blocks] costs, counted in spans.
    final List<int> weights = <int>[];
    final Set<String> links = <String>{};
    bool blockedLinks = false;
    int imageIndex = 0;
    final generation = ref.watch(moodleSessionGenerationProvider);
    // Cuts runs too long to lay out, counted across a paragraph's spans.
    final UnbrokenRunBreaker runs = UnbrokenRunBreaker();
    void addBlock(Widget block, [int weight = 1]) {
      blocks.add(block);
      weights.add(weight);
    }

    void flushText() {
      runs.reset();
      if (spans.isEmpty) return;
      addBlock(
        Text.rich(TextSpan(children: List<InlineSpan>.of(spans))),
        spans.length,
      );
      spans.clear();
    }

    // Open list levels: the next item number of an ordered list, null for a
    // bulleted one.
    final List<int?> listCounters = <int?>[];
    int preDepth = 0;

    void visit(dom.Node node, TextStyle style) {
      if (node is dom.Text) {
        spans.add(
          TextSpan(
            text: runs.apply(
              preDepth > 0
                  ? node.text
                  : node.text.replaceAll(RegExp(r'[\t\r\n ]+'), ' '),
            ),
            style: style,
          ),
        );
        return;
      }
      if (node is! dom.Element) return;
      final String tag = node.localName ?? '';
      // `title` and `head` appear when a whole exported document (a book
      // chapter) is parsed as a fragment; their text is not page content.
      if (const <String>{
        'script',
        'style',
        'svg',
        'form',
        'template',
        'title',
        'head',
      }.contains(tag)) {
        return;
      }
      if (const {'iframe', 'object', 'embed', 'video'}.contains(tag)) {
        final raw = node.attributes['src'] ?? node.attributes['data'];
        final target = raw == null ? null : _safeLink(raw);
        if (target != null) links.add(target.toString());
        flushText();
        addBlock(Text(context.l10n.moodleEmbedUnsupported));
        return;
      }
      if (tag == 'audio') {
        final candidates = <String>[
          if (node.attributes['src'] != null) node.attributes['src']!,
          for (final child in node.children)
            if (child.localName == 'source' && child.attributes['src'] != null)
              child.attributes['src']!,
        ];
        Uri? uri;
        for (final candidate in candidates) {
          uri = resolveMoodleEmbeddedAudioUri(candidate, base: fileBaseUri);
          if (uri != null) break;
        }
        flushText();
        if (uri == null) {
          addBlock(Text(context.l10n.moodleAudioUnavailable));
        } else {
          addBlock(
            _MoodleEmbeddedAudio(
              key: ValueKey((generation, imageIndex++, uri.toString())),
              uri: uri,
            ),
          );
        }
        return;
      }
      if (tag == 'math') {
        spans.add(
          TextSpan(
            text: _mathText(node) ?? context.l10n.moodleMathUnsupported,
            style: style,
          ),
        );
        return;
      }
      if (tag == 'img') {
        final uri = resolveMoodleEmbeddedImageUri(
          node.attributes['src'] ?? '',
          base: fileBaseUri,
        );
        final alt = (node.attributes['alt'] ?? '').trim();
        flushText();
        if (uri == null || imageIndex >= 5000) {
          if (alt.isNotEmpty) addBlock(Text(alt));
          addBlock(Text(context.l10n.moodleImageUnavailable));
        } else {
          addBlock(
            _MoodleEmbeddedImage(
              key: ValueKey((generation, imageIndex, uri.toString())),
              uri: uri,
              alt: alt,
              autoLoad: imageIndex < _maxAutoLoadedMoodleImages,
            ),
          );
          imageIndex++;
        }
        return;
      }
      if (tag == 'br') {
        spans.add(const TextSpan(text: '\n'));
        return;
      }
      if (tag == 'a' && node.attributes.containsKey('href')) {
        final Uri? target = _safeLink(node.attributes['href']!);
        if (target == null) {
          blockedLinks = true;
        } else {
          links.add(target.toString());
        }
      }
      final bool block = const <String>{
        'p',
        'div',
        'li',
        'tr',
        'h1',
        'h2',
        'h3',
        'h4',
        'h5',
        'h6',
        'blockquote',
        'pre',
      }.contains(tag);
      if (block && spans.length >= _spansPerParagraph) {
        // A new paragraph starts on a line of its own.
        flushText();
      } else if (block && spans.isNotEmpty) {
        spans.add(const TextSpan(text: '\n'));
      }
      if (tag == 'li') {
        final int? number = listCounters.isEmpty ? null : listCounters.last;
        if (number != null) listCounters[listCounters.length - 1] = number + 1;
        spans.add(TextSpan(text: number == null ? '• ' : '$number. '));
      }
      if (tag == 'tr') {
        bool first = true;
        for (final dom.Node child in node.nodes) {
          if (child is! dom.Element ||
              !<String>{'th', 'td'}.contains(child.localName)) {
            continue;
          }
          if (!first) spans.add(const TextSpan(text: ' | '));
          first = false;
          visit(child, style);
        }
        return;
      }
      TextStyle next = style;
      if (tag == 'strong' ||
          tag == 'b' ||
          tag == 'th' ||
          tag.startsWith('h') &&
              tag.length == 2 &&
              int.tryParse(tag[1]) != null) {
        next = next.copyWith(fontWeight: FontWeight.bold);
      }
      if (tag == 'em' || tag == 'i') {
        next = next.copyWith(fontStyle: FontStyle.italic);
      }
      final bool isList = tag == 'ol' || tag == 'ul';
      if (isList) {
        listCounters.add(
          tag == 'ol'
              ? (int.tryParse(node.attributes['start'] ?? '') ?? 1)
              : null,
        );
      }
      if (tag == 'pre') preDepth++;
      for (final dom.Node child in node.nodes) {
        visit(child, next);
      }
      if (tag == 'pre') preDepth--;
      if (isList) listCounters.removeLast();
    }

    for (final dom.Node node in fragment.nodes) {
      visit(node, const TextStyle());
    }
    flushText();
    int shown = 0;
    for (int budget = _steps * _spansPerStep; shown < blocks.length; shown++) {
      budget -= weights[shown];
      if (budget < 0 && shown > 0) break;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        ...blocks.take(shown),
        if (shown < blocks.length)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => setState(() => _steps++),
              icon: const Icon(AppIcons.keyboard_arrow_down),
              label: Text(context.l10n.moodleContentShowMore),
            ),
          ),
        if (links.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpacing.xs),
          Text(
            context.l10n.moodleContentLinks,
            style: Theme.of(context).textTheme.labelMedium,
          ),
          for (final String link in links)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  final l10n = context.l10n;
                  final result = await ref
                      .read(linkLauncherProvider)
                      .open(link);
                  if (messenger.mounted && result != LinkLaunchResult.opened) {
                    messenger.showSnackBar(
                      SnackBar(content: Text(l10n.moodleOpenLinkFailed)),
                    );
                  }
                },
                icon: const Icon(AppIcons.open_in_new),
                label: Text(link),
              ),
            ),
        ],
        if (blockedLinks)
          Text(
            context.l10n.moodleContentSomeLinksUnavailable,
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    );
  }
}

/// [source] parsed in a background isolate, or `null` when it is to be shown
/// as text — also when that takes longer than [htmlParseTimeLimit]. Kept
/// with the fragments parsed last ([moodleParsedHtmlProvider]), which the
/// next build reads; one that could not be parsed in time is not, and is
/// tried again when it is next shown.
final _parsedInBackground = FutureProvider.autoDispose
    .family<dom.DocumentFragment?, String>((Ref ref, String source) async {
      final MoodleParsedHtml parsed = ref.watch(moodleParsedHtmlProvider);
      try {
        return parsed.remember(
          source,
          await parseHtmlFragmentInBackground(source, wholeHtmlFragment),
        );
      } on IsolatedWorkFailed {
        return null;
      }
    });

/// The fragments of Moodle HTML parsed last, by source: a rebuild walks the
/// tree again but does not parse it again. The walk only reads them.
class MoodleParsedHtml {
  static const int _capacity = 16;

  final LinkedHashMap<String, dom.DocumentFragment?> _bySource =
      LinkedHashMap<String, dom.DocumentFragment?>();

  int get length => _bySource.length;

  bool contains(String source) => _bySource.containsKey(source);

  /// The fragment of [source], `null` for one shown as text.
  dom.DocumentFragment? lookup(String source) {
    // Most recently used last.
    final dom.DocumentFragment? fragment = _bySource.remove(source);
    return _bySource[source] = fragment;
  }

  dom.DocumentFragment? remember(
    String source,
    dom.DocumentFragment? fragment,
  ) {
    _bySource.remove(source);
    if (_bySource.length >= _capacity) _bySource.remove(_bySource.keys.first);
    return _bySource[source] = fragment;
  }

  void clear() => _bySource.clear();
}

/// The Moodle HTML parsed last ([MoodleParsedHtml]). Course content does not
/// outlive its session in memory: the fragments go when Moodle signs out or
/// another account signs in.
final Provider<MoodleParsedHtml> moodleParsedHtmlProvider =
    Provider<MoodleParsedHtml>((Ref ref) {
      ref.watch(moodleSessionGenerationProvider);
      final MoodleParsedHtml parsed = MoodleParsedHtml();
      ref.onDispose(parsed.clear);
      return parsed;
    });

class _MoodleEmbeddedAudio extends ConsumerStatefulWidget {
  const _MoodleEmbeddedAudio({required this.uri, super.key});
  final Uri uri;
  @override
  ConsumerState<_MoodleEmbeddedAudio> createState() =>
      _MoodleEmbeddedAudioState();
}

class _MoodleEmbeddedAudioState extends ConsumerState<_MoodleEmbeddedAudio> {
  final _player = MemoryAudioPlayer(sessionId: UniqueKey().toString());
  StreamSubscription<void>? _finishedSub;
  MoodleDownloadCancel? _cancel;
  Uint8List? _bytes;
  bool _busy = false;
  bool _loaded = false;
  bool _playing = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _finishedSub = _player.finished.listen((_) {
      if (mounted && _playing) {
        setState(() => _playing = false);
      }
    });
  }

  @override
  void dispose() {
    unawaited(_finishedSub?.cancel());
    _cancel?.cancel();
    unawaited(_player.stop().catchError((Object _) {}));
    super.dispose();
  }

  /// The native player holds one audio at a time. When resuming fails because
  /// another audio took over or playback already ended, the bytes are still in
  /// memory, so replay from the beginning without downloading a second time.
  Future<void> _resumeOrReplay() async {
    try {
      await _player.resume();
      _playing = true;
    } on PlatformException {
      final bytes = _bytes;
      if (bytes == null) rethrow;
      await _player.play(bytes);
      _playing = true;
    }
  }

  Future<void> _toggle() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      if (!_loaded) {
        final cancel = _cancel = MoodleDownloadCancel();
        final doc = await ref
            .read(moodleRepositoryProvider)
            .downloadFile(
              MoodleFile(
                fileName: widget.uri.pathSegments.last,
                fileUrl: widget.uri.toString(),
              ),
              cancel: cancel,
            );
        if (!mounted || cancel.isCancelled) return;
        _bytes = doc.bytes;
        await _player.play(doc.bytes);
        if (!mounted) {
          await _player.stop();
          return;
        }
        _loaded = true;
        _playing = true;
      } else if (_playing) {
        try {
          await _player.pause();
        } on PlatformException {
          // Already finished or superseded by another player: stay paused.
        }
        _playing = false;
      } else {
        await _resumeOrReplay();
      }
    } catch (_) {
      if (mounted) {
        _failed = true;
        _loaded = false;
        _playing = false;
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _cancel = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (_failed) Text(context.l10n.moodleAudioUnavailable),
      TextButton.icon(
        onPressed: _busy ? null : _toggle,
        icon: Icon(_playing ? AppIcons.pause_outlined : AppIcons.play_outlined),
        label: Text(
          _playing
              ? context.l10n.moodleAudioPause
              : context.l10n.moodleAudioPlay,
        ),
      ),
      if (_busy) const CircularProgressIndicator(),
    ],
  );
}

class _MoodleEmbeddedImage extends ConsumerStatefulWidget {
  const _MoodleEmbeddedImage({
    required this.uri,
    required this.alt,
    this.autoLoad = true,
    super.key,
  });
  final Uri uri;
  final String alt;
  final bool autoLoad;

  @override
  ConsumerState<_MoodleEmbeddedImage> createState() =>
      _MoodleEmbeddedImageState();
}

class _MoodleEmbeddedImageState extends ConsumerState<_MoodleEmbeddedImage> {
  MoodleDownloadCancel? _cancel;
  _MoodleImageLoadQueue? _queue;
  ImageProvider<Object>? _image;
  String? _svg;
  DateTime? _offlineAt;
  bool _loading = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (widget.autoLoad) {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    final cancel = _cancel;
    if (cancel != null) {
      cancel.cancel();
      _queue?.cancelWaiting(cancel);
    }
    _image?.evict();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading) return;
    final cancel = MoodleDownloadCancel();
    final queue = ref.read(_moodleImageLoadQueueProvider);
    _queue = queue;
    setState(() {
      _loading = true;
      _failed = false;
      _cancel = cancel;
    });
    final bool acquired = await queue.acquire(cancel);
    if (!acquired || !mounted || cancel.isCancelled) {
      if (acquired) queue.release();
      if (mounted && identical(_cancel, cancel)) {
        setState(() {
          _loading = false;
          _cancel = null;
        });
      }
      return;
    }
    try {
      final document = await ref
          .read(moodleRepositoryProvider)
          .loadEmbeddedImage(
            MoodleFile(
              fileName: widget.uri.pathSegments.last,
              fileUrl: widget.uri.toString(),
            ),
            cancel: cancel,
          );
      if (!mounted || cancel.isCancelled) return;
      setState(() {
        _image?.evict();
        if (widget.uri.path.toLowerCase().endsWith('.svg')) {
          _image = null;
          _svg = utf8.decode(document.document.bytes);
        } else {
          _svg = null;
          // Scaled to 1200 only after decoding whole: refused first when
          // the whole is more than a picture may decode into.
          _image = BoundedImage(
            ResizeImage(
              MemoryImage(document.document.bytes),
              width: 1200,
              height: 1200,
              policy: ResizeImagePolicy.fit,
            ),
          );
        }
        _offlineAt = document.isOffline ? document.fetchedAt : null;
      });
    } on MoodleFailure catch (error) {
      if (mounted && !cancel.isCancelled) {
        setState(() {
          _failed = true;
          if (<MoodleFailureKind>{
            MoodleFailureKind.permissionDenied,
            MoodleFailureKind.tokenExpired,
            MoodleFailureKind.tokenRejected,
          }.contains(error.kind)) {
            _image?.evict();
            _image = null;
            _svg = null;
            _offlineAt = null;
          }
        });
      }
    } catch (_) {
      if (mounted && !cancel.isCancelled) setState(() => _failed = true);
    } finally {
      queue.release();
      if (mounted && !cancel.isCancelled) {
        setState(() {
          _loading = false;
          _cancel = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final image = _image;
    if (image != null || _svg != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_failed) Text(l10n.moodleImageUnavailable),
          if (_offlineAt != null) ...[
            Text(
              l10n.moodlePageOffline(
                AppDateFormats.dateTime(
                  _offlineAt!,
                  Localizations.localeOf(context).languageCode,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: _loading ? null : _load,
              icon: const Icon(AppIcons.refresh),
              label: Text(l10n.moodleRefresh),
            ),
          ],
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 400),
            child: _svg != null
                ? SvgPicture.string(
                    _svg!,
                    fit: BoxFit.contain,
                    semanticsLabel: widget.alt.isEmpty
                        ? l10n.moodleImage
                        : widget.alt,
                    placeholderBuilder: (_) =>
                        Text(l10n.moodleImageUnavailable),
                  )
                : Image(
                    image: image!,
                    fit: BoxFit.contain,
                    semanticLabel: widget.alt.isEmpty
                        ? l10n.moodleImage
                        : widget.alt,
                    errorBuilder: (_, _, _) =>
                        Text(l10n.moodleImageUnavailable),
                  ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.alt.isNotEmpty) Text(widget.alt),
        if (_failed) Text(l10n.moodleImageUnavailable),
        if (_loading)
          Semantics(
            liveRegion: true,
            label: l10n.commonLoadingSemanticLabel,
            child: const CircularProgressIndicator(),
          )
        else if (_failed || !widget.autoLoad)
          TextButton.icon(
            onPressed: _load,
            icon: const Icon(AppIcons.refresh),
            label: Text(l10n.moodleRefresh),
          ),
      ],
    );
  }
}

/// A small, unambiguous textual MathML subset; unknown structures are not
/// flattened into misleading mathematics.
String? _mathText(dom.Element node) {
  final String tag = node.localName ?? '';
  final children = node.children;
  if (tag == 'semantics') {
    if (children.isEmpty ||
        children.first.localName == 'annotation' ||
        children
            .skip(1)
            .any(
              (child) =>
                  !{'annotation', 'annotation-xml'}.contains(child.localName),
            )) {
      return null;
    }
    return _mathText(children.first);
  }
  if (tag == 'mtable') {
    if (children.isEmpty || children.any((child) => child.localName != 'mtr')) {
      return null;
    }
    final rows = <String>[];
    for (final row in children) {
      if (row.children.isEmpty ||
          row.children.any((cell) => cell.localName != 'mtd')) {
        return null;
      }
      final values = <String>[];
      for (final cell in row.children) {
        if (cell.children.length != 1) return null;
        final value = _mathText(cell.children.single);
        if (value == null) return null;
        values.add(value);
      }
      rows.add('[${values.join(', ')}]');
    }
    return rows.join('; ');
  }
  if (<String>{'mi', 'mn', 'mo', 'mtext'}.contains(tag)) {
    if (children.isNotEmpty) return null;
    return node.text.trim();
  }
  if (<String>{'math', 'mrow', 'mstyle'}.contains(tag)) {
    if (children.isEmpty) return null;
    final parts = <String>[];
    for (final child in children) {
      final value = _mathText(child);
      if (value == null) return null;
      parts.add(value);
    }
    return parts.join('');
  }
  if (<String>{'mfrac', 'msup', 'msub', 'munder', 'mover'}.contains(tag) &&
      children.length == 2) {
    final left = _mathText(children[0]);
    final right = _mathText(children[1]);
    if (left == null || right == null) return null;
    return switch (tag) {
      'mfrac' => '($left)/($right)',
      'msup' || 'mover' => '($left)^($right)',
      _ => '($left)_($right)',
    };
  }
  if ((tag == 'msubsup' || tag == 'munderover') && children.length == 3) {
    final base = _mathText(children[0]);
    final sub = _mathText(children[1]);
    final sup = _mathText(children[2]);
    if (base == null || sub == null || sup == null) return null;
    return '($base)_($sub)^($sup)';
  }
  if (tag == 'mroot' && children.length == 2) {
    final radicand = _mathText(children[0]);
    final index = _mathText(children[1]);
    if (radicand == null || index == null) return null;
    return 'root($index, $radicand)';
  }
  if (tag == 'msqrt' && children.isNotEmpty) {
    final values = children.map(_mathText).toList();
    return values.any((value) => value == null) ? null : '√(${values.join()})';
  }
  return null;
}

/// Only absolute HTTPS without query/fragment, plus root-relative Moodle links
/// and Moodle activity links with one positive numeric id. Query strings may
/// contain credentials or one-use tokens, so no arbitrary query is shared.
Uri? _safeLink(String raw) {
  final String value = raw.trim();
  if (value.isEmpty ||
      value.length > 2048 ||
      value.contains(RegExp(r'[\x00-\x20\x7f]'))) {
    return null;
  }
  final Uri? parsed = Uri.tryParse(value);
  if (parsed == null) return null;
  final Uri uri;
  if (!parsed.hasScheme) {
    if (!value.startsWith('/') || value.startsWith('//')) return null;
    uri = Uri.parse(const MoodleProfile().webUrl).resolveUri(parsed);
  } else {
    uri = parsed;
  }
  if (uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.port != 443 ||
      uri.userInfo.isNotEmpty ||
      uri.hasFragment) {
    return null;
  }
  if (uri.hasQuery) {
    final Map<String, List<String>> parameters;
    try {
      parameters = uri.queryParametersAll;
    } on FormatException {
      return null;
    }
    if (!const MoodleProfile().allows(uri) ||
        parameters.length != 1 ||
        !parameters.containsKey('id') ||
        parameters['id']!.length != 1 ||
        !RegExp(r'^[1-9][0-9]*$').hasMatch(parameters['id']!.single)) {
      return null;
    }
  }
  if (!SafeLinkLauncher.isAllowed(uri.toString())) return null;
  return uri;
}
