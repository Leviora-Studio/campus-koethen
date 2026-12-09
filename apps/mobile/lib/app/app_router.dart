// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/network/uri_segments.dart';
import '../features/about/presentation/about_screen.dart';
import '../features/campusmap/presentation/campus_map_screen.dart';
import '../features/campusmap/presentation/campus_overview_screen.dart';
import '../features/canteen/presentation/canteen_favourites_screen.dart';
import '../features/canteen/presentation/canteen_screen.dart';
import '../features/contacts/presentation/contact_area_screen.dart';
import '../features/contacts/presentation/contacts_list_screen.dart';
import '../features/calendar/home_widget/calendar_home_widget_gateway.dart';
import '../features/calendar/presentation/calendar_screen.dart';
import '../features/calendar/presentation/manage_calendars_screen.dart';
import '../features/legal/presentation/legal_screen.dart';
import '../features/mail/presentation/compose_draft.dart';
import '../features/mail/presentation/mail_compose_screen.dart';
import '../features/mail/presentation/mail_message_screen.dart';
import '../features/mail/presentation/mail_screen.dart';
import '../features/mail/presentation/mail_search_screen.dart';
import '../features/grades/presentation/grades_screen.dart';
import '../features/community/presentation/chat_archive_screen.dart';
import '../features/community/presentation/chat_message_hits.dart';
import '../features/community/presentation/chat_new_sheet.dart';
import '../features/community/presentation/community_group_form_screen.dart';
import '../features/community/presentation/community_screen.dart';
import '../features/community/presentation/talk_chat_screen.dart';
import '../features/moodle/presentation/moodle_course_screen.dart';
import '../features/moodle/presentation/moodle_screen.dart';
import '../features/nextcloud/presentation/nextcloud_screen.dart';
import '../features/contact_card/contact_card_screen.dart';
import '../features/more/presentation/more_screen.dart';
import '../features/onboarding/presentation/onboarding_screen.dart';
import '../features/news/presentation/news_channel_screen.dart';
import '../features/events/presentation/event_overview_screen.dart';
import '../features/news/presentation/news_list_screen.dart';
import '../features/library/presentation/library_screen.dart';
import '../features/requests/presentation/feedback_form_screen.dart';
import '../features/requests/presentation/requests_screen.dart';
import '../features/requests/presentation/submission_detail_screen.dart';
import '../features/settings/presentation/channel_settings_screen.dart';
import '../features/notifications/presentation/notification_settings_screen.dart';
import '../features/calendar/home_widget/calendar_home_widget_settings_screen.dart';
import '../features/settings/presentation/navigation_settings_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/sports/presentation/sports_screen.dart';
import '../features/start/presentation/start_screen.dart';
import '../features/todos/presentation/todos_screen.dart';
import '../features/timetable/presentation/timetable_screen.dart';
import '../core/prefs/settings_controller.dart';
import 'app_notice_frame.dart';
import 'app_routes.dart';
import 'app_shell.dart';

/// The application router.
///
/// One stateful branch per **pinnable** [AppModule], in enum order, followed by
/// More. A branch index is therefore the module's index, and no lookup table
/// can drift out of sync.
///
/// A branch for every module rather than only for the five visible tabs: the
/// bottom bar is user-configurable, and a module that is temporarily not on
/// the bar has to keep its navigation stack anyway. Rebuilding the router when
/// the bar changes would throw that stack away — and would also rebuild the
/// whole widget tree for what is a presentation change.
///
/// The about page cannot be pinned and lives under settings.
///
/// The personal services keep their `/more/...` paths even though they are
/// branches of their own: the paths are deep-linked from contacts and tests,
/// and there was no product reason to break them.
GoRouter createAppRouter({
  String? initialLocation,
  bool Function()? needsOnboarding,
  String Function()? homeLocation,
}) {
  // Where the app opens: the first tab of the bar.
  String home() => homeLocation?.call() ?? AppRoutes.start;
  // Pages that cover the navigation bar (a chat, an email) go on this
  // navigator, above the shell, the way messaging apps push a conversation.
  // The branch underneath keeps its stack, so going back lands on the list.
  final GlobalKey<NavigatorState> rootKey = GlobalKey<NavigatorState>(
    debugLabel: 'root',
  );
  return GoRouter(
    navigatorKey: rootKey,
    initialLocation: initialLocation ?? home(),
    // The first launch goes to the setup instead of the feed. A redirect
    // rather than a different initialLocation, because the flag is only known
    // once the preference store has been read, which happens after the router
    // is built.
    redirect: (BuildContext context, GoRouterState state) {
      final bool pending = needsOnboarding?.call() ?? false;
      final bool onOnboarding = state.matchedLocation == AppRoutes.onboarding;
      if (pending && !onOnboarding) return AppRoutes.onboarding;
      if (!pending && onOnboarding) return home();
      // A location with a scheme came from outside the app: iOS hands every
      // campuskoethen:// URL to the router, and any website can open one. In-
      // app navigation never carries a scheme. Only the home-screen widget's
      // calendar link chooses a screen; any other outside URL lands on the
      // home screen instead of a compose form, a chat or settings.
      if (state.uri.hasScheme) {
        return isCalendarHomeWidgetLaunch(state.uri)
            ? AppRoutes.calendar
            : home();
      }
      return null;
    },
    routes: <RouteBase>[
      GoRoute(
        path: AppRoutes.onboarding,
        builder: (BuildContext _, GoRouterState _) => const OnboardingScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (
          BuildContext context,
          GoRouterState state,
          StatefulNavigationShell navigationShell,
        ) => AppShell(navigationShell: navigationShell),
        branches: <StatefulShellBranch>[
          // AppModule.start
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.start,
                builder: (BuildContext _, GoRouterState _) =>
                    const StartScreen(),
              ),
            ],
          ),
          // AppModule.calendar
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.calendar,
                builder: (BuildContext _, GoRouterState _) =>
                    const CalendarScreen(),
                routes: <RouteBase>[
                  GoRoute(
                    path: AppRoutes.calendarManagePath,
                    builder: (BuildContext _, GoRouterState _) =>
                        const ManageCalendarsScreen(),
                  ),
                ],
              ),
            ],
          ),
          // AppModule.timetable
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.timetable,
                builder: (BuildContext _, GoRouterState _) =>
                    const TimetableScreen(),
              ),
            ],
          ),
          // AppModule.mail
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.mail,
                builder: (BuildContext _, GoRouterState _) =>
                    const MailScreen(),
                routes: <RouteBase>[
                  GoRoute(
                    path: 'search',
                    builder: (BuildContext _, GoRouterState _) =>
                        const MailSearchScreen(),
                  ),
                  GoRoute(
                    path: 'compose',
                    parentNavigatorKey: rootKey,
                    builder: (BuildContext _, GoRouterState state) =>
                        AppNoticeFrame(
                          child: MailComposeScreen(
                            draft: state.extra is ComposeDraft
                                ? state.extra as ComposeDraft
                                : null,
                          ),
                        ),
                  ),
                  GoRoute(
                    path: 'message/:id',
                    name: AppRoutes.mailMessageName,
                    parentNavigatorKey: rootKey,
                    builder: (BuildContext _, GoRouterState state) =>
                        AppNoticeFrame(
                          child: MailMessageScreen(
                            id: state.pathParameters['id'] ?? '',
                          ),
                        ),
                  ),
                ],
              ),
            ],
          ),
          // AppModule.moodle
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.moodle,
                builder: (BuildContext _, GoRouterState _) =>
                    const MoodleScreen(),
                routes: <RouteBase>[
                  GoRoute(
                    path: AppRoutes.moodleCoursePath,
                    name: AppRoutes.moodleCourseName,
                    builder: (BuildContext _, GoRouterState state) =>
                        MoodleCourseScreen(
                          courseId:
                              int.tryParse(state.pathParameters['id'] ?? '') ??
                              0,
                        ),
                  ),
                ],
              ),
            ],
          ),
          // AppModule.nextcloud
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.nextcloud,
                builder: (BuildContext _, GoRouterState _) =>
                    const NextcloudScreen(),
              ),
            ],
          ),
          // AppModule.grades
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.grades,
                builder: (BuildContext _, GoRouterState _) =>
                    const GradesScreen(),
              ),
            ],
          ),
          // AppModule.todos
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.todos,
                builder: (BuildContext _, GoRouterState _) =>
                    const TodosScreen(),
              ),
            ],
          ),
          // AppModule.news
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.news,
                builder: (BuildContext _, GoRouterState _) =>
                    const NewsListScreen(),
                routes: <RouteBase>[
                  // Registered before the dynamic slug route below: a static
                  // path must win the match, or "events" would resolve as a
                  // channel slug instead of the dedicated event view.
                  GoRoute(
                    path: AppRoutes.newsEventsPath,
                    name: AppRoutes.newsEventsName,
                    builder: (BuildContext _, GoRouterState _) =>
                        const EventOverviewScreen(),
                  ),
                  GoRoute(
                    path: AppRoutes.newsChannelPath,
                    name: AppRoutes.newsChannelName,
                    builder: (BuildContext _, GoRouterState state) =>
                        NewsChannelScreen(
                          slug: state.pathParameters['slug'] ?? '',
                        ),
                  ),
                ],
              ),
            ],
          ),
          // AppModule.canteen
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.canteen,
                builder: (BuildContext _, GoRouterState _) =>
                    const CanteenScreen(),
                routes: <RouteBase>[
                  GoRoute(
                    path: AppRoutes.canteenFavouritesPath,
                    builder: (BuildContext _, GoRouterState _) =>
                        const CanteenFavouritesScreen(),
                  ),
                ],
              ),
            ],
          ),
          // AppModule.campusMap
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.campusMap,
                builder: (BuildContext _, GoRouterState state) {
                  final String? room = decodedQueryParameters(
                    state.uri,
                  )?[AppRoutes.campusMapRoomParam];
                  return room == null || room.isEmpty
                      ? const CampusOverviewScreen()
                      : CampusMapScreen(
                          key: ValueKey<String>(room),
                          initialRoomKey: room,
                        );
                },
                routes: <RouteBase>[
                  GoRoute(
                    path: AppRoutes.campusMapFloorsPath,
                    builder: (BuildContext _, GoRouterState state) {
                      final String? building = decodedQueryParameters(
                        state.uri,
                      )?[AppRoutes.campusMapBuildingParam];
                      return CampusMapScreen(
                        key: ValueKey<String?>(building),
                        initialBuildingKey: building,
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
          // AppModule.contacts
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.contacts,
                builder: (BuildContext _, GoRouterState _) =>
                    const ContactsListScreen(),
                routes: <RouteBase>[
                  GoRoute(
                    path: AppRoutes.contactAreaPath,
                    name: AppRoutes.contactAreaName,
                    builder: (BuildContext _, GoRouterState state) =>
                        ContactAreaScreen(
                          slug: state.pathParameters['slug'] ?? '',
                        ),
                  ),
                ],
              ),
            ],
          ),
          // AppModule.requests
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.requests,
                builder: (BuildContext _, GoRouterState _) =>
                    const RequestsScreen(),
                routes: <RouteBase>[
                  GoRoute(
                    path: AppRoutes.requestFeedbackPath,
                    name: AppRoutes.requestFeedbackName,
                    builder: (BuildContext _, GoRouterState state) =>
                        FeedbackFormScreen(
                          draftId: decodedQueryParameters(state.uri)?['draft'],
                        ),
                  ),
                  GoRoute(
                    path: AppRoutes.requestSubmissionPath,
                    name: AppRoutes.requestSubmissionName,
                    builder: (BuildContext _, GoRouterState state) =>
                        SubmissionDetailScreen(
                          submissionId: state.pathParameters['id'] ?? '',
                          // Set only by the form that just submitted, so the
                          // success notice appears once and never on a later
                          // visit from the list.
                          justSubmitted: state.extra == true,
                        ),
                  ),
                ],
              ),
            ],
          ),
          // AppModule.library
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.library,
                builder: (BuildContext _, GoRouterState _) =>
                    const LibraryScreen(),
              ),
            ],
          ),
          // AppModule.community
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.community,
                builder: (BuildContext _, GoRouterState _) =>
                    const CommunityScreen(),
                routes: <RouteBase>[
                  GoRoute(
                    path: AppRoutes.communityArchivePath,
                    builder: (BuildContext _, GoRouterState _) =>
                        const ChatArchiveScreen(),
                  ),
                  GoRoute(
                    path: AppRoutes.communityDirectoryPath,
                    builder: (BuildContext _, GoRouterState _) =>
                        const CommunityDirectoryScreen(),
                  ),
                  GoRoute(
                    path: AppRoutes.communityCreatePath,
                    builder: (BuildContext _, GoRouterState _) =>
                        const CommunityGroupFormScreen(),
                  ),
                  GoRoute(
                    path: AppRoutes.communityChatPath,
                    name: AppRoutes.communityChatName,
                    parentNavigatorKey: rootKey,
                    builder: (BuildContext _, GoRouterState state) =>
                        AppNoticeFrame(
                          child: TalkChatScreen(
                            token: state.pathParameters['token'] ?? '',
                            openAtMessage: switch (state.extra) {
                              final ChatOpenAt at => at.messageId,
                              _ => null,
                            },
                          ),
                        ),
                  ),
                ],
              ),
            ],
          ),
          // AppModule.sports
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.sports,
                builder: (BuildContext _, GoRouterState _) =>
                    const SportsScreen(),
              ),
            ],
          ),
          // AppModule.contactCard — under /more, also when pinned.
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.contactCard,
                builder: (BuildContext _, GoRouterState _) =>
                    const ContactCardScreen(),
              ),
            ],
          ),
          // AppModule.settings, with the legal pages and the about page.
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.settings,
                builder: (BuildContext _, GoRouterState _) =>
                    const SettingsScreen(),
                routes: <RouteBase>[
                  GoRoute(
                    path: 'about',
                    builder: (BuildContext _, GoRouterState _) =>
                        const AboutScreen(),
                  ),
                  GoRoute(
                    path: 'channels',
                    builder: (BuildContext _, GoRouterState _) =>
                        const ChannelSettingsScreen(),
                  ),
                  GoRoute(
                    path: 'navigation',
                    builder: (BuildContext _, GoRouterState _) =>
                        const NavigationSettingsScreen(),
                  ),
                  GoRoute(
                    path: 'notifications',
                    builder: (BuildContext _, GoRouterState _) =>
                        const NotificationSettingsScreen(),
                  ),
                  GoRoute(
                    path: 'calendar-widget',
                    builder: (BuildContext _, GoRouterState _) =>
                        const CalendarHomeWidgetSettingsScreen(),
                  ),
                  GoRoute(
                    path: 'imprint',
                    builder: (BuildContext _, GoRouterState _) =>
                        const LegalScreen(page: LegalPage.imprint),
                  ),
                  GoRoute(
                    path: 'privacy',
                    builder: (BuildContext _, GoRouterState _) =>
                        const LegalScreen(page: LegalPage.privacy),
                  ),
                ],
              ),
            ],
          ),
          // More — every area is reachable from it through its own branch.
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.more,
                builder: (BuildContext _, GoRouterState _) =>
                    const MoreScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

/// The router instance used by the running app.
final Provider<GoRouter> appRouterProvider = Provider<GoRouter>((Ref ref) {
  final GoRouter router = createAppRouter(
    // Read, not watched: the router is built once, and the redirect asks for
    // the current answer every time it runs.
    needsOnboarding: () => !ref.read(settingsProvider).onboardingCompleted,
    homeLocation: () => ref.read(settingsProvider).navigation.tabs.first.route,
  );
  ref.onDispose(router.dispose);
  return router;
});
