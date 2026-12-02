// Campus Köthen App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

/// HIS-QIS is switched off by default. A hidden developer option (ten quick
/// taps) switches it back on for one installation, so the legacy portal can be
/// validated on a real device without enabling it for every user.
library;

import 'package:campus_koethen/core/prefs/key_value_store.dart';
import 'package:campus_koethen/core/prefs/preference_keys.dart';
import 'package:campus_koethen/core/prefs/settings_controller.dart';
import 'package:campus_koethen/features/grades/application/grade_account_controller.dart';
import 'package:campus_koethen/features/grades/application/grades_providers.dart';
import 'package:campus_koethen/features/grades/domain/grade.dart';
import 'package:campus_koethen/features/grades/domain/grade_credentials.dart';
import 'package:campus_koethen/features/grades/domain/grade_portal.dart';
import 'package:campus_koethen/features/grades/presentation/grade_setup_screen.dart';
import 'package:campus_koethen/features/grades/presentation/grades_overview_screen.dart';
import 'package:campus_koethen/features/grades/presentation/grades_screen.dart';
import 'package:campus_koethen/features/grades/presentation/legacy_qis_unavailable_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_grades.dart';
import '../../support/pump_app.dart';

ProviderContainer _container({
  required FakeGradesGateway hisInOne,
  required FakeGradesGateway legacy,
  required InMemoryKeyValueStore prefs,
  InMemoryGradeCredentialStore? store,
  InMemoryGradePortalStore? portalStore,
}) {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      keyValueStoreProvider.overrideWithValue(prefs),
      hisInOneGatewayProvider.overrideWithValue(hisInOne),
      legacyQisGatewayProvider.overrideWithValue(legacy),
      gradeCredentialStoreProvider.overrideWithValue(
        store ?? InMemoryGradeCredentialStore(),
      ),
      gradePortalStoreProvider.overrideWithValue(
        portalStore ?? InMemoryGradePortalStore(),
      ),
      gradeCacheStoreProvider.overrideWithValue(InMemoryGradeCacheStore()),
      gradeClockProvider.overrideWithValue(
        MutableClock(DateTime.utc(2026, 8, 19)),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

InMemoryKeyValueStore _unlocked() =>
    InMemoryKeyValueStore()
      ..setInt(PreferenceKeys.gradesLegacyQisDeveloperUnlock, 1);

void main() {
  group('availability', () {
    test('HIS-QIS stays switched off until the developer option is used', () {
      final c = _container(
        hisInOne: FakeGradesGateway(),
        legacy: FakeGradesGateway(),
        prefs: InMemoryKeyValueStore(),
      );

      expect(
        c.read(gradePortalUnavailableProvider(GradePortal.hisQisLegacy)),
        isTrue,
      );
      expect(
        c.read(gradePortalUnavailableProvider(GradePortal.hisInOne)),
        isFalse,
      );
    });

    test('unlocking persists for this installation', () async {
      final InMemoryKeyValueStore prefs = InMemoryKeyValueStore();
      final c = _container(
        hisInOne: FakeGradesGateway(),
        legacy: FakeGradesGateway(),
        prefs: prefs,
      );

      await c.read(gradesLegacyQisDeveloperUnlockProvider.notifier).unlock();

      expect(
        c.read(gradePortalUnavailableProvider(GradePortal.hisQisLegacy)),
        isFalse,
      );
      expect(prefs.getInt(PreferenceKeys.gradesLegacyQisDeveloperUnlock), 1);
    });
  });

  group('unlocked, setup behaves as before the switch-off', () {
    test('an empty HISinOne report falls through to HIS-QIS', () async {
      final hisInOne = FakeGradesGateway(
        report: const GradeReport(<GradeEntry>[]),
      );
      final legacy = FakeGradesGateway(report: sampleReport('Legacy-Kurs'));
      final c = _container(
        hisInOne: hisInOne,
        legacy: legacy,
        prefs: _unlocked(),
      );
      await c.read(gradeAccountControllerProvider.future);

      final GradeReport report = await c
          .read(gradeAccountControllerProvider.notifier)
          .signIn(username: 'u', password: 'p');

      expect(report.entries.single.title, 'Legacy-Kurs');
      expect(hisInOne.fetchCalls, 1);
      expect(legacy.fetchCalls, 1);
      expect(
        c.read(gradeAccountControllerProvider).requireValue.activePortal,
        GradePortal.hisQisLegacy,
      );
    });

    test('a stored HIS-QIS account syncs through the legacy gateway', () async {
      final legacy = FakeGradesGateway(report: sampleReport('Legacy-Kurs'));
      final InMemoryGradeCredentialStore store = InMemoryGradeCredentialStore();
      await store.write(const GradeCredentials(username: 'u', password: 'p'));
      final InMemoryGradePortalStore portalStore = InMemoryGradePortalStore();
      await portalStore.write(GradePortal.hisQisLegacy);
      final c = _container(
        hisInOne: FakeGradesGateway(),
        legacy: legacy,
        prefs: _unlocked(),
        store: store,
        portalStore: portalStore,
      );
      await c.read(gradeAccountControllerProvider.future);

      expect(c.read(gradesGatewayProvider), same(legacy));
    });
  });

  group('the hidden switch', () {
    testWidgets('ten quick taps on the setup headline unlock HIS-QIS', (
      WidgetTester tester,
    ) async {
      final InMemoryKeyValueStore prefs = InMemoryKeyValueStore();
      final ProviderContainer c = await pumpScreen(
        tester,
        const GradeSetupScreen(),
        keyValueStore: prefs,
      );

      for (int i = 0; i < 10; i++) {
        await tester.tap(find.text('Mit dem Prüfungsportal verbinden'));
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pump();

      expect(
        c.read(gradePortalUnavailableProvider(GradePortal.hisQisLegacy)),
        isFalse,
      );
      expect(
        find.text(
          'Entwickleroption aktiviert: HIS-QIS ist auf diesem Gerät '
          'freigeschaltet.',
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      'a stored HIS-QIS account opens the overview once unlocked on its '
      'notice',
      (WidgetTester tester) async {
        final InMemoryGradeCredentialStore store =
            InMemoryGradeCredentialStore();
        await store.write(const GradeCredentials(username: 'u', password: 'p'));
        final InMemoryGradePortalStore portalStore = InMemoryGradePortalStore();
        await portalStore.write(GradePortal.hisQisLegacy);
        await pumpScreen(
          tester,
          const GradesScreen(),
          overrides: <Override>[
            gradesGatewayProvider.overrideWithValue(
              FakeGradesGateway(report: sampleReport('Legacy-Kurs')),
            ),
            gradeCredentialStoreProvider.overrideWithValue(store),
            gradePortalStoreProvider.overrideWithValue(portalStore),
            gradeCacheStoreProvider.overrideWithValue(
              InMemoryGradeCacheStore(),
            ),
          ],
        );
        await tester.pumpAndSettle();
        expect(find.byType(LegacyQisUnavailableScreen), findsOneWidget);

        for (int i = 0; i < 10; i++) {
          await tester.tap(find.byKey(LegacyQisUnavailableScreen.unlockArea));
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.pumpAndSettle();

        expect(find.byType(LegacyQisUnavailableScreen), findsNothing);
        expect(find.byType(GradesOverviewScreen), findsOneWidget);
      },
    );
  });
}
