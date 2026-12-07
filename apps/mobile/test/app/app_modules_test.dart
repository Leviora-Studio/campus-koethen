// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'package:campus_koethen/app/app_modules.dart';
import 'package:campus_koethen/app/navigation_config.dart';
import 'package:campus_koethen/core/theme/app_icons.dart';
import 'package:flutter_test/flutter_test.dart';

List<AppModule> modulesUnder(
  List<MoreCategoryEntry> entries,
  ModuleCategory category,
) => entries
    .where((MoreCategoryEntry e) => e.category == category)
    .expand((MoreCategoryEntry e) => e.modules)
    .toList();

void main() {
  group('the catalogue', () {
    test('storage values and routes are unique', () {
      // A collision would silently make one module unreachable and repair the
      // other one's stored id into it.
      expect(
        AppModule.values.map((AppModule m) => m.storageValue).toSet(),
        hasLength(AppModule.values.length),
      );
      expect(
        AppModule.values.map((AppModule m) => m.route).toSet(),
        hasLength(AppModule.values.length),
      );
    });

    test('every module reads back from its stored id', () {
      for (final AppModule module in AppModule.values) {
        expect(AppModule.fromStorage(module.storageValue), module);
      }
      expect(AppModule.fromStorage('heute'), isNull);
      expect(AppModule.fromStorage(null), isNull);
    });

    test('the requested modules use their exact Tabler glyphs', () {
      expect(AppModule.moodle.icon, AppIcons.book_outlined);
      expect(AppModule.moodle.selectedIcon, AppIcons.book_outlined);
      expect(AppModule.nextcloud.icon, AppIcons.cloud_outlined);
      expect(AppModule.grades.icon, AppIcons.grade_outlined);
      expect(AppModule.grades.selectedIcon, AppIcons.grade_outlined);
      expect(AppModule.requests.icon, AppIcons.file_pencil);
      expect(AppModule.requests.selectedIcon, AppIcons.file_pencil);
      expect(AppModule.sports.icon, AppIcons.directions_run);
    });

    test('university sports is a pinnable campus module under More', () {
      expect(AppModule.sports.storageValue, 'sports');
      expect(AppModule.sports.route, '/more/sports');
      expect(AppModule.sports.category, ModuleCategory.campus);
      expect(AppModule.sports.pinnable, isTrue);
      expect(AppModule.fromStorage('sports'), AppModule.sports);
      // The default bar does not change (docs/sports.md §8).
      expect(NavigationConfig.defaults.tabs, isNot(contains(AppModule.sports)));
    });

    test('the categories hold what the product defines', () {
      expect(AppModule.inCategory(ModuleCategory.study), <AppModule>[
        AppModule.start,
        AppModule.calendar,
        AppModule.timetable,
        AppModule.mail,
        AppModule.moodle,
        AppModule.nextcloud,
        AppModule.grades,
        AppModule.todos,
      ]);
      expect(AppModule.inCategory(ModuleCategory.campus), <AppModule>[
        AppModule.news,
        AppModule.canteen,
        AppModule.campusMap,
        AppModule.contacts,
        AppModule.requests,
        AppModule.library,
        AppModule.community,
        AppModule.sports,
        AppModule.contactCard,
      ]);
      expect(AppModule.inCategory(ModuleCategory.app), <AppModule>[
        AppModule.settings,
        AppModule.about,
      ]);
    });

    test('sort order is unique within each category', () {
      for (final ModuleCategory category in ModuleCategory.values) {
        final List<AppModule> modules = AppModule.inCategory(category);
        expect(
          modules.map((AppModule m) => m.sortOrder).toSet(),
          hasLength(modules.length),
          reason: '$category',
        );
      }
    });

    test('every area can be pinned; About stays in the legal block', () {
      expect(AppModule.start.pinnable, isTrue);
      expect(AppModule.contactCard.pinnable, isTrue);
      expect(AppModule.settings.pinnable, isTrue);
      expect(AppModule.about.pinnable, isFalse);
      expect(
        AppModule.pinnableModules,
        AppModule.values.where((AppModule m) => m != AppModule.about),
      );
    });

    test('Start is the overview, the first entry of the catalogue', () {
      expect(AppModule.values.first, AppModule.start);
      expect(AppModule.fromStorage('start'), AppModule.start);
      expect(AppModule.start.route, '/start');
    });

    test('the pinnable modules are the leading values of the enum', () {
      // The router lays out one shell branch per pinnable module, in enum
      // order, and More last — so a module's index *is* its branch index.
      // Interleaving a non-pinnable module would point every later tab at the
      // wrong screen, silently.
      final int pinnable = AppModule.pinnableModules.length;
      expect(
        AppModule.values.take(pinnable).every((AppModule m) => m.pinnable),
        isTrue,
      );
      expect(
        AppModule.values.skip(pinnable).every((AppModule m) => !m.pinnable),
        isTrue,
      );
    });

    test('there is no Today module', () {
      // The dashboard was removed; nothing may resurrect it through storage.
      expect(
        AppModule.values.map((AppModule m) => m.storageValue),
        isNot(contains('today')),
      );
    });
  });

  group('the More hub', () {
    test('with the default bar it shows exactly the specified structure', () {
      final List<MoreCategoryEntry> entries =
          NavigationConfig.defaults.moreEntries;

      expect(modulesUnder(entries, ModuleCategory.study), <AppModule>[
        AppModule.calendar,
        AppModule.timetable,
        AppModule.moodle,
        AppModule.nextcloud,
        AppModule.grades,
        AppModule.todos,
      ]);
      expect(modulesUnder(entries, ModuleCategory.campus), <AppModule>[
        AppModule.canteen,
        AppModule.campusMap,
        AppModule.contacts,
        AppModule.requests,
        AppModule.library,
        AppModule.sports,
        AppModule.contactCard,
      ]);
      expect(modulesUnder(entries, ModuleCategory.app), <AppModule>[
        AppModule.settings,
        AppModule.about,
      ]);
    });

    test('pinning Moodle instead of mail swaps the two', () {
      final NavigationConfig config = NavigationConfig.of(<AppModule>[
        AppModule.news,
        AppModule.calendar,
        AppModule.canteen,
        AppModule.moodle,
      ]);
      final List<AppModule> study = modulesUnder(
        config.moreEntries,
        ModuleCategory.study,
      );

      expect(study, isNot(contains(AppModule.moodle)));
      expect(study, contains(AppModule.mail));
    });

    test('a module dropped from the bar reappears under its category', () {
      final NavigationConfig config = NavigationConfig.of(<AppModule>[
        AppModule.calendar,
        AppModule.canteen,
        AppModule.mail,
        AppModule.moodle,
      ]);
      expect(
        modulesUnder(config.moreEntries, ModuleCategory.campus),
        contains(AppModule.news),
      );
    });

    test('the bar of an existing install lists Start first under More', () {
      expect(
        modulesUnder(
          NavigationConfig.legacyDefaults.moreEntries,
          ModuleCategory.study,
        ).first,
        AppModule.start,
      );
    });

    test('settings is listed unless pinned; about is always there', () {
      final NavigationConfig pinned = NavigationConfig.of(<AppModule>[
        AppModule.settings,
        AppModule.contactCard,
        AppModule.news,
        AppModule.mail,
      ]);
      expect(modulesUnder(pinned.moreEntries, ModuleCategory.app), <AppModule>[
        AppModule.about,
      ]);
      expect(
        modulesUnder(pinned.moreEntries, ModuleCategory.campus),
        isNot(contains(AppModule.contactCard)),
      );
    });

    test('settings and about are there whatever else the bar contains', () {
      for (final NavigationConfig config in <NavigationConfig>[
        NavigationConfig.defaults,
        NavigationConfig.of(<AppModule>[
          AppModule.moodle,
          AppModule.grades,
          AppModule.todos,
          AppModule.campusMap,
        ]),
      ]) {
        expect(
          modulesUnder(config.moreEntries, ModuleCategory.app),
          <AppModule>[AppModule.settings, AppModule.about],
        );
      }
    });

    test('nothing pinned is also listed under More', () {
      final NavigationConfig config = NavigationConfig.defaults;
      final Set<AppModule> listed = config.moreEntries
          .expand((MoreCategoryEntry e) => e.modules)
          .toSet();
      expect(listed.intersection(config.tabs.toSet()), isEmpty);
    });

    test('every module is either pinned or listed — none can be stranded', () {
      // The invariant the whole hub exists for.
      for (final NavigationConfig config in <NavigationConfig>[
        NavigationConfig.defaults,
        NavigationConfig.of(<AppModule>[
          AppModule.todos,
          AppModule.requests,
          AppModule.contacts,
          AppModule.grades,
        ]),
        NavigationConfig.of(<AppModule>[
          AppModule.campusMap,
          AppModule.moodle,
          AppModule.news,
          AppModule.canteen,
        ]),
      ]) {
        final Set<AppModule> reachable = <AppModule>{
          ...config.tabs,
          ...config.moreEntries.expand((MoreCategoryEntry e) => e.modules),
        };
        expect(reachable, AppModule.values.toSet(), reason: '$config');
      }
    });

    test(
      'an empty category is dropped rather than shown as a bare heading',
      () {
        // Not reachable with four slots today, but the rule is the rule.
        final List<MoreCategoryEntry> entries = moreEntriesFor(
          AppModule.inCategory(ModuleCategory.campus),
        );
        expect(
          entries.map((MoreCategoryEntry e) => e.category),
          isNot(contains(ModuleCategory.campus)),
        );
      },
    );
  });
}
