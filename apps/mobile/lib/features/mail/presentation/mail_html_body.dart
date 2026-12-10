// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:html/dom.dart' as dom;

import '../../../core/documents/app_document.dart';
import '../../../core/documents/document_viewer_screen.dart';
import '../../../core/images/bounded_image.dart';
import '../../../core/links/linkified_text.dart';
import '../../../core/links/safe_link_launcher.dart';
import '../../../core/text/html_in_background.dart';
import '../../../core/text/unbroken_runs.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/contrast.dart';
import '../../../l10n/l10n.dart';
import '../data/mail_html_vetting.dart';
import '../domain/mail_html_limits.dart';
import '../domain/mail_image_source.dart';
import '../domain/mail_message.dart';
import 'mail_history_split.dart';
import 'mail_html_css.dart';
import 'mail_link_confirmation.dart';

/// Renders a mail's HTML with Flutter's own widgets — paragraphs, headings,
/// lists, quotes, tables, signatures and the pictures the message carries.
///
/// No message code runs and nothing is loaded from the network: pictures
/// come only from the message itself (`cid:` parts and `data:` URLs).
/// Pictures hosted elsewhere stay unloaded and are counted in a notice;
/// one with a name or a link can be opened in the browser on purpose. The
/// quoted history of a reply is collapsed behind a button, as in Exchange.
class MailHtmlBody extends ConsumerStatefulWidget {
  const MailHtmlBody({required this.detail, super.key});

  final MailMessageDetail detail;

  @override
  ConsumerState<MailHtmlBody> createState() => _MailHtmlBodyState();
}

const MailHtmlSplit _nothing = (main: <dom.Node>[], history: <dom.Node>[]);

/// The tree of [document] split into message and history; runs in the
/// background isolate for a large body.
MailHtmlSplit _splitDocument(dom.Document document) {
  final dom.Element? body = document.body;
  return body == null ? _nothing : splitHtmlHistory(body);
}

class _MailHtmlBodyState extends ConsumerState<MailHtmlBody> {
  final Map<String, TapGestureRecognizer> _links =
      <String, TapGestureRecognizer>{};

  /// Null while a large body is parsed in the background; its text shows
  /// meanwhile.
  MailHtmlSplit? _split;
  int _parses = 0;
  bool _showHistory = false;

  /// How many steps of [_MailLayoutWeight.perStep] units are laid out.
  int _steps = 1;

  @override
  void initState() {
    super.initState();
    _load(widget.detail.html);
  }

  /// The gateway parsed this HTML in the background and kept it only when
  /// its tree was sane. It is parsed once more to be shown: on the spot when
  /// it is short and cheap ([parseHtmlInline]), otherwise in the background,
  /// with its text shown meanwhile. Either parse measures the tree before
  /// the recursive walk, so nothing can overflow the stack. Nothing to
  /// render means the plain text body is shown instead.
  void _load(String? source) {
    final int parse = ++_parses;
    if (source == null) {
      _split = _nothing;
      return;
    }
    if (parseHtmlInline(source) case (tree: final dom.Document? document)) {
      _split = document == null ? _nothing : _splitDocument(document);
      return;
    }
    _split = null;
    unawaited(
      parseMailHtmlInBackground(source, _splitDocument).then((
        MailHtmlSplit? split,
      ) {
        if (!mounted || parse != _parses) return;
        setState(() => _split = split ?? _nothing);
      }),
    );
  }

  @override
  void didUpdateWidget(covariant MailHtmlBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.detail.html != oldWidget.detail.html) {
      _load(widget.detail.html);
      _showHistory = false;
      _steps = 1;
      _disposeLinks();
    }
  }

  @override
  void dispose() {
    _disposeLinks();
    super.dispose();
  }

  void _disposeLinks() {
    for (final TapGestureRecognizer link in _links.values) {
      link.dispose();
    }
    _links.clear();
  }

  Future<void> _open(String url) async {
    // The sender chose the link's text; where it leads is shown first.
    if (!await confirmMailLink(context, url) || !mounted) return;
    final LinkLaunchResult result = await ref
        .read(linkLauncherProvider)
        .open(url);
    if (!mounted || result == LinkLaunchResult.opened) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(context.l10n.errorLinkNotOpened)));
  }

  @override
  Widget build(BuildContext context) {
    final _MailHtmlRenderer renderer = _MailHtmlRenderer(
      context: context,
      inlineImages: widget.detail.inlineImages,
      onOpen: _open,
      recognizer: (String link) => _links.putIfAbsent(
        link,
        () => TapGestureRecognizer()..onTap = () => _open(link),
      ),
    );
    final MailHtmlSplit? split = _split;
    if (split == null) {
      return LinkifiedText(
        widget.detail.body,
        style: renderer.baseStyle,
        confirmOpen: confirmMailLink,
      );
    }
    final _MailBlocks main = renderer.render(split.main);
    final bool hasHistory = split.history.isNotEmpty;
    final _MailBlocks? history = hasHistory && _showHistory
        ? renderer.render(split.history)
        : null;
    if (main.blocks.isEmpty && !hasHistory) {
      return LinkifiedText(
        widget.detail.body,
        style: renderer.baseStyle,
        confirmOpen: confirmMailLink,
      );
    }
    // A step at a time: the message first, its history only once all of
    // the message is laid out.
    final int budget = _steps * _MailLayoutWeight.perStep;
    final ({int count, int used}) shownMain = _MailLayoutWeight.fitting(
      main.weights,
      budget,
    );
    final bool mainShown = shownMain.count == main.blocks.length;
    final int shownHistory = history == null || !mainShown
        ? 0
        : budget - shownMain.used <= 0
        ? 0
        : _MailLayoutWeight.fitting(
            history.weights,
            budget - shownMain.used,
          ).count;
    final bool more =
        !mainShown || (history != null && shownHistory < history.blocks.length);
    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (renderer.blockedImages > 0) ...<Widget>[
            MailRemoteImagesNotice(count: renderer.blockedImages),
            const SizedBox(height: AppSpacing.lg),
          ],
          ...main.blocks.take(shownMain.count),
          if (hasHistory && mainShown) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            MailHistoryToggle(
              expanded: _showHistory,
              onPressed: () => setState(() => _showHistory = !_showHistory),
            ),
            if (history != null) ...<Widget>[
              const SizedBox(height: AppSpacing.sm),
              ...history.blocks.take(shownHistory),
            ],
          ],
          if (more)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => setState(() => _steps++),
                icon: const Icon(AppIcons.keyboard_arrow_down),
                label: Text(context.l10n.mailContentShowMore),
              ),
            ),
        ],
      ),
    );
  }
}

/// A plain-text body: the text with tappable links, a `-- ` signature set
/// apart, and quoted history collapsed like in [MailHtmlBody].
class MailPlainTextBody extends StatefulWidget {
  const MailPlainTextBody({required this.text, super.key});

  final String text;

  @override
  State<MailPlainTextBody> createState() => _MailPlainTextBodyState();
}

class _MailPlainTextBodyState extends State<MailPlainTextBody> {
  bool _showHistory = false;

  @override
  void didUpdateWidget(covariant MailPlainTextBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) _showHistory = false;
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextStyle? style = mailBodyTextStyle(context);
    final MailTextSplit split = splitPlainTextHistory(widget.text);
    final int signatureAt = split.main.lastIndexOf('\n-- \n');
    final String text = signatureAt < 0
        ? split.main
        : split.main.substring(0, signatureAt).trimRight();
    final String? signature = signatureAt < 0
        ? null
        : split.main.substring(signatureAt + 5).trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        LinkifiedText(text, style: style, confirmOpen: confirmMailLink),
        if (signature != null && signature.isNotEmpty)
          MailSignatureBlock(
            children: <Widget>[
              LinkifiedText(
                signature,
                style: style?.copyWith(color: colors.textSecondary),
                confirmOpen: confirmMailLink,
              ),
            ],
          ),
        if (split.history case final String history) ...<Widget>[
          const SizedBox(height: AppSpacing.md),
          MailHistoryToggle(
            expanded: _showHistory,
            onPressed: () => setState(() => _showHistory = !_showHistory),
          ),
          if (_showHistory) ...<Widget>[
            const SizedBox(height: AppSpacing.sm),
            LinkifiedText(
              history,
              style: style?.copyWith(color: colors.textSecondary),
              confirmOpen: confirmMailLink,
            ),
          ],
        ],
      ],
    );
  }
}

/// The reading size of a message body: a little more leading than ordinary
/// UI text, because a mail is read as running prose.
TextStyle? mailBodyTextStyle(BuildContext context) =>
    Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.45);

/// The button that shows or hides the quoted history of a reply.
class MailHistoryToggle extends StatelessWidget {
  const MailHistoryToggle({
    required this.expanded,
    required this.onPressed,
    super.key,
  });

  final bool expanded;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(
          expanded ? AppIcons.keyboard_arrow_up : AppIcons.more_horiz,
          size: AppSizes.iconSmall,
        ),
        label: Text(expanded ? l10n.mailHideHistory : l10n.mailShowHistory),
      ),
    );
  }
}

/// A signature: set apart by a short drawn rule — the app's bar line — and
/// otherwise left as the sender wrote it.
class MailSignatureBlock extends StatelessWidget {
  const MailSignatureBlock({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: SizedBox(
              width: AppSpacing.xl,
              height: AppSizes.rule,
              child: ColoredBox(color: context.colors.rule),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          ...children,
        ],
      ),
    );
  }
}

/// Says that pictures hosted elsewhere were not loaded, and why.
class MailRemoteImagesNotice extends StatelessWidget {
  const MailRemoteImagesNotice({required this.count, super.key});

  final int count;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceVariant,
        borderRadius: BorderRadius.circular(AppRadius.badge),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          children: <Widget>[
            Icon(
              AppIcons.privacy_tip_outlined,
              size: AppSizes.iconSmall,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                context.l10n.mailRemoteImagesBlocked(count),
                style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Blocks of a message and what laying out each of them costs.
typedef _MailBlocks = ({List<Widget> blocks, List<int> weights});

/// How much of a message is laid out at a time.
///
/// Within the node budget a message can still hold some twelve thousand
/// paragraphs, and laying them all out when it opens takes seconds on a
/// phone. The message shows its blocks up to [perStep] units, the rest a step
/// at a time on request — the way a long Moodle description is shown.
abstract final class _MailLayoutWeight {
  /// Units laid out per step: far more than an ordinary message or
  /// newsletter needs.
  static const int perStep = 800;

  /// Spans of one paragraph that weigh as much as another paragraph.
  static const int spansPerUnit = 50;

  /// How many of [weights] fit into [budget], at least one; and the units
  /// they take.
  static ({int count, int used}) fitting(List<int> weights, int budget) {
    int used = 0;
    int count = 0;
    for (final int weight in weights) {
      if (count > 0 && used + weight > budget) break;
      used += weight;
      count++;
    }
    return (count: count, used: used);
  }
}

/// Everything one pass over the HTML needs to know.
@immutable
class _Ctx {
  const _Ctx({required this.style, this.link, this.align = TextAlign.start});

  final TextStyle style;
  final String? link;
  final TextAlign align;

  _Ctx copyWith({TextStyle? style, String? link, TextAlign? align}) => _Ctx(
    style: style ?? this.style,
    link: link ?? this.link,
    align: align ?? this.align,
  );
}

class _MailHtmlRenderer {
  _MailHtmlRenderer({
    required this.context,
    required this.inlineImages,
    required this.onOpen,
    required this.recognizer,
  }) : colors = context.colors,
       theme = Theme.of(context),
       baseStyle = mailBodyTextStyle(context) ?? const TextStyle();

  final BuildContext context;
  final Map<String, Uint8List> inlineImages;
  final Future<void> Function(String url) onOpen;
  final TapGestureRecognizer Function(String link) recognizer;
  final AppColors colors;
  final ThemeData theme;
  final TextStyle baseStyle;

  /// Pictures hosted elsewhere that were left unloaded.
  int blockedImages = 0;

  /// The pixels the message's pictures may still decode into.
  int _pictureBudget = maxMailPicturePixels;

  /// The pictures admitted so far, by identity: a picture shown twice is
  /// decoded once.
  final Map<Uint8List, int> _admitted = Map<Uint8List, int>.identity();

  /// The pixels [bytes] decode into, taken from the message's budget — or
  /// `null` when the picture is not to be decoded: it declares no size,
  /// none at all, or more than is left of [maxMailPicturePixels].
  int? admitPicture(Uint8List bytes) {
    if (_admitted[bytes] case final int pixels) return pixels;
    final int? pixels = mailPicturePixels(bytes);
    if (pixels == null || pixels <= 0 || pixels > _pictureBudget) return null;
    _pictureBudget -= pixels;
    return _admitted[bytes] = pixels;
  }

  double get baseSize => baseStyle.fontSize ?? 16;

  _MailBlocks render(List<dom.Node> nodes) {
    final _MailBlocks rendered = _Flow(this)
        .weighted(nodes, _Ctx(style: baseStyle));
    final List<Widget> blocks = rendered.blocks;
    // The message header already ends in a rule. A forward with an empty
    // preface opens with the client's own separator, which would draw a
    // second line under it with a blank band between the two.
    // Removed in one go: one at a time from the front, each removal moves
    // all the rest, and a body can open with thousands of rules.
    int leading = 0;
    while (leading < blocks.length &&
        (blocks[leading] is Divider || blocks[leading] is _Gap)) {
      leading++;
    }
    blocks.removeRange(0, leading);
    rendered.weights.removeRange(0, leading);
    return rendered;
  }

  /// A sender's colour only where it stays readable on the app's
  /// background — black text in dark mode would otherwise vanish.
  Color? readable(Color? color) {
    if (color == null) return null;
    return Contrast.ratio(color, theme.scaffoldBackgroundColor) >=
            Contrast.aaLarge
        ? color
        : null;
  }

  TextStyle get monospace => baseStyle.copyWith(
    fontFamily: 'monospace',
    fontFamilyFallback: const <String>['Menlo', 'Courier New', 'Courier'],
    fontSize: baseSize * 0.875,
  );
}

const Set<String> _ignored = <String>{
  'head',
  'title',
  'meta',
  'link',
  'script',
  'style',
  'noscript',
  'iframe',
  'object',
  'embed',
  'template',
  'svg',
  'form',
  'input',
  'button',
  'select',
  'textarea',
  'video',
  'audio',
  'map',
};

const Set<String> _blocks = <String>{
  'address',
  'article',
  'aside',
  'center',
  'dd',
  'div',
  'dl',
  'dt',
  'figcaption',
  'figure',
  'footer',
  'header',
  'main',
  'nav',
  'p',
  'section',
  'tbody',
  'td',
  'tfoot',
  'th',
  'thead',
  'tr',
};

final RegExp _whiteSpace = RegExp(r'[\t\r\n\f ]+');

/// The text of a `<pre>` block without its first newline and trailing
/// whitespace. Trimmed by hand: `\s+$` rescans every whitespace run from each
/// of its positions, quadratic in a run any sender can make long.
String _preText(String text) =>
    (text.startsWith('\n') ? text.substring(1) : text).trimRight();

/// One column of blocks. Inline content collects into the current paragraph
/// until a block boundary ends it.
class _Flow {
  _Flow(this.r);

  final _MailHtmlRenderer r;
  final List<Widget> _out = <Widget>[];

  /// What laying out each block of [_out] costs, in [_MailLayoutWeight]
  /// units: a paragraph, a picture, a table cell — counted through every
  /// nested flow.
  final List<int> _weights = <int>[];

  /// The units of every block so far, for the flow that nests this one.
  int units = 0;

  /// The units of nested flows built for the block about to be added.
  int _nestedUnits = 0;
  final List<InlineSpan> _spans = <InlineSpan>[];
  TextAlign _paragraphAlign = TextAlign.start;
  bool _lineStart = true;
  bool _trailingSpace = false;
  bool _blankLine = false;

  /// Cuts runs too long to lay out, counted across the paragraph's spans.
  final UnbrokenRunBreaker _runs = UnbrokenRunBreaker();

  List<Widget> build(Iterable<dom.Node> nodes, _Ctx ctx) =>
      weighted(nodes, ctx).blocks;

  /// The blocks of [nodes] with what laying out each of them costs.
  _MailBlocks weighted(Iterable<dom.Node> nodes, _Ctx ctx) {
    for (final dom.Node node in nodes) {
      _visit(node, ctx);
    }
    _flush();
    // Gaps weigh nothing, so trimming them changes no total.
    while (_out.isNotEmpty && _out.last is _Gap) {
      _out.removeLast();
      _weights.removeLast();
    }
    int leading = 0;
    while (leading < _out.length && _out[leading] is _Gap) {
      leading++;
    }
    _out.removeRange(0, leading);
    _weights.removeRange(0, leading);
    return (blocks: _out, weights: _weights);
  }

  List<Widget> _sub(Iterable<dom.Node> nodes, _Ctx ctx) {
    final _Flow nested = _Flow(r);
    final List<Widget> blocks = nested.build(nodes, ctx);
    _nestedUnits += nested.units;
    return blocks;
  }

  void _add(Widget widget, int weight) {
    _out.add(widget);
    _weights.add(weight);
    units += weight;
  }

  void _block(Widget widget) {
    _flush();
    _add(widget, 1 + _nestedUnits);
    _nestedUnits = 0;
  }

  void _gap(double height) {
    _flush();
    if (_out.isEmpty || _out.last is _Gap) return;
    _add(_Gap(height), 0);
  }

  void _flush() {
    while (_spans.isNotEmpty &&
        _spans.last is TextSpan &&
        (_spans.last as TextSpan).text == '\n') {
      _spans.removeLast();
    }
    if (_spans.isEmpty) {
      if (_blankLine) _add(_Gap(r.baseSize * 1.2), 0);
    } else {
      _add(
        Text.rich(
          TextSpan(children: List<InlineSpan>.of(_spans)),
          style: r.baseStyle,
          textAlign: _paragraphAlign,
        ),
        1 + _spans.length ~/ _MailLayoutWeight.spansPerUnit,
      );
    }
    _spans.clear();
    _runs.reset();
    _lineStart = true;
    _trailingSpace = false;
    _blankLine = false;
  }

  void _write(String text, _Ctx ctx) {
    String value = text.replaceAll(_whiteSpace, ' ');
    if (_lineStart || _trailingSpace) value = value.trimLeft();
    if (value.isEmpty) {
      // Outlook writes an empty line as a paragraph holding only `&nbsp;`.
      if (_spans.isEmpty && text.contains('\u00a0')) _blankLine = true;
      return;
    }
    if (_spans.isEmpty) _paragraphAlign = ctx.align;
    final String? link = ctx.link;
    _spans.add(
      TextSpan(
        text: _runs.apply(value),
        style: link == null
            ? ctx.style
            : ctx.style.copyWith(
                color: r.colors.primary,
                decoration: TextDecoration.underline,
                decorationColor: r.colors.primary,
              ),
        recognizer: link == null ? null : r.recognizer(link),
      ),
    );
    _trailingSpace = value.endsWith(' ');
    _lineStart = false;
  }

  void _inline(InlineSpan span, _Ctx ctx) {
    if (_spans.isEmpty) _paragraphAlign = ctx.align;
    _spans.add(span);
    _lineStart = false;
    _trailingSpace = false;
  }

  void _visit(dom.Node node, _Ctx ctx) {
    if (node is dom.Text) {
      _write(node.data, ctx);
      return;
    }
    if (node is! dom.Element) return;
    final String tag = node.localName ?? '';
    if (_ignored.contains(tag) || node.attributes.containsKey('hidden')) {
      return;
    }
    final MailInlineCss css = MailInlineCss.of(node);
    if (css.hidden) return;

    switch (tag) {
      case 'br':
        if (_spans.isEmpty) {
          _blankLine = true;
        } else {
          _spans.add(TextSpan(text: '\n', style: ctx.style));
          _lineStart = true;
          _trailingSpace = false;
        }
        return;
      case 'hr':
        _block(
          Divider(
            height: AppSpacing.xl,
            thickness: AppSizes.hairline,
            color: r.colors.outline,
          ),
        );
        return;
      case 'img':
        _image(node, css, ctx);
        return;
      case 'table':
        _block(_table(node, ctx));
        return;
      case 'ul' || 'ol':
        _block(_list(node, ctx));
        _gap(AppSpacing.sm);
        return;
      case 'li':
        _block(_listItem(node.nodes, '•', ctx));
        return;
      case 'blockquote':
        _block(_quote(node, ctx));
        return;
      case 'pre':
        _block(_pre(node));
        return;
      case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
        _gap(AppSpacing.sm);
        _block(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _sub(node.nodes, _heading(tag, css, ctx)),
          ),
        );
        _gap(AppSpacing.sm);
        return;
    }

    if (_isSignature(node)) {
      _block(
        MailSignatureBlock(
          children: _sub(
            node.nodes,
            ctx.copyWith(
              style: ctx.style.copyWith(color: r.colors.textSecondary),
            ),
          ),
        ),
      );
      return;
    }

    if (_blocks.contains(tag)) {
      _flush();
      final _Ctx inner = ctx.copyWith(
        style: _styled(ctx.style, css),
        align: _align(tag == 'center' ? 'center' : css.textAlign) ?? ctx.align,
      );
      for (final dom.Node child in node.nodes) {
        _visit(child, inner);
      }
      _flush();
      // Outlook spaces its own paragraphs with empty ones; everyone else
      // relies on the paragraph margin.
      if (tag == 'p' && !(node.className.contains('MsoNormal'))) {
        _gap(AppSpacing.sm);
      }
      return;
    }

    final String? href = node.attributes['href']?.trim();
    final _Ctx inner = ctx.copyWith(
      style: _inlineStyle(tag, node, css, ctx.style),
      link: tag == 'a' && SafeLinkLauncher.isAllowed(href) ? href : null,
    );
    for (final dom.Node child in node.nodes) {
      _visit(child, inner);
    }
  }

  bool _isSignature(dom.Element element) {
    final String id = element.id.toLowerCase();
    final String classes = element.className.toLowerCase();
    return id == 'signature' ||
        classes.contains('gmail_signature') ||
        classes.contains('moz-signature') ||
        element.attributes['data-smartmail'] == 'gmail_signature';
  }

  TextAlign? _align(String? value) => switch (value) {
    'center' => TextAlign.center,
    'right' => TextAlign.end,
    'justify' => TextAlign.justify,
    'left' => TextAlign.start,
    _ => null,
  };

  _Ctx _heading(String tag, MailInlineCss css, _Ctx ctx) {
    final TextTheme text = r.theme.textTheme;
    final TextStyle? style = switch (tag) {
      'h1' => text.headlineSmall,
      'h2' => text.titleLarge,
      'h3' => text.titleMedium,
      _ => text.titleSmall,
    };
    return ctx.copyWith(
      style: _styled(
        ctx.style.merge(style).copyWith(fontWeight: FontWeight.w700),
        css,
      ),
      align: _align(css.textAlign) ?? ctx.align,
    );
  }

  /// Applies the inline CSS a block or inline element may carry.
  TextStyle _styled(TextStyle style, MailInlineCss css, {double? scale}) {
    TextStyle result = style;
    if (css.bold) result = result.copyWith(fontWeight: FontWeight.w700);
    if (css.italic) result = result.copyWith(fontStyle: FontStyle.italic);
    final List<TextDecoration> decorations = <TextDecoration>[
      if (css.underline) TextDecoration.underline,
      if (css.lineThrough) TextDecoration.lineThrough,
    ];
    if (decorations.isNotEmpty) {
      result = result.copyWith(decoration: TextDecoration.combine(decorations));
    }
    final double? factor = css.fontScale ?? scale;
    if (factor != null) {
      result = result.copyWith(fontSize: r.baseSize * factor);
    }
    final Color? color = r.readable(css.color);
    if (color != null) result = result.copyWith(color: color);
    return result;
  }

  TextStyle _inlineStyle(
    String tag,
    dom.Element element,
    MailInlineCss css,
    TextStyle style,
  ) {
    final TextStyle tagged = switch (tag) {
      'b' || 'strong' => style.copyWith(fontWeight: FontWeight.w700),
      'i' ||
      'em' ||
      'cite' ||
      'var' => style.copyWith(fontStyle: FontStyle.italic),
      'u' || 'ins' => style.copyWith(decoration: TextDecoration.underline),
      's' ||
      'strike' ||
      'del' => style.copyWith(decoration: TextDecoration.lineThrough),
      'small' ||
      'sub' ||
      'sup' => style.copyWith(fontSize: (style.fontSize ?? r.baseSize) * 0.85),
      'big' => style.copyWith(fontSize: (style.fontSize ?? r.baseSize) * 1.15),
      'code' ||
      'kbd' ||
      'tt' ||
      'samp' => r.monospace.copyWith(color: style.color),
      'mark' => style.copyWith(
        backgroundColor: r.colors.accent.withValues(alpha: 0.25),
      ),
      _ => style,
    };
    return _styled(
      tagged,
      css,
      scale: tag == 'font' ? fontTagScale(element.attributes['size']) : null,
    );
  }

  // --- Pictures -------------------------------------------------------------

  void _image(dom.Element element, MailInlineCss css, _Ctx ctx) {
    final String source = element.attributes['src']?.trim() ?? '';
    final String alt = element.attributes['alt']?.trim() ?? '';
    final double? width =
        cssPixels(css['width']) ?? cssPixels(element.attributes['width']);
    final double? height =
        cssPixels(css['height']) ?? cssPixels(element.attributes['height']);
    // Tracking pixels and spacer GIFs carry nothing a reader could see.
    if ((width != null && width <= 2) || (height != null && height <= 2)) {
      return;
    }

    final String? id = mailImageContentId(source);
    final Uint8List? bytes = id == null
        ? decodeMailDataImage(source)
        : r.inlineImages[id];
    if (bytes != null) {
      final int? pixels = r.admitPicture(bytes);
      if (pixels != null) {
        _localImage(
          bytes,
          pixels: pixels,
          alt: alt,
          width: width,
          height: height,
          ctx: ctx,
        );
      } else if (alt.isNotEmpty) {
        _write(alt, ctx);
      }
      return;
    }

    final Uri? uri = Uri.tryParse(source);
    final bool remote =
        uri != null && (uri.scheme == 'https' || uri.scheme == 'http');
    if (remote) r.blockedImages++;
    final String? target =
        ctx.link ??
        (uri?.scheme == 'https' && SafeLinkLauncher.isAllowed(source)
            ? source
            : null);
    if (remote && target != null && (alt.isNotEmpty || ctx.link != null)) {
      _inline(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: _RemoteImageChip(
            label: alt.isNotEmpty ? alt : r.context.l10n.mailExternalImage,
            onTap: () => r.onOpen(target),
          ),
        ),
        ctx,
      );
      return;
    }
    if (alt.isNotEmpty) _write(alt, ctx);
  }

  void _localImage(
    Uint8List bytes, {
    required int pixels,
    required String alt,
    required double? width,
    required double? height,
    required _Ctx ctx,
  }) {
    const double maxImageWidth = 1200;
    const double maxImageHeight = 1600;
    final String? link = ctx.link;
    final double? boundedWidth = width != null && width.isFinite
        ? width.clamp(0.0, maxImageWidth)
        : null;
    final double? boundedHeight = height != null && height.isFinite
        ? height.clamp(0.0, maxImageHeight)
        : null;
    // Small pictures (icons in a signature line) flow with the text only when
    // neither declared dimension exceeds icon size; the rest stand on their own
    // line and stay bounded in both width and height.
    final bool small =
        (boundedWidth != null || boundedHeight != null) &&
        (boundedWidth == null || boundedWidth <= 64) &&
        (boundedHeight == null || boundedHeight <= 64);
    // Decoded only at the size its header declared: that size is what the
    // message's budget was charged.
    final Widget image = ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: small ? 64 : maxImageWidth,
        maxHeight: small ? 64 : maxImageHeight,
      ),
      child: Image(
        image: BoundedImage(MemoryImage(bytes), maxPixels: pixels),
        width: boundedWidth,
        height: boundedWidth == null || small ? boundedHeight : null,
        fit: BoxFit.contain,
        semanticLabel: alt.isEmpty ? null : alt,
        // The alt text any sender wrote, laid out in the picture's place.
        errorBuilder: (_, _, _) => alt.isEmpty
            ? const SizedBox.shrink()
            : Text(breakUnbrokenRuns(alt)),
      ),
    );
    if (small) {
      final Widget icon = Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
        child: image,
      );
      _inline(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: link == null
              ? icon
              : GestureDetector(onTap: () => r.onOpen(link), child: icon),
        ),
        ctx,
      );
      return;
    }
    final String label = alt.isNotEmpty ? alt : r.context.l10n.mailOpenImage;
    _block(
      Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Align(
          alignment: switch (ctx.align) {
            TextAlign.center => Alignment.center,
            TextAlign.end || TextAlign.right => AlignmentDirectional.centerEnd,
            _ => AlignmentDirectional.centerStart,
          },
          child: Semantics(
            button: true,
            label: label,
            child: GestureDetector(
              onTap: link != null
                  ? () => r.onOpen(link)
                  : () => unawaited(
                      openDocumentViewer(
                        r.context,
                        AppDocument(
                          filename: alt.isNotEmpty ? alt : 'image',
                          mediaType: sniffMailImageType(bytes) ?? 'image/png',
                          bytes: bytes,
                          sizeBytes: bytes.length,
                        ),
                      ),
                    ),
              child: image,
            ),
          ),
        ),
      ),
    );
  }

  // --- Structure ------------------------------------------------------------

  Widget _list(dom.Element element, _Ctx ctx) {
    final bool ordered = element.localName == 'ol';
    int number = int.tryParse(element.attributes['start'] ?? '') ?? 1;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xxs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (final dom.Element item in element.children)
            if (item.localName == 'li')
              _listItem(item.nodes, ordered ? '${number++}.' : '•', ctx)
            else
              ..._sub(<dom.Node>[item], ctx),
        ],
      ),
    );
  }

  Widget _listItem(List<dom.Node> nodes, String marker, _Ctx ctx) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          width: AppSpacing.xl,
          child: ExcludeSemantics(child: Text(marker, style: ctx.style)),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _sub(nodes, ctx.copyWith(align: TextAlign.start)),
          ),
        ),
      ],
    ),
  );

  Widget _quote(dom.Element element, _Ctx ctx) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
    child: DecoratedBox(
      decoration: BoxDecoration(
        border: BorderDirectional(
          start: BorderSide(color: r.colors.rule, width: AppSizes.rule),
        ),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _sub(
            element.nodes,
            ctx.copyWith(
              style: ctx.style.copyWith(color: r.colors.textSecondary),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _pre(dom.Element element) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: r.colors.surfaceVariant,
        borderRadius: BorderRadius.circular(AppRadius.badge),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Text(
          _preText(element.text),
          style: r.monospace.copyWith(color: r.colors.onSurfaceVariant),
        ),
      ),
    ),
  );

  /// Mail uses tables for two different things. Layout tables (newsletter
  /// columns, a signature with a logo beside the name) are laid out as rows
  /// of columns that fit the screen. Data tables — with header cells or a
  /// border — keep their grid and scroll sideways when wider than the screen.
  Widget _table(dom.Element table, _Ctx ctx) {
    final List<dom.Element> rows = <dom.Element>[
      for (final dom.Element child in table.children)
        if (const <String>{'thead', 'tbody', 'tfoot'}.contains(child.localName))
          ...child.children.where((dom.Element e) => e.localName == 'tr')
        else if (child.localName == 'tr')
          child,
    ];
    List<dom.Element> cellsOf(dom.Element row) => <dom.Element>[
      for (final dom.Element cell in row.children)
        if ((cell.localName == 'td' || cell.localName == 'th') &&
            !cell.attributes.containsKey('hidden') &&
            !MailInlineCss.of(cell).hidden)
          cell,
    ];
    final bool data =
        rows.any(
          (dom.Element row) =>
              cellsOf(row).any((dom.Element c) => c.localName == 'th'),
        ) ||
        (int.tryParse(table.attributes['border'] ?? '') ?? 0) > 0;
    return data
        ? _dataTable(rows, cellsOf, ctx)
        : _layoutTable(rows, cellsOf, ctx);
  }

  Widget _layoutTable(
    List<dom.Element> rows,
    List<dom.Element> Function(dom.Element) cellsOf,
    _Ctx ctx,
  ) {
    final List<Widget> children = <Widget>[];
    for (final dom.Element row in rows) {
      final List<({List<Widget> blocks, bool pictureOnly})> cells =
          <({List<Widget> blocks, bool pictureOnly})>[];
      for (final dom.Element cell in cellsOf(row)) {
        final MailInlineCss css = MailInlineCss.of(cell);
        final List<Widget> blocks = _sub(
          cell.nodes,
          ctx.copyWith(
            style: _styled(ctx.style, css),
            align: _align(css.textAlign) ?? ctx.align,
          ),
        ).where((Widget w) => w is! _Gap).toList();
        if (blocks.isEmpty) continue;
        cells.add((
          blocks: blocks,
          pictureOnly:
              cell.text.replaceAll(' ', ' ').trim().isEmpty &&
              cell.querySelector('img') != null,
        ));
      }
      if (cells.isEmpty) continue;
      if (cells.length == 1 || cells.length > 3) {
        for (final cell in cells) {
          children.addAll(cell.blocks);
        }
        continue;
      }
      children.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              for (final (int i, cell) in cells.indexed) ...<Widget>[
                if (i > 0) const SizedBox(width: AppSpacing.md),
                if (cell.pictureOnly)
                  Flexible(
                    flex: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: cell.blocks,
                    ),
                  )
                else
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: cell.blocks,
                    ),
                  ),
              ],
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  Widget _dataTable(
    List<dom.Element> rows,
    List<dom.Element> Function(dom.Element) cellsOf,
    _Ctx ctx,
  ) {
    final List<List<dom.Element>> grid = <List<dom.Element>>[
      for (final dom.Element row in rows)
        if (cellsOf(row).isNotEmpty) cellsOf(row),
    ];
    if (grid.isEmpty) return const SizedBox.shrink();
    final int columns = grid
        .map((List<dom.Element> r) => r.length)
        .reduce(math.max);
    final int cells = grid.fold(
      0,
      (int n, List<dom.Element> r) => n + r.length,
    );
    // Every row is padded to the widest. A grid that would be mostly padding
    // — one row of hundreds of cells above hundreds of rows of one — builds
    // a cell for each of hundreds of thousands of places the source never
    // filled: laid out as rows instead. So is a grid too large to lay out at
    // once: a table measures every cell of a column to size it, all in one
    // frame, and ten thousand cells froze the app for over a second.
    if (grid.length * columns > 2 * cells + 64 ||
        cells > maxMailDataTableCells) {
      return _layoutTable(rows, cellsOf, ctx);
    }
    final TextStyle cellStyle = ctx.style.copyWith(
      fontSize: r.baseSize * 0.875,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          border: TableBorder.all(
            color: r.colors.outline,
            width: AppSizes.hairline,
            borderRadius: BorderRadius.circular(AppRadius.badge),
          ),
          defaultColumnWidth: const MinColumnWidth(
            IntrinsicColumnWidth(),
            FixedColumnWidth(260),
          ),
          defaultVerticalAlignment: TableCellVerticalAlignment.top,
          children: <TableRow>[
            for (final List<dom.Element> cells in grid)
              TableRow(
                decoration: cells.every((dom.Element c) => c.localName == 'th')
                    ? BoxDecoration(color: r.colors.surfaceVariant)
                    : null,
                children: <Widget>[
                  for (int i = 0; i < columns; i++)
                    if (i < cells.length)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm,
                          vertical: AppSpacing.xs,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: _sub(
                            cells[i].nodes,
                            ctx.copyWith(
                              style: cells[i].localName == 'th'
                                  ? cellStyle.copyWith(
                                      fontWeight: FontWeight.w700,
                                    )
                                  : cellStyle,
                            ),
                          ).where((Widget w) => w is! _Gap).toList(),
                        ),
                      )
                    else
                      const SizedBox.shrink(),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Vertical space between blocks; collapsed where two would meet.
class _Gap extends StatelessWidget {
  const _Gap(this.height);

  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(height: height);
}

/// A picture hosted elsewhere: named, not loaded, opened in the browser
/// only on purpose.
class _RemoteImageChip extends StatelessWidget {
  const _RemoteImageChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme text = Theme.of(context).textTheme;
    final BorderRadius radius = BorderRadius.circular(AppRadius.badge);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(
                color: colors.outline,
                width: AppSizes.hairline,
              ),
              borderRadius: radius,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    AppIcons.image_outlined,
                    size: AppSizes.iconSmall,
                    color: colors.textSecondary,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Icon(
                    AppIcons.open_in_new,
                    size: AppSizes.iconSmall - AppSpacing.xs,
                    color: colors.textSecondary,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
