# AGENTS.md — Verbindliche Regeln für die Arbeit an diesem Repository

Projekt: **Campus Köthen App** · Lizenz: **AGPL-3.0-only** · `Copyright © 2026 Leviora Studio and Jona Loreen Sommer`

Diese Datei ist für automatisierte und menschliche Beiträge gleichermaßen verbindlich.

---

## 1. Projektidentität — nicht verhandelbar

- Sichtbarer App-Name: **Campus Köthen**. Technische Kennungen: Android-`applicationId`
  `erikengler.campuskoethen` (Kotlin-Namespace `dev.erikengler.campuskoethen`), iOS-Bundle-ID
  `campus-koethen` (Widget `campus-koethen.CampusCalendarWidget`). Diese Store-Kennungen werden
  nicht geändert — eine neue Kennung wäre im Store eine neue App ohne Update-Pfad.
- Das Projekt ist **unabhängig und inoffiziell**. Es darf an keiner Stelle den Eindruck einer
  offiziellen Anwendung der Hochschule Anhalt erwecken.
- **Verboten:** Logos, Wappen, geschützte Markenassets, kopierte Designsysteme der Hochschule;
  Formulierungen wie „offizielle App“, „HSA-App“ oder „von der Hochschule“.
- **Erlaubt:** sachliche Nennung von Hochschul- und Einrichtungsnamen zur Quellen- oder
  Bereichszuordnung.
- Der Unabhängigkeitshinweis muss in Deutsch **und** Englisch in README, `docs/product/mvp.md`,
  dem About-Screen und den rechtlichen Seiten stehen. Kanonische Fassung:
  `apps/mobile/lib/l10n/app_de.arb` / `app_en.arb`, Schlüssel `aboutIndependenceNotice`.
- Die App wird von Erik Engler, handelnd unter „Leviora Studio“, entwickelt und über die App
  Stores bereitgestellt. Betreiberin des Campus-Backends und Herausgeberin der redaktionellen
  Inhalte ist die **Studierendenschaft der Hochschule Anhalt**, Körperschaft des öffentlichen
  Rechts, vertreten durch den Sprecherrat des Studierendenrates. Die Hochschule Anhalt selbst
  bleibt von beiden Rollen getrennt; Campus Köthen ist keine offizielle Hochschul-App.

## 2. Systemgrenzen — Architekturverstöße sind Blocker

1. Öffentliche, redaktionelle und allgemeine Campusdaten laufen **ausschließlich** über die
   Campus API unter `/v1`. Kein direkter Zugriff auf Strapi, `meine-mensa.de` oder `anny.co` aus
   der App; Links auf anny im Browser zu öffnen bleibt erlaubt.

   **Eng begrenzte, ausdrücklich beschlossene Ausnahme (nur diese):** Persönliche, besonders
   sensible Dienste dürfen aus Datenschutzgründen **direkt** vom Gerät an den jeweiligen
   offiziellen Anbieter angebunden werden, damit weder Campus-Backend noch Strapi Zugangsdaten
   oder personenbezogene Inhalte erhalten. Aktuell sind das **genau sechs**:
   - der **Studenten-Mailclient** → direkt zu `mail.hs-anhalt.de` (IMAPS/SMTP; ausschließlich für
     die authentifizierte Empfängersuche EWS `ResolveNames` am festen HTTPS-Endpunkt
     `https://mail.hs-anhalt.de/EWS/Exchange.asmx`, kein Autodiscover und keine beliebigen
     EWS-Operationen; sowie ausschließlich nach ausdrücklichem Opt-in lesender
     Exchange-Kalenderzugriff über exakt denselben Endpunkt). Der EWS-Kalender darf nur Betreff,
     Beginn, Ende, Ganztags-/Absagestatus und Ort des eigenen Standardkalenders abfragen; keine
     Bodies, Teilnehmerlisten, Schreiboperationen oder Redirects. Termine bleiben im regulären
     Betrieb flüchtig im Arbeitsspeicher und werden ausschließlich lokal mit den anderen
     Kalenderquellen vereinigt. Sie dürfen weder in den persistenten Homescreen-Widget-Payload
     noch in geplante Betriebssystem-Benachrichtigungen gelangen. Nur ein vom Nutzer bewusst
     ausgelöster ICS-Export darf die aktuell geladenen Termine an ein vom Nutzer gewähltes Ziel
     übergeben;
   - der **Notenspiegel** → direkt und **nur** zu genau dem Host des Portals, auf dem das
     jeweilige Konto eingerichtet wurde. Die Hochschule Anhalt betreibt zwei Prüfungsportale
     parallel; jedes hat seine EIGENE, getrennte Host-Allowlist (kein gemeinsamer Pool):
     `https://service.ssc.hs-anhalt.de` (HIS-QIS, Bestandsportal) und
     `https://sscportal.ssc.hs-anhalt.de` (HISinOne, neueres Portal und Standard). Welches Portal
     ein Konto nutzt, wird bei der Einrichtung einmalig ermittelt (`docs/grades.md`
     „Portalwahl", HISinOne zuerst) und lokal gespeichert. Altkonten ohne gespeicherte Wahl
     verwenden weiterhin HIS-QIS.
     Notenübersicht und ihre bis zu drei festen PDF-Druck-Buttons bleiben auf HISinOne verfügbar.
     Der PDF-Abruf beginnt ausschließlich auf dem Portal unter `/qisserver/rds?state=docdownload`
     und darf von dort auf denselben Pfad und Zustand auf der separaten Origin
     `https://untrust-sscportal.ssc.hs-anhalt.de` weitergeleitet werden. Der Downloadpfad hat
     eine eigene geordnete Allowlist. Eine unbekannte Portalstruktur liefert einen
     klassifizierten Fehler. Änderungen am Hochschul-Datensatz sind ausgeschlossen;
   - die **Moodle-Integration** (Kurse, Materialien, Aufgaben, Ankündigungen, Deadlines) →
     direkt und **nur** zu `https://moodle.hs-anhalt.de`. Kein Moodle-Token, keine Kurs-,
     Aufgaben-, Abgabe-, Ankündigungs- oder Deadline-Daten dürfen ein Campus-Köthen-Backend
     erreichen. Die Integration ist lesend; der **einzige** Schreibaufruf ist
     `mod_forum_add_discussion_post` für eine vom Nutzer bewusst gesendete Forenantwort
     (Klartext, nur wenn Moodle die Antwortberechtigung meldet; Details `docs/moodle.md`). Der quellenübergreifende Kalender führt Stundenplan (Campus API),
     Moodle-Deadlines und optional Exchange-Termine **ausschließlich lokal auf dem Gerät**
     zusammen.
   - der **Nextcloud-Dateiexplorer** → direkt und **nur** zur exakten Origin
     `https://cloud.hs-anhalt.de`. Die Anmeldung erfolgt ausschließlich über Nextcloud Login Flow
     v2 im Systembrowser; Campus Köthen erhält und übermittelt dabei nie das zentrale
     Hochschulpasswort. Das ausgegebene App-Passwort, `loginName` und die für WebDAV ermittelte
     Nutzer-ID liegen ausschließlich im gerätegebundenen Keychain/Keystore. Verzeichnislisten und
     geladene Dateien bleiben flüchtig im Arbeitsspeicher und werden nicht in Hive,
     SharedPreferences oder einem Campus-Backend gespeichert. Erlaubt sind nur Login Flow v2,
     die OCS-Abfrage des eigenen Benutzerprofils, der Widerruf des eigenen App-Passworts sowie
     WebDAV-Aufrufe unter `/remote.php/dav/files/{eigene Nutzer-ID}`. Schreibzugriffe sind eng
     begrenzt auf bewusst ausgelöste Uploads über den Dateipicker ohne stilles Überschreiben
     und bestätigtes Löschen;
     ein Ordner-DELETE muss ausdrücklich auf die rekursive Wirkung hinweisen. Nach separater
     Bestätigung darf die OCS-Share-API einen nur lesbaren öffentlichen Link (`shareType=3`,
     `permissions=1`) erzeugen. Der Link bleibt flüchtig, wird nie geloggt oder persistiert und
     darf nur an das OS-Share-Sheet übergeben werden. Keine Umbenennungen, Verschiebungen,
     Hintergrundmutationen oder frei konfigurierbaren Nextcloud-Server. Für **„Kontaktkarten“**
     darf der Dateizugang nach separater Bestätigung eine verkleinerte Kopie ohne Kamerametadaten
     im eigenen Unterordner `/.Campus App/Freigegebene Bilder` anlegen und einen öffentlichen
     Nur-Lese-Link mit bestätigtem Ablaufdatum drei Kalendertage später erzeugen. Für ältere
     Kopien gilt der aufgezeichnete Pfad `/Campus Koethen Kontaktbilder` bei Widerruf und Löschung. Ausschließlich dieser Link
     darf in den QR-Code. Empfänger dürfen das Bild nach einem bewussten Tipp anonym über die
     erlaubten öffentlichen Pfade derselben Origin laden und Link und Bild geschützt mit der
     Kontaktkarte speichern. Die App speichert die nötigen Angaben für Widerruf und Löschung
     geschützt und kontogebunden. Sie darf nur die hierfür angelegten Kopien nach bestätigtem
     Widerruf oder beim App-Start nach Ablauf beziehungsweise nach einem fehlgeschlagenen Vorgang
     entfernen. Campus-Backend, Strapi, Telemetrie und Protokolle erhalten weder Bild noch Link.
     `−` versucht den
     serverseitigen Widerruf und löscht die lokale Berechtigung auch dann verifiziert, wenn der
     Server nicht erreichbar ist. Details: [`docs/nextcloud.md`](docs/nextcloud.md).
   - **Feedback** → direkt an die öffentliche API des Gremiensystems des Studierendenrats.
     Feedback kann einen Namen und persönliche Angaben im Text enthalten. Die API-Basisadresse
     kommt aus `REQUESTS_BASE_URL`, muss **HTTPS** sein und bildet eine exakte Origin-Allowlist.
     **Neue Finanzanträge** werden im Browser über das öffentliche Antragsportal gestellt.
     Die App kann bereits lokal gespeicherte Vorgänge weiterhin anzeigen. Ein zurückgegebener
     **Statuslink ist ein Geheimnis** und wird verschlüsselt lokal gespeichert. Er darf nicht
     geloggt, gemeldet, kopiert, geteilt oder in eine App-Route aufgenommen werden. Nur eine
     bewusste Aktion öffnet einen zuvor gegen die konfigurierte Origin geprüften Statuslink
     im Browser. Quittungs- und Dokumentlinks werden gleich behandelt. Der native Statusabruf
     sendet den Link als JSON-Body eines `POST`. Details: [`docs/requests.md`](docs/requests.md).
   - **Nextcloud Talk (Chats: Community-Gruppen und Direktchats mit Personen)** → direkt und
     **nur** zur exakten Origin `https://cloud.hs-anhalt.de`. Anmeldung ausschließlich über Nextcloud Login Flow v2 im
     Systembrowser, mit eigenem, vom Dateiexplorer getrennten App-Passwort; das zentrale
     Hochschulpasswort erhält die App nie. App-Passwort und `loginName` liegen ausschließlich im
     gerätegebundenen Keychain/Keystore (im Hintergrund lesbar, `first_unlock_this_device`).
     Erlaubt sind Login Flow v2, `cloud/user`, `cloud/capabilities`, der Widerruf des eigenen
     App-Passworts, die Talk-Endpunkte unter `/ocs/v2.php/apps/spreed/api/{v1,v4}`, die
     Personensuche `core/autocomplete/get`, die Notifications-API
     `/ocs/v2.php/apps/notifications/api/v2/notifications` sowie für bewusst gesendete Dateien
     ein WebDAV-Upload unter `/remote.php/dav/files/{eigene Nutzer-ID}/Talk` und die Freigabe in
     die Unterhaltung (`shareType=10`). Für den **eigenen Status** sind zusätzlich genau die
     Pfade der Nextcloud-App `user_status` unter `/ocs/v2.php/apps/user_status/api/v1/`
     erlaubt: `user_status` (lesen), `user_status/status`, `user_status/message`,
     `user_status/message/custom`, `user_status/message/predefined` und `predefined_statuses`;
     nie die Statusliste aller Personen oder der Status einer bestimmten anderen Person. Den
     Status der Person in einem Direktchat liefert ausschließlich Talks Raumliste
     (`includeStatus=true`). Status bleiben nur im Arbeitsspeicher und gelangen nicht in den
     Cache. Keine Redirects mit Zugangsdaten. Die Abschnitte der
     Chatliste sind Talks eigene Schlagworte (`…/api/v4/tags`, `…/api/v4/room/{token}/tags`) und
     liegen beim Konto auf der Instanz. Chat-Inhalte, Unterhaltungslisten und Schlagworte liegen
     auf dem Gerät nur im verschlüsselten `hive_ce`-Cache.
     **Kein Talk-Inhalt, keine Mitgliedschaft, keine Talk-Kennung außer dem redaktionellen
     `joinUrl` und keine Talk-Zugangsdaten erreichen ein Campus-Köthen-Backend oder Strapi.**
     Benachrichtigungen entstehen nur nach ausdrücklichem Opt-in durch einen lokalen
     Hintergrundabruf ohne Push-Dienst (ADR-0001, Nachtrag vom 05.12.2026). `−` widerruft das
     App-Passwort serverseitig und löscht die lokalen Daten der Talk-Integration. Für
     **„Kontaktkarten“** darf die eigene vom aktuell verbundenen Talk-Konto gelieferte Nutzer-ID
     freiwillig im QR-Code stehen. Empfänger dürfen sie als unbestätigtes Kontaktfeld geschützt
     auf dem Gerät speichern. Ausschließlich ein bewusst ausgelöster Direktchat über
     `startDirectChat(userId)` sendet sie an die feste Hochschul-Nextcloud. Scannen und
     Speichern lösen keinen Chat und keine Nachricht aus. Details:
     [`docs/community-groups.md`](docs/community-groups.md).
     Für diese Ausnahmen gilt: **kein** Backend-Proxy, **keine** serverseitige Speicherung, **kein**
     Analytics-/Logging-Umweg. Zugangsdaten nur im Keychain/Keystore, sensible Inhalte nur
     verschlüsselt lokal. Dies ist **keine** allgemeine Erlaubnis für beliebige direkte
     Drittanbieterzugriffe — jede weitere Ausnahme muss hier ausdrücklich ergänzt werden.

   Die optionale zentrale `UniversityIdentity` ist eine lokale Eingabehilfe für E-Mail,
   Moodle und Noten. Hochschul-E-Mail-Adresse, Benutzername und Passwort liegen nach
   bestätigter Speicherung und erfolgreicher Prüfung durch mindestens einen Dienst im
   gerätegebundenen Keychain/Keystore. E-Mail verwendet die Adresse, Moodle und Noten
   verwenden den Benutzernamen. Vorhandene Zugangsdaten mit nur einem Identifikator behalten
   genau dieses Feld. Nextcloud verwendet unabhängig davon den Browser-basierten Login
   Flow v2. `+` verbindet einen einzelnen Dienst, `−` löscht nur dessen Zugang und Cache.
   Eine Passwortänderung derselben Identität verbindet ihre vorhandenen Dienste neu. Bei einem
   Kontowechsel erfordern diese Dienste eine erneute ausdrückliche Verbindung. Beim
   vollständigen Löschen werden zuerst die Dienste und zuletzt die zentrale Identität gelöscht.
   Zugangsdaten gehören nicht in SharedPreferences, Hive, öffentlichen Riverpod-State,
   Campus API, Logs oder Telemetrie.

   **Öffentliche Google-Kalender** sind dagegen **öffentliche** Campusdaten und laufen bewusst über
   den **öffentlichen** Backend-Pfad: Der Campus-Worker liest die in Strapi gepflegte öffentliche
   Freigabe, konstruiert daraus **selbst** den festen öffentlichen ICS-Feed
   (`https://calendar.google.com/calendar/ical/{ID}/public/basic.ics`), lädt und normalisiert ihn
   und speichert die Termine in PostgreSQL; die App liest sie über die Campus API. **Kein** Google
   API Key, **kein** Google-OAuth, **kein** Google-SDK, **keine** Anbindung persönlicher
   Google-Konten. Die App ruft den ICS-Feed **nie** direkt ab. Feed-URL, ETag, `lastContentHash`
   und `ownerContact` bleiben backendintern. Die öffentliche Google-Kalender-ID ist kein
   eigenständiges DTO-Feld; sie darf ausschließlich innerhalb serverseitig erzeugter
   `googleOpenUrl`- beziehungsweise `src`-Parameter an die App gelangen, weil die Links zum Öffnen
   in Google ohne sie nicht funktionieren. Die Zusammenführung mit dem Stundenplan (Campus API)
   den Moodle-Deadlines sowie optionalen Exchange-Terminen (direkt) geschieht weiterhin
   **ausschließlich lokal** in Flutter. Details:
   [`docs/public-calendars.md`](docs/public-calendars.md).

   **Selbst erstellte, versionierte Assets** sind von dieser Regel nicht berührt: Kartengeometrie
   und der daraus generierte Raumkatalog (`packages/campus-map` → `apps/mobile/assets/maps`) liegen
   als geprüfte Dateien **im Repository** und werden mit der App gebündelt. Sie werden zur Laufzeit
   **nie** über das Netz geladen, nie aus Strapi bezogen und nie aus einer fremden Quelle
   nachgeladen. Das ist **keine** Erlaubnis, öffentliche Drittanbieterdaten direkt in die App zu
   holen — solche Daten laufen weiterhin ausnahmslos über die Campus API. Raumbezeichnungen und
   redaktionelle Raumtexte sind genau solche Daten und kommen daher über `/v1/rooms`.
   Reale Gebäudepläne dürfen erst nach geklärter Herkunft, Bearbeitungs- und
   Veröffentlichungsberechtigung aufgenommen werden. Details: [`docs/campus-map.md`](docs/campus-map.md).

2. Das Backend liest Strapi **ausschließlich** über dessen REST-API mit einem serverseitigen
   Read-only-Token. Kein direkter Zugriff auf Strapi-Tabellen, keine gemeinsame Prisma-Verbindung.
3. Redaktionelle Inhalte leben in Strapi. Importierte Mensadaten und Sync-Zustände leben in der
   operativen PostgreSQL-Datenbank. Getrennte Datenbanken, getrennte Rollen.
4. Die Strapi-Adresse wird über `STRAPI_BASE_URL` konfiguriert.
5. DEV und PROD unterscheiden sich **nur** durch Environment/Secrets, nie durch Quellcode.
6. Strapi stellt **keine** unauthentifizierte Content-API bereit. Das Plugin `users-permissions`
   ist bewusst nicht installiert; dadurch existiert keine versehentlich freischaltbare Public
   Role. Die Campus API nutzt ein eigenes minimales Read-only-Token. Wird das Plugin wieder
   aufgenommen, muss erneut eine Laufzeitprüfung der Public Role eingeführt werden; der Test
   `apps/cms/test/no-public-role-plugin.test.ts` schützt diese Grenze.

## 3. Sicherheit

- **Niemals** reale Tokens, Passwörter, SSH-Schlüssel oder private Kontaktdaten in Code, Tests,
  Fixtures, Images, Commits, CI-Logs oder Dokumentation.
- `.env` ist ignoriert; gepflegt wird ausschließlich `.env.example` mit Platzhaltern.
- App, Campus API, Worker und Strapi erzeugen keine Anwendungs-, Zugriffs- oder Sync-Metrik-Logs. Strapi-Telemetrie und Docker-Logpersistenz bleiben deaktiviert.
- CORS kommt aus dem Environment. Keine Wildcard in Produktionskonfiguration.
- PostgreSQL wird nie öffentlich gebunden.
- Container laufen als **non-root**.
- Drittanbieter-Actions in GitHub Actions werden auf vollständige Commit-SHAs gepinnt.
- Kein automatisches Deployment, kein SSH aus CI, keine Server-Secrets im Repository.

## 4. Datenintegrität

- Externe Antworten werden **immer** explizit validiert, bevor sie verarbeitet werden: in den
  TypeScript-Diensten gegen Zod-Schemas, in Flutter über die typisierten Parser und Validatoren
  der jeweiligen Integration.
- Eine leere, ungültige oder fehlgeschlagene Drittantwort **löscht niemals** den letzten
  erfolgreichen Datenbestand. Dieser Punkt ist durch Tests abgesichert.
- Geldwerte sind `Decimal`, niemals `float`.
- Upserts laufen über stabile Quell-IDs (`sourcePlanId`), nicht über zusammengesetzte Heuristiken.
- `food.image_url` wird **weder gespeichert noch ausgeliefert**. Es werden keine Mensabilder verwendet.

## 5. Inhalte und Urheberrecht

- Die Redaktion schreibt eigene Beiträge oder eigene Zusammenfassungen **mit Quellenlink**.
  Keine vollständige Übernahme fremder Texte.
- Nur eigene oder nachweislich freigegebene Bilder.
- Keine erfundenen Personen, Telefonnummern, E-Mail-Adressen oder offiziellen Aussagen — auch
  nicht in Seeds, Fixtures oder Tests. Demo-Daten werden **eindeutig als Demo markiert**.
- Fixtures aus Drittquellen werden anonymisiert.

## 6. Internationalisierung

- Unterstützte Locales: `de`, `en`. Standard und Fallback: `de`.
- Flutter: `gen_l10n` mit ARB-Dateien. **Keine sichtbaren UI-Texte im Dart-Code hardcodieren.**
- Strapi: offizielle i18n-Funktionen. Stabile Slugs/IDs laufen nicht pro Locale auseinander.
- Campus API: `locale=de|en`, optional `Accept-Language`. Antwort-Metadaten enthalten
  `requestedLocale`, `resolvedLocale` und `translationFallback`.
- **Externe Mensa-Gerichtsnamen werden niemals maschinell übersetzt.** Liefert die Quelle nur
  Deutsch, bleibt der Quelltext erhalten und wird transparent als Fallback markiert.
  API-eigene Labels (Mensanamen, Preisgruppen, Marker, Fehlertexte) sind zweisprachig.

## 7. Technische Standards

- TypeScript **strict**. Kein `any` ohne begründeten, kommentierten Ausnahmefall.
- Node.js 26.x, repositoryweit exakt über `.node-version` und `.nvmrc` gepinnt. pnpm-Workspace
  mit Lockfile; `--frozen-lockfile` in CI.
- Öffentliche DTOs leaken **keine** Strapi-Internas (`data`, `attributes`, `documentId`,
  `populate`-Metadaten) und keine internen Fremd-IDs wie WebUntis-IDs, `location_id` oder eine
  Google-Kalender-ID als eigenständiges Feld. Einzige Ausnahme mit Talk-Kennung ist, analog zur
  `googleOpenUrl`, das redaktionelle Feld `joinUrl` (`https://cloud.hs-anhalt.de/call/<token>`)
  der Community-Kennzeichnungen unter `/v1/community/group-flags`.
- Query-Parameter werden validiert und begrenzt (insbesondere `pageSize` und Datumsbereiche).
- Flutter: Riverpod, go_router, dio, `hive_ce` für den Inhaltscache.
  `SharedPreferences` **nur** für kleine skalare Einstellungen — kein JSON-Großspeicher.
- Design-Tokens sind zentral und typisiert. **Keine verstreuten Hexwerte in Screens.**

## 8. Arbeitsweise

- **TDD für fachlichen Code:** fehlschlagenden Test schreiben → Fehler real bestätigen →
  minimal implementieren → grün machen → refaktorieren.
- Integrationstests, Benchmarks und destruktive Prisma-Operationen laufen **ausschließlich** gegen
  eine ausdrücklich konfigurierte, isolierte temporäre PostgreSQL-Datenbank — niemals gegen die
  lokale Entwicklungsdatenbank. Temporäre Testdatenbanken werden nach der Prüfung entfernt.
- Kleine, verständliche Commits pro abgeschlossenem Arbeitsschritt.
- Keine Force-Pushes, kein Rebase veröffentlichter Historie.
- Nichts als erledigt melden, was nicht real ausgeführt und verifiziert wurde.
- Vor einem Push müssen alle lokal ausführbaren Gates aus dem README grün sein.

## 9. Barrierefreiheit

- Ausreichende Kontraste in Light **und** Dark Theme.
- Dynamische Schriftgrößen, Screenreader-Semantics, große Touch-Ziele (>= 48dp).
- Zustände werden **nie** ausschließlich über Farbe unterschieden.

## 10. Bekannte offene technische Entscheidungen

Diese Platzhalter dürfen nicht durch erfundene Werte ersetzt werden. Die vollständige und
aktuelle Liste aller organisatorischen, rechtlichen, datenquellenbezogenen und technischen
Release-Gates steht in `README.md` und `docs/product/mvp.md`:

- SMTP · Offsite-Backups

Geklärt sind die PROD-Domains: Campus API `https://campus-koethen-api.sturahsa.de`, Strapi
`https://koethen-cms.sturahsa.de`, Antragsportal (`REQUESTS_BASE_URL`) `https://antrag.sturahsa.de`.
Sie bleiben Build- beziehungsweise Deployment-Environment und werden nicht als Konstanten in den
Quellcode übernommen.
