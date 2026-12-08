// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import "package:campus_koethen/core/theme/app_icons.dart";

import '../../../core/text/unbroken_runs.dart';
import '../../../core/documents/app_document.dart';
import '../../../core/documents/document_viewer_screen.dart';
import '../../../core/links/safe_link_launcher.dart';
import '../../../core/locale/formatters.dart';
import '../../../core/theme/app_dimensions.dart';
import '../../../core/theme/app_metrics.dart';
import '../../../core/widgets/status_banner.dart';
import '../../../core/widgets/state_views.dart';
import '../../../l10n/l10n.dart';
import '../application/moodle_course_detail.dart';
import '../application/moodle_providers.dart';
import '../domain/moodle_announcement.dart';
import '../domain/moodle_assignment.dart';
import '../domain/moodle_content.dart';
import '../domain/moodle_downloader.dart';
import '../domain/moodle_course.dart';
import '../domain/moodle_forum.dart';
import '../domain/moodle_course_search.dart';
import '../domain/moodle_repository.dart';
import 'moodle_messages.dart';
import 'moodle_course_refresh_controller.dart';
import 'moodle_rich_text.dart';
import '../../../core/widgets/screen_scaffold.dart';

/// A course detail page with three tabs: contents (sections/modules/files),
/// assignments (with submission status) and announcements — all read-only.
class MoodleCourseScreen extends ConsumerStatefulWidget {
  const MoodleCourseScreen({required this.courseId, super.key});

  final int courseId;

  @override
  ConsumerState<MoodleCourseScreen> createState() => _MoodleCourseScreenState();
}

class _MoodleCourseScreenState extends ConsumerState<MoodleCourseScreen> {
  late final MoodleCourseRefreshController _refreshState;

  @override
  void initState() {
    super.initState();
    _refreshState = MoodleCourseRefreshController()
      ..addListener(_onRefreshChanged);
  }

  @override
  void dispose() {
    _refreshState
      ..removeListener(_onRefreshChanged)
      ..dispose();
    super.dispose();
  }

  void _onRefreshChanged() {
    if (mounted) setState(() {});
  }

  /// Runs a manual refresh and actually reports what happened.
  ///
  /// The old call site dropped the future on the floor: no spinner, the button
  /// stayed live, and a refresh that threw — offline, or an expired token —
  /// left the screen showing the same stale bundle with an unhandled async
  /// error behind it. Nothing on screen moved at all.
  Future<void> _refresh() async {
    await _refreshState.run(
      () => refreshMoodleCourseDetail(ref, widget.courseId),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final String locale = Localizations.localeOf(context).languageCode;
    final int courseId = widget.courseId;
    final AsyncValue<MoodleCourseDetail> detail = ref.watch(
      moodleCourseDetailProvider(courseId),
    );

    return DefaultTabController(
      length: 3,
      child: ScreenScaffold(
        title: switch (detail.value?.course) {
          final MoodleCourse c => moodleCourseName(l10n, c.id, c.fullName),
          null => l10n.moodleTitle,
        },
        actions: <Widget>[
          IconButton(
            tooltip: l10n.moodleRefresh,
            onPressed: _refreshState.refreshing ? null : _refresh,
            icon: _refreshState.refreshing
                ? Semantics(
                    liveRegion: true,
                    label: l10n.moodleRefreshing,
                    child: const SizedBox(
                      height: AppSizes.icon,
                      width: AppSizes.icon,
                      child: Padding(
                        padding: EdgeInsets.all(AppSpacing.xs),
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  )
                : const Icon(AppIcons.refresh),
          ),
        ],
        // Scrollable, so all three labels stay whole. Three equal thirds of a
        // 320 px phone cannot hold "Ankündigungen" at a large text size, and an
        // abbreviation nobody can decode is worse than a swipe.
        controls: TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          // Each tab pads its label by 16 dp; this puts the first label on
          // the screen's 24 dp measure, under the rule's start.
          padding: EdgeInsetsDirectional.only(
            start: context.metrics.screenPadding - AppSpacing.lg,
          ),
          tabs: <Widget>[
            Tab(text: l10n.moodleTabContents),
            Tab(text: l10n.moodleTabAssignments),
            Tab(text: l10n.moodleTabAnnouncements),
          ],
        ),
        body: detail.when(
          loading: () => const LoadingView(),
          error: (Object error, _) => EmptyView(
            icon: AppIcons.error_outline,
            message: moodleFailureMessage(l10n, error),
            action: FilledButton.icon(
              onPressed: _refreshState.refreshing ? null : _refresh,
              icon: const Icon(AppIcons.refresh),
              label: Text(l10n.moodleRefresh),
            ),
          ),
          data: (MoodleCourseDetail d) => Column(
            children: <Widget>[
              // The overview says how old its data is; this page did not,
              // although it is the page carrying submission states and
              // deadlines — where a stale reading actually costs something.
              if (d.fetchedAt != null)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    context.metrics.screenPadding,
                    AppSpacing.sm,
                    context.metrics.screenPadding,
                    0,
                  ),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      l10n.moodleLastUpdated(
                        AppDateFormats.dateTime(d.fetchedAt!, locale),
                      ),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ),
              // A failed refresh over a bundle that is still good must be
              // visible: submission states here carry deadlines, and content
              // weeks old looks exactly like content from a minute ago.
              if (_refreshState.error != null)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    context.metrics.screenPadding,
                    AppSpacing.sm,
                    context.metrics.screenPadding,
                    0,
                  ),
                  child: StatusBanner(
                    tone: StatusTone.warning,
                    icon: AppIcons.sync_problem,
                    title: l10n.moodleRefreshFailed,
                    message: moodleFailureMessage(l10n, _refreshState.error),
                    action: TextButton(
                      onPressed: _refreshState.refreshing ? null : _refresh,
                      child: Text(l10n.moodleRefresh),
                    ),
                  ),
                ),
              Expanded(
                child: TabBarView(
                  children: <Widget>[
                    _ContentsTab(detail: d),
                    _AssignmentsTab(detail: d, locale: locale),
                    _AnnouncementsTab(detail: d, locale: locale),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ContentsTab extends StatefulWidget {
  const _ContentsTab({required this.detail});

  final MoodleCourseDetail detail;

  @override
  State<_ContentsTab> createState() => _ContentsTabState();
}

class _ContentsTabState extends State<_ContentsTab> {
  String _query = '';

  bool _matches(MoodleSection section, String query) {
    bool contains(String value) => normaliseMoodleTerm(value).contains(query);
    return contains(section.name) ||
        contains(section.summary) ||
        section.modules.any(
          (MoodleModule module) =>
              contains(module.name) ||
              contains(module.description) ||
              module.files.any((MoodleFile file) => contains(file.fileName)),
        );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final List<MoodleSection> sections = widget.detail.sections
        .where((MoodleSection s) => s.visible)
        .toList();
    final List<MoodleSection> nonEmptySections = <MoodleSection>[
      for (final MoodleSection section in sections)
        if (section.modules.isNotEmpty || section.summary.isNotEmpty) section,
    ];
    if (nonEmptySections.isEmpty) {
      return _EmptyTab(message: l10n.moodleNoSections);
    }
    final String query = normaliseMoodleTerm(_query.trim());
    final List<MoodleSection> filtered = query.isEmpty
        ? nonEmptySections
        : nonEmptySections
              .where((section) => _matches(section, query))
              .toList();
    return Column(
      children: <Widget>[
        Padding(
          padding: EdgeInsets.all(context.metrics.screenPadding),
          child: TextField(
            onChanged: (String value) => setState(() => _query = value),
            decoration: InputDecoration(
              labelText: l10n.moodleSearchContents,
              prefixIcon: const Icon(AppIcons.search),
            ),
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? _EmptyTab(message: l10n.moodleSearchContentsEmpty)
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  itemCount: filtered.length,
                  itemBuilder: (BuildContext ctx, int index) => _SectionPanel(
                    key: ObjectKey(filtered[index]),
                    section: filtered[index],
                    courseId: widget.detail.course.id,
                    assignments: widget.detail.assignments,
                  ),
                ),
        ),
      ],
    );
  }
}

class _SectionPanel extends StatelessWidget {
  const _SectionPanel({
    required this.section,
    required this.courseId,
    this.assignments = const <MoodleAssignment>[],
    super.key,
  });

  final MoodleSection section;
  final int courseId;
  final List<MoodleAssignment> assignments;

  @override
  Widget build(BuildContext context) {
    return ExpansionTile(
      initiallyExpanded: true,
      title: Text(switch ((section.name, section.number)) {
        ('', 0) => context.l10n.moodleSectionGeneral,
        ('', final int number) => context.l10n.moodleSectionNumbered(number),
        ('', null) => '—',
        (final String name, _) => name,
      }, style: Theme.of(context).textTheme.titleMedium),
      children: <Widget>[
        if (section.summary.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(
              context.metrics.screenPadding,
              0,
              context.metrics.screenPadding,
              AppSpacing.sm,
            ),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: MoodleRichText(
                htmlSource: section.summaryHtml,
                fallback: section.summary,
              ),
            ),
          ),
        for (final MoodleModule module in section.modules)
          _ModuleTile(
            module: module,
            courseId: courseId,
            assignments: assignments,
          ),
      ],
    );
  }
}

final _pageContentProvider = FutureProvider.autoDispose
    .family<MoodlePageContent, ({int courseId, int moduleId, int instanceId})>((
      ref,
      key,
    ) {
      ref.watch(moodleSessionGenerationProvider);
      return ref
          .read(moodleRepositoryProvider)
          .loadPage(
            courseId: key.courseId,
            moduleId: key.moduleId,
            instanceId: key.instanceId,
          );
    });

class _MoodlePageScreen extends ConsumerWidget {
  const _MoodlePageScreen({required this.courseId, required this.module});

  final int courseId;
  final MoodleModule module;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final key = (
      courseId: courseId,
      moduleId: module.id,
      instanceId: module.instanceId!,
    );
    final page = ref.watch(_pageContentProvider(key));
    final Uri? webLink = ref
        .read(moodleProfileProvider)
        .moduleWebUri(modName: 'page', cmid: module.id);
    return ScreenScaffold(
      title: module.name,
      body: ListView(
        padding: EdgeInsets.all(context.metrics.screenPadding),
        children: <Widget>[
          Text(l10n.moodlePageNotice),
          const SizedBox(height: AppSpacing.md),
          page.when(
            skipLoadingOnRefresh: false,
            skipLoadingOnReload: false,
            loading: () => Semantics(
              liveRegion: true,
              label: l10n.commonLoadingSemanticLabel,
              child: const Center(child: CircularProgressIndicator()),
            ),
            error: (Object error, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(moodleFailureMessage(l10n, error)),
                TextButton.icon(
                  onPressed: () => ref.invalidate(_pageContentProvider(key)),
                  icon: const Icon(AppIcons.refresh),
                  label: Text(l10n.moodleRefresh),
                ),
              ],
            ),
            data: (MoodlePageContent content) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (content.isOffline) ...<Widget>[
                  Text(
                    l10n.moodlePageOffline(
                      AppDateFormats.dateTime(
                        content.fetchedAt,
                        Localizations.localeOf(context).languageCode,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => ref.invalidate(_pageContentProvider(key)),
                    icon: const Icon(AppIcons.refresh),
                    label: Text(l10n.moodleRefresh),
                  ),
                ],
                MoodleRichText(htmlSource: content.html, fallback: ''),
              ],
            ),
          ),
          if (webLink != null) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            TextButton.icon(
              onPressed: () => _openExternal(context, ref, webLink.toString()),
              icon: const Icon(AppIcons.open_in_new),
              label: Text(l10n.moodleOpenInBrowser),
            ),
          ],
        ],
      ),
    );
  }
}

final _bookChapterProvider = FutureProvider.autoDispose
    .family<
      MoodlePageContent,
      ({int courseId, int moduleId, MoodleFile chapter})
    >((ref, key) {
      ref.watch(moodleSessionGenerationProvider);
      return ref
          .read(moodleRepositoryProvider)
          .loadBookChapter(
            courseId: key.courseId,
            moduleId: key.moduleId,
            chapter: key.chapter,
          );
    });

class _MoodleBookScreen extends ConsumerWidget {
  const _MoodleBookScreen({required this.courseId, required this.module});
  final int courseId;
  final MoodleModule module;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final link = ref
        .read(moodleProfileProvider)
        .moduleWebUri(modName: 'book', cmid: module.id);
    final chapters = module.files
        .where(
          (file) => file.bookChapterId != null && file.bookChapterTitle != null,
        )
        .toList();
    return ScreenScaffold(
      title: module.name,
      body: ListView(
        padding: EdgeInsets.all(context.metrics.screenPadding),
        children: [
          Text(context.l10n.moodleBookNotice),
          for (final chapter in chapters)
            ListTile(
              title: Text(chapter.bookChapterTitle!),
              trailing: const Icon(AppIcons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => _MoodleBookChapterScreen(
                    courseId: courseId,
                    module: module,
                    chapter: chapter,
                  ),
                ),
              ),
            ),
          if (link != null)
            TextButton.icon(
              onPressed: () => _openExternal(context, ref, link.toString()),
              icon: const Icon(AppIcons.open_in_new),
              label: Text(context.l10n.moodleOpenInBrowser),
            ),
        ],
      ),
    );
  }
}

class _MoodleBookChapterScreen extends ConsumerWidget {
  const _MoodleBookChapterScreen({
    required this.courseId,
    required this.module,
    required this.chapter,
  });
  final int courseId;
  final MoodleModule module;
  final MoodleFile chapter;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final key = (courseId: courseId, moduleId: module.id, chapter: chapter);
    final content = ref.watch(_bookChapterProvider(key));
    final link = ref
        .read(moodleProfileProvider)
        .moduleWebUri(modName: 'book', cmid: module.id);
    return ScreenScaffold(
      title: chapter.bookChapterTitle!,
      body: ListView(
        padding: EdgeInsets.all(context.metrics.screenPadding),
        children: [
          Text(l10n.moodleBookNotice),
          content.when(
            skipLoadingOnRefresh: false,
            skipLoadingOnReload: false,
            loading: () => Semantics(
              liveRegion: true,
              label: l10n.commonLoadingSemanticLabel,
              child: const Center(child: CircularProgressIndicator()),
            ),
            error: (error, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(moodleFailureMessage(l10n, error)),
                TextButton.icon(
                  onPressed: () => ref.invalidate(_bookChapterProvider(key)),
                  icon: const Icon(AppIcons.refresh),
                  label: Text(l10n.moodleRefresh),
                ),
              ],
            ),
            data: (page) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (page.isOffline) ...[
                  Text(
                    l10n.moodlePageOffline(
                      AppDateFormats.dateTime(
                        page.fetchedAt,
                        Localizations.localeOf(context).languageCode,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => ref.invalidate(_bookChapterProvider(key)),
                    icon: const Icon(AppIcons.refresh),
                    label: Text(l10n.moodleRefresh),
                  ),
                ],
                MoodleRichText(
                  htmlSource: page.html,
                  fallback: '',
                  fileBaseUri: Uri.tryParse(chapter.fileUrl),
                ),
              ],
            ),
          ),
          if (link != null)
            TextButton.icon(
              onPressed: () => _openExternal(context, ref, link.toString()),
              icon: const Icon(AppIcons.open_in_new),
              label: Text(l10n.moodleOpenInBrowser),
            ),
        ],
      ),
    );
  }
}

final _forumDiscussionsProvider = FutureProvider.autoDispose
    .family<
      MoodleForumSnapshot<MoodleForumDiscussion>,
      ({int forumId, int page})
    >((ref, key) {
      ref.watch(moodleSessionGenerationProvider);
      return ref
          .read(moodleRepositoryProvider)
          .loadForumDiscussions(forumId: key.forumId, page: key.page);
    });

final _forumPostsProvider = FutureProvider.autoDispose
    .family<
      MoodleForumSnapshot<MoodleForumPost>,
      ({int courseId, int forumId, int discussionId})
    >((ref, key) {
      ref.watch(moodleSessionGenerationProvider);
      return ref
          .read(moodleRepositoryProvider)
          .loadForumPosts(
            courseId: key.courseId,
            forumId: key.forumId,
            discussionId: key.discussionId,
          );
    });

class _MoodleForumScreen extends ConsumerStatefulWidget {
  const _MoodleForumScreen({required this.courseId, required this.module});
  final int courseId;
  final MoodleModule module;
  @override
  ConsumerState<_MoodleForumScreen> createState() => _MoodleForumScreenState();
}

class _MoodleForumScreenState extends ConsumerState<_MoodleForumScreen> {
  int page = 0;
  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final key = (forumId: widget.module.instanceId!, page: page);
    final discussions = ref.watch(_forumDiscussionsProvider(key));
    final link = ref
        .read(moodleProfileProvider)
        .moduleWebUri(modName: 'forum', cmid: widget.module.id);
    return ScreenScaffold(
      title: widget.module.name,
      body: ListView(
        padding: EdgeInsets.all(context.metrics.screenPadding),
        children: [
          Text(l10n.moodleForumNotice),
          discussions.when(
            skipLoadingOnRefresh: false,
            skipLoadingOnReload: false,
            loading: () => Semantics(
              liveRegion: true,
              label: l10n.commonLoadingSemanticLabel,
              child: const Center(child: CircularProgressIndicator()),
            ),
            error: (error, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(moodleFailureMessage(l10n, error)),
                TextButton.icon(
                  onPressed: () =>
                      ref.invalidate(_forumDiscussionsProvider(key)),
                  icon: const Icon(AppIcons.refresh),
                  label: Text(l10n.moodleRefresh),
                ),
              ],
            ),
            data: (snapshot) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (snapshot.isOffline) ...[
                  Text(
                    l10n.moodlePageOffline(
                      AppDateFormats.dateTime(
                        snapshot.fetchedAt,
                        Localizations.localeOf(context).languageCode,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () =>
                        ref.invalidate(_forumDiscussionsProvider(key)),
                    icon: const Icon(AppIcons.refresh),
                    label: Text(l10n.moodleRefresh),
                  ),
                ],
                if (snapshot.items.isEmpty) Text(l10n.moodleForumEmpty),
                for (final discussion in snapshot.items)
                  ListTile(
                    title: Text(discussion.title),
                    subtitle: Text(
                      '${l10n.moodleForumReplies}: ${discussion.replyCount}',
                    ),
                    trailing: const Icon(AppIcons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => _MoodleForumPostsScreen(
                          courseId: widget.courseId,
                          module: widget.module,
                          discussion: discussion,
                        ),
                      ),
                    ),
                  ),
                Wrap(
                  spacing: AppSpacing.md,
                  children: [
                    if (page > 0)
                      TextButton(
                        onPressed: () => setState(() => page--),
                        child: Text(l10n.moodleForumPrevious),
                      ),
                    if (snapshot.items.length == 25)
                      TextButton(
                        onPressed: () => setState(() => page++),
                        child: Text(l10n.moodleForumNext),
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (link != null)
            TextButton.icon(
              onPressed: () => _openExternal(context, ref, link.toString()),
              icon: const Icon(AppIcons.open_in_new),
              label: Text(l10n.moodleOpenInBrowser),
            ),
        ],
      ),
    );
  }
}

class _MoodleForumPostsScreen extends ConsumerWidget {
  const _MoodleForumPostsScreen({
    required this.courseId,
    required this.module,
    required this.discussion,
  });
  final int courseId;
  final MoodleModule module;
  final MoodleForumDiscussion discussion;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final key = (
      courseId: courseId,
      forumId: module.instanceId!,
      discussionId: discussion.id,
    );
    final posts = ref.watch(_forumPostsProvider(key));
    final link = ref
        .read(moodleProfileProvider)
        .moduleWebUri(modName: 'forum', cmid: module.id);
    return ScreenScaffold(
      title: discussion.title,
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(context.metrics.screenPadding),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.moodleForumNotice),
                  if (link != null)
                    TextButton.icon(
                      onPressed: () =>
                          _openExternal(context, ref, link.toString()),
                      icon: const Icon(AppIcons.open_in_new),
                      label: Text(l10n.moodleOpenInBrowser),
                    ),
                ],
              ),
            ),
          ),
          posts.when<Widget>(
            skipLoadingOnRefresh: false,
            skipLoadingOnReload: false,
            loading: () => SliverToBoxAdapter(
              child: Semantics(
                liveRegion: true,
                label: l10n.commonLoadingSemanticLabel,
                child: const Center(child: CircularProgressIndicator()),
              ),
            ),
            error: (error, _) => SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(moodleFailureMessage(l10n, error)),
                  TextButton.icon(
                    onPressed: () => ref.invalidate(_forumPostsProvider(key)),
                    icon: const Icon(AppIcons.refresh),
                    label: Text(l10n.moodleRefresh),
                  ),
                ],
              ),
            ),
            data: (snapshot) {
              final thread = buildForumThread(snapshot.items);
              if (thread.isEmpty) {
                return SliverToBoxAdapter(child: Text(l10n.moodleForumEmpty));
              }
              return SliverPadding(
                padding: EdgeInsets.symmetric(
                  horizontal: context.metrics.screenPadding,
                ),
                sliver: SliverList.builder(
                  itemCount: thread.length + (snapshot.isOffline ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (snapshot.isOffline && index == 0) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.moodlePageOffline(
                              AppDateFormats.dateTime(
                                snapshot.fetchedAt,
                                Localizations.localeOf(context).languageCode,
                              ),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () =>
                                ref.invalidate(_forumPostsProvider(key)),
                            icon: const Icon(AppIcons.refresh),
                            label: Text(l10n.moodleRefresh),
                          ),
                        ],
                      );
                    }
                    final entry = thread[index - (snapshot.isOffline ? 1 : 0)];
                    final post = entry.post;
                    return Padding(
                      padding: EdgeInsetsDirectional.only(
                        start: (entry.depth.clamp(0, 3) * 12).toDouble(),
                      ),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (entry.depth > 0) Text(l10n.moodleForumReply),
                              Text(
                                post.subject,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              if (post.author != null &&
                                  post.author!.isNotEmpty)
                                Text(post.author!),
                              if (post.created != null)
                                Text(
                                  AppDateFormats.dateTime(
                                    post.created!,
                                    Localizations.localeOf(context)
                                        .languageCode,
                                  ),
                                ),
                              MoodleRichText(
                                htmlSource: post.html,
                                fallback: '',
                              ),
                              for (final file in post.attachments)
                                _FileTile(file: file, cacheForOffline: true),
                              if (!snapshot.isOffline && post.canReply)
                                TextButton.icon(
                                  onPressed: () async {
                                    final outcome =
                                        await showDialog<_ReplyOutcome>(
                                          context: context,
                                          barrierDismissible: false,
                                          builder: (_) => _ForumReplyDialog(
                                            post: post,
                                            discussionId: discussion.id,
                                          ),
                                        );
                                    // A send that ended unclear may still have
                                    // reached Moodle: reload either way, so the
                                    // reader sees it instead of writing it
                                    // again.
                                    if (outcome != _ReplyOutcome.cancelled &&
                                        context.mounted) {
                                      ref.invalidate(_forumPostsProvider(key));
                                    }
                                    if (outcome == _ReplyOutcome.sent &&
                                        context.mounted) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        SnackBar(
                                          content: Text(l10n.moodleForumSent),
                                        ),
                                      );
                                    }
                                  },
                                  icon: const Icon(AppIcons.reply),
                                  label: Text(l10n.moodleForumCompose),
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// How the reply dialog ended. [uncertain] means a send failed without a
/// definite answer, so the post may exist on Moodle already.
enum _ReplyOutcome { cancelled, sent, uncertain }

class _ForumReplyDialog extends ConsumerStatefulWidget {
  const _ForumReplyDialog({required this.post, required this.discussionId});
  final MoodleForumPost post;
  final int discussionId;

  @override
  ConsumerState<_ForumReplyDialog> createState() => _ForumReplyDialogState();
}

class _ForumReplyDialogState extends ConsumerState<_ForumReplyDialog> {
  late final TextEditingController subject;
  final message = TextEditingController();
  bool sending = false;
  bool uncertain = false;

  @override
  void initState() {
    super.initState();
    subject = TextEditingController(text: widget.post.subject);
    subject.addListener(_changed);
    message.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    subject.dispose();
    message.dispose();
    super.dispose();
  }

  Future<void> send() async {
    setState(() => sending = true);
    try {
      await ref
          .read(moodleRepositoryProvider)
          .replyToForumPost(
            postId: widget.post.id,
            discussionId: widget.discussionId,
            subject: subject.text,
            message: message.text,
          );
      if (mounted) Navigator.of(context).pop(_ReplyOutcome.sent);
    } catch (_) {
      if (mounted) {
        setState(() {
          sending = false;
          uncertain = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return PopScope(
      canPop: !sending,
      child: AlertDialog(
        title: Text(l10n.moodleForumCompose),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: subject,
                enabled: !sending,
                maxLength: 255,
                decoration: InputDecoration(labelText: l10n.moodleForumSubject),
              ),
              const SizedBox(height: AppSpacing.fieldGap),
              TextField(
                controller: message,
                enabled: !sending,
                maxLines: 6,
                maxLength: 50000,
                decoration: InputDecoration(labelText: l10n.moodleForumMessage),
              ),
              if (uncertain) ...<Widget>[
                const SizedBox(height: AppSpacing.md),
                Text(l10n.moodleForumSendUncertain),
              ],
              if (sending) ...<Widget>[
                const SizedBox(height: AppSpacing.md),
                const CircularProgressIndicator(),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: sending
                ? null
                : () => Navigator.of(context).pop(
                    uncertain
                        ? _ReplyOutcome.uncertain
                        : _ReplyOutcome.cancelled,
                  ),
            child: Text(l10n.actionClose),
          ),
          FilledButton(
            onPressed:
                sending ||
                    uncertain ||
                    subject.text.trim().isEmpty ||
                    message.text.trim().isEmpty
                ? null
                : send,
            child: Text(l10n.moodleForumSend),
          ),
        ],
      ),
    );
  }
}

class _ModuleTile extends ConsumerWidget {
  const _ModuleTile({
    required this.module,
    required this.courseId,
    this.assignments = const <MoodleAssignment>[],
  });

  final MoodleModule module;
  final int courseId;
  final List<MoodleAssignment> assignments;

  /// The loaded task behind an `assign` module: Moodle's course contents carry
  /// no files or description for it, the assignment list does.
  MoodleAssignment? get _assignment {
    if (module.type != MoodleModuleType.assign) return null;
    for (final MoodleAssignment assignment in assignments) {
      if (assignment.id == module.instanceId ||
          (assignment.cmid != null && assignment.cmid == module.id)) {
        return assignment;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final TextTheme text = Theme.of(context).textTheme;

    if (!module.visible) {
      return ListTile(
        leading: const Icon(AppIcons.lock_outline),
        title: Text(module.name),
        subtitle: Text(
          module.availabilityInfo ?? l10n.moodleHiddenModule,
          style: text.bodySmall,
        ),
        enabled: false,
      );
    }

    final MoodleAssignment? assignment = _assignment;
    if (assignment != null) {
      return ListTile(
        leading: Icon(_iconFor(module.type)),
        title: Text(module.name),
        subtitle: Text(
          assignment.dueDate == null
              ? l10n.moodleAssignmentNoDue
              : l10n.moodleAssignmentDue(
                  AppDateFormats.dateTime(
                    assignment.dueDate!,
                    Localizations.localeOf(context).languageCode,
                  ),
                ),
          style: text.bodySmall,
        ),
        trailing: const Icon(AppIcons.chevron_right),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => _MoodleAssignmentScreen(
              assignment: assignment,
              moduleId: module.id,
            ),
          ),
        ),
      );
    }

    if (module.type == MoodleModuleType.book &&
        module.id > 0 &&
        courseId > 0 &&
        module.files.any(
          (file) => file.bookChapterId != null && file.bookChapterTitle != null,
        )) {
      return ListTile(
        leading: Icon(_iconFor(module.type)),
        title: Text(module.name),
        subtitle: module.description.isEmpty
            ? null
            : Text(breakUnbrokenRuns(module.description)),
        trailing: const Icon(AppIcons.chevron_right),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                _MoodleBookScreen(courseId: courseId, module: module),
          ),
        ),
      );
    }

    if (module.type == MoodleModuleType.forum &&
        module.instanceId != null &&
        module.instanceId! > 0 &&
        module.id > 0 &&
        courseId > 0) {
      return ListTile(
        leading: Icon(_iconFor(module.type)),
        title: Text(module.name),
        subtitle: module.description.isEmpty
            ? null
            : Text(breakUnbrokenRuns(module.description)),
        trailing: const Icon(AppIcons.chevron_right),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                _MoodleForumScreen(courseId: courseId, module: module),
          ),
        ),
      );
    }

    if (module.type == MoodleModuleType.page &&
        module.instanceId != null &&
        module.instanceId! > 0 &&
        module.id > 0 &&
        courseId > 0) {
      return ListTile(
        leading: Icon(_iconFor(module.type)),
        title: Text(module.name),
        subtitle: module.description.isEmpty
            ? null
            : Text(breakUnbrokenRuns(module.description)),
        trailing: const Icon(AppIcons.chevron_right),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                _MoodlePageScreen(courseId: courseId, module: module),
          ),
        ),
      );
    }

    // A file-bearing module: one tile per file. Unknown book exports fall back
    // to Moodle Web instead of presenting opaque chapter files as downloads.
    if (module.files.isNotEmpty && module.type != MoodleModuleType.book) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (module.description.isNotEmpty ||
              module.type == MoodleModuleType.folder)
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: context.metrics.screenPadding,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(module.name, style: text.titleSmall),
                  if (module.description.isNotEmpty)
                    MoodleRichText(
                      htmlSource: module.descriptionHtml,
                      fallback: module.description,
                    ),
                ],
              ),
            ),
          for (final MoodleFile file in module.files) _FileTile(file: file),
        ],
      );
    }

    // An external link module: opened WITHOUT any token.
    if (module.type == MoodleModuleType.url && module.url != null) {
      return ListTile(
        leading: const Icon(AppIcons.link_outlined),
        title: Text(module.name),
        subtitle: Text(l10n.moodleExternalLinkNotice, style: text.bodySmall),
        trailing: const Icon(AppIcons.open_in_new),
        onTap: () => _openExternal(context, ref, module.url!),
      );
    }

    // A label is text placed on the course page itself; there is nothing
    // further to open.
    if (module.type == MoodleModuleType.label) {
      return ListTile(
        leading: Icon(_iconFor(module.type)),
        title: Text(module.name),
        subtitle: module.description.isEmpty
            ? null
            : MoodleRichText(
                htmlSource: module.descriptionHtml,
                fallback: module.description,
              ),
      );
    }

    // Any other activity (quiz, forum, page, …) the app does not render. It
    // says so and opens the activity's own page in Moodle Web — a token-free
    // link to exactly moodle.hs-anhalt.de, through the safe launcher.
    final Uri? webLink = ref
        .read(moodleProfileProvider)
        .moduleWebUri(modName: module.rawType, cmid: module.id);
    return ListTile(
      leading: Icon(_iconFor(module.type)),
      title: Text(module.name),
      subtitle: Text(
        <String>[
          if (module.description.isNotEmpty) module.description,
          l10n.moodleModuleUnsupported,
        ].join('\n'),
        style: text.bodySmall,
      ),
      trailing: webLink == null
          ? null
          : Tooltip(
              message: l10n.moodleOpenInBrowser,
              child: const Icon(AppIcons.open_in_new),
            ),
      onTap: webLink == null
          ? null
          : () => _openExternal(context, ref, webLink.toString()),
    );
  }

  static IconData _iconFor(MoodleModuleType type) => switch (type) {
    MoodleModuleType.forum => AppIcons.forum_outlined,
    MoodleModuleType.quiz => AppIcons.quiz_outlined,
    MoodleModuleType.assign => AppIcons.assignment_outlined,
    MoodleModuleType.folder => AppIcons.folder_outlined,
    MoodleModuleType.page => AppIcons.article_outlined,
    MoodleModuleType.book => AppIcons.book_outlined,
    MoodleModuleType.label => AppIcons.label_outline,
    _ => AppIcons.circle_outlined,
  };
}

/// Hands [url] to the safe launcher — never with a token — and says so when
/// the OS could not open it.
Future<void> _openExternal(
  BuildContext context,
  WidgetRef ref,
  String url,
) async {
  final AppLocalizations l10n = context.l10n;
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  final LinkLaunchResult result = await ref
      .read(linkLauncherProvider)
      .open(url);
  if (result != LinkLaunchResult.opened) {
    messenger.showSnackBar(SnackBar(content: Text(l10n.moodleOpenLinkFailed)));
  }
}

/// A single downloadable file. Downloads on tap (never preloaded); a cancel is
/// fired if the tile leaves the tree mid-download so no partial data is kept.
class _FileTile extends ConsumerStatefulWidget {
  const _FileTile({required this.file, this.cacheForOffline = false});

  final MoodleFile file;
  final bool cacheForOffline;

  @override
  ConsumerState<_FileTile> createState() => _FileTileState();
}

class _FileTileState extends ConsumerState<_FileTile> {
  bool _downloading = false;

  /// Fraction complete, or null while the server withholds a content length.
  double? _progress;

  MoodleDownloadCancelHandle? _cancel;

  @override
  void dispose() {
    _cancel?.cancel();
    super.dispose();
  }

  void _cancelDownload() => _cancel?.cancel();

  Future<void> _open() async {
    if (_downloading) return;
    final AppLocalizations l10n = context.l10n;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final MoodleRepository repo = ref.read(moodleRepositoryProvider);

    final MoodleDownloadCancelHandle cancel = MoodleDownloadCancelHandle();
    setState(() {
      _downloading = true;
      _progress = null;
      _cancel = cancel;
    });
    try {
      void progress(double? value) {
        // The downloader reported progress all along; the tile simply never
        // asked for it, so a 25 MB file spun an indeterminate dot for minutes.
        if (mounted && !cancel.token.isCancelled) {
          setState(() => _progress = value);
        }
      }

      final AppDocument doc;
      if (widget.cacheForOffline) {
        final cached = await repo.loadForumAttachment(
          widget.file,
          onProgress: progress,
          cancel: cancel.token,
        );
        doc = cached.document;
        if (cached.isOffline && mounted && !cancel.token.isCancelled) {
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                l10n.moodlePageOffline(
                  AppDateFormats.dateTime(
                    cached.fetchedAt,
                    Localizations.localeOf(context).languageCode,
                  ),
                ),
              ),
            ),
          );
        }
      } else {
        doc = await repo.downloadFile(
          widget.file,
          onProgress: progress,
          cancel: cancel.token,
        );
      }
      if (!mounted || cancel.token.isCancelled) return;
      unawaited(openDocumentViewer(context, doc));
    } on MoodleDownloadCancelled {
      // A deliberate stop is not a failure: no error message for it.
    } catch (error) {
      // Whatever the transport reports after a cancel is the cancel's doing.
      if (!mounted || cancel.token.isCancelled) return;
      messenger.showSnackBar(
        SnackBar(content: Text(moodleFailureMessage(l10n, error))),
      );
    } finally {
      if (mounted) {
        setState(() {
          _downloading = false;
          _progress = null;
          _cancel = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final TextTheme text = Theme.of(context).textTheme;
    final int? size = widget.file.fileSize;
    final String subtitle = <String>[
      if (widget.file.mimeType != null) widget.file.mimeType!,
      if (size != null)
        humanFileSize(
          size,
          locale: Localizations.localeOf(context).languageCode,
        ),
    ].join(' · ');

    final double? progress = _progress;
    final String status = !_downloading
        ? subtitle
        : progress == null
        ? l10n.moodleFileDownloading
        : l10n.moodleDownloadProgress('${(progress * 100).round()}');

    return ListTile(
      leading: _downloading
          ? SizedBox(
              height: AppSizes.icon,
              width: AppSizes.icon,
              child: CircularProgressIndicator(strokeWidth: 2, value: progress),
            )
          // Decorative: the tile's own title and subtitle already say what
          // this row is and what state it is in.
          : const ExcludeSemantics(
              child: Icon(AppIcons.insert_drive_file_outlined),
            ),
      title: Text(widget.file.fileName),
      // A live region, because the only thing that changed while a download
      // ran was this line — silently, as far as a screen reader was concerned.
      subtitle: Semantics(
        liveRegion: _downloading,
        child: Text(status, style: text.bodySmall),
      ),
      // Leaving the screen already cancels; an explicit stop means a download
      // can be abandoned without abandoning the course page with it.
      trailing: _downloading
          ? IconButton(
              onPressed: _cancelDownload,
              tooltip: l10n.moodleDownloadCancel,
              icon: const Icon(AppIcons.close),
            )
          : const ExcludeSemantics(child: Icon(AppIcons.download_outlined)),
      onTap: _downloading ? null : _open,
    );
  }
}

/// Small owner of a [MoodleDownloadCancel] so the tile can cancel on dispose.
class MoodleDownloadCancelHandle {
  final MoodleDownloadCancel token = MoodleDownloadCancel();
  void cancel() => token.cancel();
}

/// One task: its description, the files attached to it and — when Moodle
/// expects a hand-in — its read-only status. Handing in stays in Moodle Web.
class _MoodleAssignmentScreen extends ConsumerWidget {
  const _MoodleAssignmentScreen({required this.assignment, this.moduleId});

  final MoodleAssignment assignment;

  /// The course module id; falls back to the assignment's own `cmid`.
  final int? moduleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final TextTheme text = Theme.of(context).textTheme;
    final String locale = Localizations.localeOf(context).languageCode;
    final Uri? webLink = ref
        .read(moodleProfileProvider)
        .moduleWebUri(modName: 'assign', cmid: assignment.cmid ?? moduleId);
    return ScreenScaffold(
      title: assignment.name,
      body: ListView(
        padding: EdgeInsets.all(context.metrics.screenPadding),
        children: <Widget>[
          Text(
            assignment.dueDate == null
                ? l10n.moodleAssignmentNoDue
                : l10n.moodleAssignmentDue(
                    AppDateFormats.dateTime(assignment.dueDate!, locale),
                  ),
            style: text.titleSmall,
          ),
          const SizedBox(height: AppSpacing.sm),
          if (assignment.requiresSubmission) ...<Widget>[
            _SubmissionChips(
              status: assignment.status,
              dueDate: assignment.dueDate,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(l10n.moodleAssignmentSubmitInMoodle, style: text.bodySmall),
          ] else
            Text(l10n.moodleAssignmentNoSubmissionNeeded),
          if (assignment.introHtml != null ||
              assignment.intro.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            MoodleRichText(
              htmlSource: assignment.introHtml,
              fallback: assignment.intro,
            ),
          ],
          if (assignment.attachments.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            Text(l10n.moodleAssignmentFiles, style: text.titleSmall),
            for (final MoodleFile file in assignment.attachments)
              _FileTile(file: file),
          ],
          if (webLink != null)
            TextButton.icon(
              onPressed: () => _openExternal(context, ref, webLink.toString()),
              icon: const Icon(AppIcons.open_in_new),
              label: Text(l10n.moodleOpenInBrowser),
            ),
        ],
      ),
    );
  }
}

class _AssignmentsTab extends StatelessWidget {
  const _AssignmentsTab({required this.detail, required this.locale});

  final MoodleCourseDetail detail;
  final String locale;

  // `_AssignmentsTab` is a new instance on every rebuild, but `detail`
  // frequently keeps the same `assignments` list instance (tab switches,
  // theme changes, ...) — keying the sorted result on that identity avoids
  // re-sorting on every one of those rebuilds.
  static final Expando<List<MoodleAssignment>> _sortedCache =
      Expando<List<MoodleAssignment>>();

  List<MoodleAssignment> _sortedAssignments() {
    final List<MoodleAssignment> assignments = detail.assignments;
    final List<MoodleAssignment>? cached = _sortedCache[assignments];
    if (cached != null) return cached;
    final List<MoodleAssignment> sorted = List<MoodleAssignment>.of(assignments)
      ..sort((MoodleAssignment a, MoodleAssignment b) {
        final DateTime? da = a.dueDate;
        final DateTime? db = b.dueDate;
        if (da == null && db == null) return 0;
        if (da == null) return 1;
        if (db == null) return -1;
        return da.compareTo(db);
      });
    _sortedCache[assignments] = sorted;
    return sorted;
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    if (detail.assignments.isEmpty) {
      return _EmptyTab(message: l10n.moodleNoAssignments);
    }
    final List<MoodleAssignment> items = _sortedAssignments();
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      itemCount: items.length,
      itemBuilder: (BuildContext context, int index) =>
          _AssignmentTile(assignment: items[index], locale: locale),
    );
  }
}

class _AssignmentTile extends ConsumerWidget {
  const _AssignmentTile({required this.assignment, required this.locale});

  final MoodleAssignment assignment;
  final String locale;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    // Handing in happens in Moodle Web; the app only reads (AGENTS.md § 2).
    final Uri? webLink = ref
        .read(moodleProfileProvider)
        .moduleWebUri(modName: 'assign', cmid: assignment.cmid);
    final TextTheme text = Theme.of(context).textTheme;
    final String due = assignment.dueDate == null
        ? l10n.moodleAssignmentNoDue
        : l10n.moodleAssignmentDue(
            AppDateFormats.dateTime(assignment.dueDate!, locale),
          );

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: context.metrics.screenPadding,
        vertical: AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(assignment.name, style: text.titleSmall),
          if (assignment.intro.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.xs),
            Text(breakUnbrokenRuns(assignment.intro), style: text.bodyMedium),
          ],
          const SizedBox(height: AppSpacing.xs),
          Text(due, style: text.bodySmall),
          const SizedBox(height: AppSpacing.xs),
          // A task with nothing to hand in has no submission state: "not
          // submitted" and "overdue" would only invent a duty.
          if (assignment.requiresSubmission)
            _SubmissionChips(
              status: assignment.status,
              dueDate: assignment.dueDate,
            )
          else
            Text(
              l10n.moodleAssignmentNoSubmissionNeeded,
              style: text.bodySmall,
            ),
          if (assignment.introHtml != null || assignment.attachments.isNotEmpty)
            TextButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      _MoodleAssignmentScreen(assignment: assignment),
                ),
              ),
              icon: const Icon(AppIcons.chevron_right),
              label: Text(l10n.moodleAssignmentDetails),
            ),
          if (webLink != null)
            TextButton.icon(
              onPressed: () => _openExternal(context, ref, webLink.toString()),
              icon: const Icon(AppIcons.open_in_new),
              label: Text(l10n.moodleOpenInBrowser),
            ),
          const Divider(height: AppSpacing.lg),
        ],
      ),
    );
  }
}

class _SubmissionChips extends StatelessWidget {
  const _SubmissionChips({required this.status, required this.dueDate});

  final MoodleSubmissionStatus? status;

  /// Needed for the overdue chip: "late" only ever described a submission
  /// that arrived after the deadline, so an assignment whose deadline simply
  /// passed with nothing handed in carried no marker at all.
  final DateTime? dueDate;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final MoodleSubmissionStatus s = status ?? const MoodleSubmissionStatus();
    final String stateLabel = switch (s.state) {
      MoodleSubmissionState.submitted => l10n.moodleSubmissionSubmitted,
      MoodleSubmissionState.draft => l10n.moodleSubmissionDraft,
      MoodleSubmissionState.none => l10n.moodleSubmissionNone,
      MoodleSubmissionState.unknown => l10n.moodleSubmissionUnknown,
    };
    final IconData stateIcon = switch (s.state) {
      MoodleSubmissionState.submitted => AppIcons.check_circle_outline,
      MoodleSubmissionState.draft => AppIcons.edit_note_outlined,
      MoodleSubmissionState.none => AppIcons.radio_button_unchecked,
      MoodleSubmissionState.unknown => AppIcons.help_outline,
    };
    // A deadline that has passed with nothing submitted. It used to look
    // exactly like a far-off future assignment: a neutral "no submission" and
    // an absolute date the reader had to compare against today themselves.
    // `unknown` is excluded on purpose — a status we could not read is not
    // evidence that nothing was handed in.
    final DateTime? due = dueDate;
    final bool overdue =
        due != null &&
        due.isBefore(DateTime.now()) &&
        (s.state == MoodleSubmissionState.none ||
            s.state == MoodleSubmissionState.draft);

    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      children: <Widget>[
        // State is conveyed with icon + text, never colour alone.
        Chip(
          avatar: Icon(stateIcon, size: AppSizes.iconSmall),
          label: Text(stateLabel),
          visualDensity: VisualDensity.compact,
        ),
        if (overdue)
          Chip(
            avatar: const Icon(
              AppIcons.event_busy_outlined,
              size: AppSizes.iconSmall,
            ),
            label: Text(l10n.moodleOverdue),
            visualDensity: VisualDensity.compact,
          ),
        if (s.isLate)
          Chip(
            avatar: const Icon(
              AppIcons.warning_amber_outlined,
              size: AppSizes.iconSmall,
            ),
            label: Text(l10n.moodleSubmissionLate),
            visualDensity: VisualDensity.compact,
          ),
        if (s.graded && s.gradeText != null)
          Chip(
            avatar: const Icon(
              AppIcons.grade_outlined,
              size: AppSizes.iconSmall,
            ),
            label: Text(l10n.moodleSubmissionGraded(s.gradeText!)),
            visualDensity: VisualDensity.compact,
          ),
      ],
    );
  }
}

class _AnnouncementsTab extends StatelessWidget {
  const _AnnouncementsTab({required this.detail, required this.locale});

  final MoodleCourseDetail detail;
  final String locale;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    if (detail.announcements.isEmpty) {
      return _EmptyTab(message: l10n.moodleNoAnnouncements);
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      itemCount: detail.announcements.length,
      itemBuilder: (BuildContext context, int index) => _AnnouncementTile(
        announcement: detail.announcements[index],
        locale: locale,
      ),
    );
  }
}

class _AnnouncementTile extends ConsumerWidget {
  const _AnnouncementTile({required this.announcement, required this.locale});

  final MoodleAnnouncement announcement;
  final String locale;

  Future<void> _open(BuildContext context, WidgetRef ref, String url) async {
    final AppLocalizations l10n = context.l10n;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final LinkLaunchResult result = await ref
        .read(linkLauncherProvider)
        .open(url);
    if (result != LinkLaunchResult.opened) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.moodleOpenLinkFailed)),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = context.l10n;
    final TextTheme text = Theme.of(context).textTheme;
    final String? author = announcement.authorName?.trim();

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: context.metrics.screenPadding,
        vertical: AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(announcement.subject, style: text.titleSmall),
          // The author was parsed all along and never shown. On a course
          // announcement it is often the fastest way to judge how much the
          // message matters.
          if (author != null && author.isNotEmpty)
            Text(l10n.moodleAnnouncementAuthor(author), style: text.bodySmall),
          if (announcement.createdAt != null)
            Text(
              AppDateFormats.dateTime(announcement.createdAt!, locale),
              style: text.bodySmall,
            ),
          const SizedBox(height: AppSpacing.xs),
          if (announcement.message.isNotEmpty)
            Text(announcement.message, style: text.bodyMedium),
          // "Details here: link" used to lose the destination entirely. The
          // links are listed at the end rather than rendered inline, so the
          // message itself stays plain text — no markup, no WebView.
          if (announcement.links.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.sm),
            Text(
              l10n.moodleAnnouncementLinks,
              style: text.labelMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            for (final String link in announcement.links)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () => _open(context, ref, link),
                  icon: const Icon(AppIcons.open_in_new),
                  // The label IS the URL: the same anti-phishing rule the
                  // mail client follows — a reader can see where a tap goes.
                  label: Text(link),
                ),
              ),
          ],
          const Divider(height: AppSpacing.lg),
        ],
      ),
    );
  }
}

class _EmptyTab extends StatelessWidget {
  const _EmptyTab({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Text(message, textAlign: TextAlign.center),
      ),
    );
  }
}
