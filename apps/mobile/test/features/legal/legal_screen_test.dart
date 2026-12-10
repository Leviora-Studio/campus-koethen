// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:io';

import 'package:campus_koethen/core/locale/locale_mode.dart';
import 'package:campus_koethen/features/legal/presentation/legal_screen.dart';
import 'package:campus_koethen/l10n/l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/pump_app.dart';

Future<AppLocalizations> _l10n(Locale locale) =>
    AppLocalizations.delegate.load(locale);

void _smallPhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(320, 568);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  test('German legal copy identifies the responsible entities', () async {
    final AppLocalizations l10n = await _l10n(AppLocales.german);

    expect(l10n.imprintProviderBody, contains('Erik Engler'));
    expect(l10n.imprintProviderBody, contains('Leviora Studio'));
    expect(l10n.imprintProviderBody, contains('Gartenstraße 29C'));
    expect(l10n.imprintProviderBody, contains('erik@leviora.studio'));
    expect(l10n.imprintProviderBody, contains('+49 151 10481071'));
    expect(l10n.imprintDevelopmentBody, contains('Jona Loreen Sommer'));
    expect(
      l10n.imprintDevelopmentBody,
      contains('Jona Loreen Sommer ist nicht Teil von Leviora Studio.'),
    );
    expect(
      l10n.imprintBackendBody,
      contains('Studierendenschaft der Hochschule Anhalt'),
    );
    expect(l10n.imprintBackendBody, contains('Körperschaft'));
    expect(l10n.imprintBackendBody, contains('stura@hs-anhalt.de'));
    expect(l10n.imprintEditorialBody, contains('Vorsitzender'));
    expect(l10n.imprintEditorialBody, contains('Bernburger Straße 55'));
    expect(l10n.imprintCopyrightBody, contains('Erik Engler'));
    expect(l10n.imprintCopyrightBody, contains('Jona Loreen Sommer'));
  });

  test('privacy copy covers every implemented processing path', () async {
    final AppLocalizations de = await _l10n(AppLocales.german);
    final AppLocalizations en = await _l10n(AppLocales.english);

    for (final AppLocalizations l10n in <AppLocalizations>[de, en]) {
      expect(l10n.privacyHostingBody, contains('Hostinger International Ltd.'));
      expect(l10n.privacyHostingBody, contains('hostinger.com/legal/dpa'));
      expect(l10n.privacyGradesBody, contains('service.ssc.hs-anhalt.de'));
      expect(l10n.privacyGradesBody, contains('sscportal.ssc.hs-anhalt.de'));
      expect(l10n.privacyMoodleBody, contains('moodle.hs-anhalt.de'));
      expect(l10n.privacyRequestsBody, contains('antrag.sturahsa.de'));
      expect(l10n.privacyRightsBody, contains('stura@hs-anhalt.de'));
      expect(l10n.privacyCanteenCardBody, contains('NFC'));
      expect(l10n.privacyCommunityBody, contains('cloud.hs-anhalt.de'));
      expect(l10n.privacyCommunityBody, contains('Talk'));
    }

    expect(de.privacyEngagementBody, contains('Installationskennung'));
    expect(en.privacyEngagementBody, contains('installation identifier'));
    expect(de.privacyHostingBody, contains('Deutschland'));
    expect(en.privacyHostingBody, contains('Germany'));
    expect(de.privacyHostingBody, contains('2021/914'));
    expect(en.privacyHostingBody, contains('2021/914'));
    expect(de.privacyScopeBody, contains('Gartenstraße 29C'));
    expect(en.privacyScopeBody, contains('Gartenstraße 29C'));
    expect(de.privacyBackendStorageBody, contains('deaktiviert'));
    expect(en.privacyBackendStorageBody, contains('disables'));
    expect(de.privacyBackendStorageBody, contains('Strapi'));
    expect(en.privacyBackendStorageBody, contains('Strapi'));
    expect(de.privacyLocalBody, contains('Art. 6 Abs. 1 Buchst. b DSGVO'));
    expect(de.privacyLocalBody, contains('Sitzungscookies'));
    expect(en.privacyLocalBody, contains('Article 6(1)(b) GDPR'));
    expect(en.privacyLocalBody, contains('session cookies'));
    expect(de.privacyExternalServicesBody, contains('keine Analyse-'));
    expect(en.privacyExternalServicesBody, contains('no analytics'));
    // Community groups (Nextcloud Talk): own app password, revoked on
    // disconnect; encrypted cache; flags via the Campus API; no push.
    expect(de.privacyCommunityBody, contains('App-Passwort'));
    expect(de.privacyCommunityBody, contains('widerrufen'));
    expect(de.privacyCommunityBody, contains('verschlüsselt'));
    expect(de.privacyCommunityBody, contains('Feedback-Funktion'));
    expect(en.privacyCommunityBody, contains('app password'));
    expect(en.privacyCommunityBody, contains('revoke'));
    expect(en.privacyCommunityBody, contains('encrypted'));
    expect(en.privacyCommunityBody, contains('feedback feature'));
    expect(de.privacyNotificationsBody, contains('Push-Dienst'));
    expect(en.privacyNotificationsBody, contains('push service'));
  });

  // Audit of 10 December 2026: each line pins a statement that used to
  // contradict the code.
  test('privacy copy matches the audited behaviour', () async {
    final AppLocalizations de = await _l10n(AppLocales.german);
    final AppLocalizations en = await _l10n(AppLocales.english);

    // The file explorer creates no public links (AGENTS.md §2).
    expect(de.privacyNextcloudBody, contains('keine öffentlichen Links'));
    expect(de.privacyNextcloudBody, isNot(contains('Teilen-Menü')));
    expect(en.privacyNextcloudBody, contains('no public links'));
    expect(en.privacyNextcloudBody, isNot(contains('share sheet')));
    // The installation identifier travels while posts are shown.
    expect(de.privacyEngagementBody, contains('anzeigt'));
    expect(de.privacyEngagementBody, contains('nicht mehr veröffentlicht'));
    expect(en.privacyEngagementBody, contains('shows posts'));
    expect(en.privacyEngagementBody, contains('no longer published'));
    // The one Moodle write and the token that stays valid at Moodle.
    expect(de.privacyMoodleBody, contains('Forenantwort'));
    expect(de.privacyMoodleBody, contains('nicht bei Moodle widerrufen'));
    expect(en.privacyMoodleBody, contains('forum reply'));
    expect(en.privacyMoodleBody, contains('not revoked at Moodle'));
    // Grades: both portals at setup, a 24-hour gate, the grade alert.
    expect(de.privacyGradesBody, contains('24 Stunden'));
    expect(en.privacyGradesBody, contains('24 hours'));
    expect(de.privacyNotificationsBody, contains('Noten'));
    expect(en.privacyNotificationsBody, contains('grades'));
    // The Talk category is called "Chats" and covers every chat.
    expect(de.privacyNotificationsBody, contains('„Chats“'));
    expect(de.privacyNotificationsBody, isNot(contains('Gruppen-Chats')));
    expect(en.privacyNotificationsBody, contains('“Chats”'));
    expect(en.privacyNotificationsBody, isNot(contains('Group chats')));
    // Talk sets the read marker on its own.
    expect(de.privacyCommunityBody, contains('Lesemarkierung'));
    expect(en.privacyCommunityBody, contains('read marker'));
    // Mail changes the server beyond deleting.
    expect(de.privacyMailBody, contains('als gelesen'));
    expect(en.privacyMailBody, contains('as read'));
    // The widget payload carries an internal identifier, not a label.
    expect(
      de.privacyCalendarHomeWidgetBody,
      isNot(contains('neutrale Terminbezeichnungen')),
    );
    expect(en.privacyCalendarHomeWidgetBody, isNot(contains('neutral event')));
    // Sharing writes a temporary plaintext copy.
    expect(de.privacyLocalBody, contains('temporäre Kopie'));
    expect(en.privacyLocalBody, contains('temporary copy'));
  });

  // Art. 13(1)(b) GDPR: the student body is a public body and names the
  // contact details of its data protection officer.
  test('privacy copy names the data protection officer', () async {
    final AppLocalizations de = await _l10n(AppLocales.german);
    final AppLocalizations en = await _l10n(AppLocales.english);

    for (final AppLocalizations l10n in <AppLocalizations>[de, en]) {
      expect(
        l10n.privacyDataProtectionOfficerBody,
        contains('Florian Steglich'),
      );
      expect(
        l10n.privacyDataProtectionOfficerBody,
        contains('Bernburger Straße 55'),
      );
      expect(
        l10n.privacyDataProtectionOfficerBody,
        contains('florian.steglich@student.hs-anhalt.de'),
      );
      // The university's own officer is a different body.
      expect(
        l10n.privacyDataProtectionOfficerBody,
        isNot(contains('dsb@hs-anhalt.de')),
      );
    }
    expect(de.privacyDataProtectionOfficerTitle, 'Datenschutzbeauftragter');
    expect(en.privacyDataProtectionOfficerTitle, 'Data protection officer');
  });

  test('verbatim legal documents repeat the app copy word for word', () async {
    final AppLocalizations de = await _l10n(AppLocales.german);
    final AppLocalizations en = await _l10n(AppLocales.english);
    final Map<String, AppLocalizations> documents = <String, AppLocalizations>{
      '../../docs/legal/datenschutz-impressum-app-wortlaut.md': de,
      '../../docs/legal/privacy-legal-notice-app-verbatim-en.md': en,
    };

    for (final MapEntry<String, AppLocalizations> document
        in documents.entries) {
      final String text = File(document.key).readAsStringSync();
      final AppLocalizations l10n = document.value;
      for (final String body in <String>[
        l10n.privacyLastUpdated,
        l10n.legalLastUpdated,
        l10n.privacyScopeBody,
        l10n.privacyDataProtectionOfficerBody,
        l10n.privacyBackendBody,
        l10n.privacyBackendStorageBody,
        l10n.privacyHostingBody,
        l10n.privacyLocalBody,
        l10n.privacyCalendarHomeWidgetBody,
        l10n.privacyUniversityAccessBody,
        l10n.privacyMailBody,
        l10n.privacyGradesBody,
        l10n.privacyMoodleBody,
        l10n.privacyNextcloudBody,
        l10n.privacyCommunityBody,
        l10n.privacyContactCardBody,
        l10n.privacyRequestsBody,
        l10n.privacyEngagementBody,
        l10n.privacyCanteenCardBody,
        l10n.privacyNotificationsBody,
        l10n.privacyExternalServicesBody,
        l10n.privacyProvisionBody,
        l10n.privacyRightsBody,
        l10n.privacyChangesBody,
        l10n.aboutIndependenceNotice,
        l10n.imprintProviderBody,
        l10n.imprintDevelopmentBody,
        l10n.imprintBackendBody,
        l10n.imprintEditorialBody,
        l10n.imprintCopyrightBody,
      ]) {
        expect(text, contains(body), reason: document.key);
      }
    }
  });

  testWidgets('imprint remains reachable with large text', (
    WidgetTester tester,
  ) async {
    _smallPhone(tester);
    await pumpScreen(
      tester,
      const LegalScreen(page: LegalPage.imprint),
      textScaler: const TextScaler.linear(2),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.text('Urheberrecht'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Urheberrecht'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('privacy page shows the data protection officer', (
    WidgetTester tester,
  ) async {
    await pumpScreen(tester, const LegalScreen(page: LegalPage.privacy));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Datenschutzbeauftragter'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Datenschutzbeauftragter'), findsOneWidget);
    expect(find.textContaining('Florian Steglich'), findsOneWidget);
  });
}
