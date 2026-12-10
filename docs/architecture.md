# Architektur

Campi Anhalt App · `AGPL-3.0-only` · Copyright © 2026 Leviora Studio and Jona Loreen Sommer

---

## 1. Überblick

Die App nutzt **zwei streng getrennte Datenpfade**. Welcher Pfad gilt, entscheidet allein die
Sensibilität der Daten.

### 1.1 Pfad 1 — öffentliche und redaktionelle Daten über das Backend

```text
      Redaktion / Herausgeber
                │ HTTPS (Admin-Panel)
                ▼
        ┌───────────────────┐        ┌──────────────────────┐
        │  Strapi 5 (CMS)   │───────►│  campus_cms_<env>    │
        │  apps/cms         │        │  Rolle: campus_cms   │
        └───────────────────┘        └──────────────────────┘
                │
                │ REST /api/*  ·  serverseitiges Read-only-Token
                │ (nur Backend → Strapi, nie App → Strapi)
                ▼
        ┌───────────────────┐        ┌──────────────────────┐
   ┌───►│  Campus API       │───────►│  campus_app_<env>    │
   │    │  apps/backend     │        │  Rolle: campus_app   │
   │    │  NestJS + Prisma  │        └──────────────────────┘
   │    └───────────────────┘                   ▲
   │ HTTPS /v1                                  │ Prisma
   │                                 ┌──────────────────────┐
┌──┴─────────────┐                   │  Campus Worker       │
│ Flutter        │                   │  apps/backend        │
│ apps/mobile    │                   │  dist/worker.js      │
│ iOS / Android  │                   └──────────────────────┘
└────────────────┘                              │ HTTPS
                                                ├──► meine-mensa.de/api/food_plans
                                                │      alle 2 h
                                                ├──► hsa.webuntis.com  (öffentliche View-API)
                                                │      WEBUNTIS_ENABLED, Default false
                                                ├──► calendar.google.com  (öffentlicher ICS-Feed)
                                                │      PUBLIC_CALENDAR_ENABLED, Default false
                                                └──► b.anny.co  (Hochschulsport, öffentliche Liste)
                                                       alle 6 h, SPORTS_ENABLED, Default true
```

### 1.2 Pfad 2 — persönliche Dienste direkt vom Gerät

```text
┌────────────────┐
│ Flutter        │──HTTPS/IMAPS/SMTP──► mail.hs-anhalt.de           E-Mail + EWS-Kalender (opt-in, lesend)
│ apps/mobile    │──HTTPS─────────────► service.ssc.hs-anhalt.de    HIS-QIS direkt
│                │──HTTPS─────────────► sscportal.ssc.hs-anhalt.de  HISinOne-Notenspiegel
│                │──HTTPS─────────────► moodle.hs-anhalt.de         Moodle-Webservice (lesend)
│                │──HTTPS─────────────► cloud.hs-anhalt.de          Nextcloud Login Flow / WebDAV · Talk (OCS)
│                │──HTTPS─────────────► REQUESTS_BASE_URL           Gremiensystem (Feedback/Status)
└────────────────┘
        │
        └── Zugangsdaten/Token: Keychain / Keystore · Inhalte: verschlüsselter lokaler Cache
```

Diese sechs Dienste laufen **bewusst am Backend vorbei**, damit weder Campus API noch Strapi noch
Worker jemals Zugangsdaten oder persönliche Inhalte erhalten. Es sind **genau sechs** ausdrücklich
beschlossene Ausnahmen — jede weitere muss in [`../AGENTS.md`](../AGENTS.md) §2 ergänzt werden.

Besonderheiten, die aus dem Diagramm allein nicht hervorgehen:

- Der **Notenspiegel** ermittelt HISinOne oder HIS-QIS beim Einrichten. Bestehende Konten
  bleiben auf ihrem Portal mit einer getrennten Host-Policy ([grades.md](grades.md)).
- Der **Antrags- und Feedbackdienst** ist als einziger der sechs **nicht nutzerauthentifiziert**.
  Ausschlaggebend ist hier der Inhalt statt der Anmeldung: Feedback kann einen Namen und persönliche
  Angaben im Text tragen. Der zurückgegebene **Statuslink ist ein Geheimnis** und der einzige Zugang
  zum Vorgang. Neue Finanzanträge stellt die Person im Browser; die App sendet dafür nichts
  ([requests.md](requests.md)).
- **Nextcloud** übernimmt das zentrale Hochschulpasswort nicht. Die App startet Login Flow v2 im
  Systembrowser und speichert nur das danach ausgegebene, widerrufbare App-Passwort im
  Keychain/Keystore. Dateien und Verzeichnislisten bleiben ohne Offline-Cache im Arbeitsspeicher
  ([nextcloud.md](nextcloud.md)).
- **Nextcloud Talk** (Community-Gruppen) nutzt denselben Host, aber ein eigenes, über einen
  getrennten Login Flow v2 ausgegebenes App-Passwort unter dem Präfix `talk.*`. Unterhaltungen,
  Nachrichten und lokale Ordner liegen nur in der verschlüsselten Box `campus_talk_cache_v1`. Die
  Campus API liefert ausschließlich Standorte, Kategorien, Regeln und Kennzeichnungen über
  `joinUrl`; sie erfährt nie, wer welcher Gruppe angehört ([community-groups.md](community-groups.md)).

Die optionale `UniversityIdentity` hält E-Mail-Adresse, Benutzername und Passwort
im gerätegebundenen Keychain/Keystore. E-Mail verwendet die Adresse, Moodle und Noten
den Benutzernamen. Die Anmeldung findet dienstbezogen statt. Nextcloud nutzt Login Flow v2
im Browser. Der öffentliche Controller-State enthält nur den Status der lokalen Speicherung.

Die Zusammenführung von Stundenplan (Pfad 1), öffentlichen Kalendern (Pfad 1), Moodle-Deadlines
und optionalen persönlichen Exchange-Terminen (Pfad 2) im Kalender-Tab geschieht
**ausschließlich lokal auf dem Gerät**. Kein Server sieht die kombinierte Ansicht. EWS wird nur
nach ausdrücklichem Opt-in angesprochen; die Termine bleiben im Arbeitsspeicher und gelangen in
keinen Inhaltscache. Weil Homescreen-Widgets und geplante Betriebssystem-Benachrichtigungen ihre
Payloads persistieren, erhalten sie keine Exchange-Inhalte. Einen ICS-Export oder ein Teilen der
zusammengeführten Termine gibt es nicht.

Das URL-Schema `campuskoethen://` existiert nur für den Kalender-Widget-Link
`campuskoethen://calendar?homeWidget=1`. Jede Website (iOS) und jede App (Android) kann eine
solche URL öffnen. Deshalb wählt nur dieser Link einen Screen: Jede andere URL von außen öffnet
den eingestellten Startbereich statt eines Formulars, eines Chats oder der Einstellungen. Auf Android
erhält der Router keine URL von außen (`flutter_deeplinking_enabled=false`); den Widget-Start
liest `home_widget` aus dem Intent.

## 2. Harte Systemgrenzen

Verstöße gegen diese Regeln sind Blocker, keine Stilfragen.

| #   | Grenze                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| --- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| G1  | Für öffentliche und redaktionelle Daten spricht Flutter **ausschließlich** mit der Campus API unter `/v1`. Kein direkter Zugriff auf Strapi, `meine-mensa.de`, WebUntis, den ICS-Feed oder `anny.co`; Links öffnet die App im Browser.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| G2  | Das Backend liest Strapi **ausschließlich** über dessen REST-API mit einem serverseitigen Read-only-Token. Kein Zugriff auf Strapi-Tabellen.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| G3  | Redaktionelle Inhalte liegen in Strapi. Importierte Mensa-, Stundenplan- und Kalenderdaten sowie Sync-Zustände liegen in `campus_app_<env>`.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| G4  | CMS und operative Daten nutzen **getrennte Datenbanken und getrennte Rollen**. Keine Rolle hat Zugriff auf beide.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| G5  | Strapi stellt **keine** unauthentifizierte Content-API bereit. Das Plugin `users-permissions` ist **nicht installiert**: es gibt damit weder eine Public Role noch eine Berechtigungstabelle, in der jemand versehentlich ein Leserecht aktivieren könnte. Jede `/api/*`-Route antwortet ohne gültigen API-Token mit `401`. Die Campus API nutzt ein eigenes minimales Read-only-Token; API-Tokens liefert Strapi-Core, nicht dieses Plugin. Wird das Plugin je wieder aufgenommen, entsteht erneut eine Public Role, deren Rechte in der Datenbank liegen und für CI unsichtbar sind — dann braucht G5 wieder eine Laufzeitprüfung. `apps/cms/test/no-public-role-plugin.test.ts` schlägt genau in diesem Moment fehl. |
| G6  | Die Strapi-Adresse ist nie eine Quellcode-Konstante — ausschließlich `STRAPI_BASE_URL`.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| G7  | Umgebungsunterschiede entstehen **nur** durch Environment/Secrets, nie durch Quellcode oder Branches.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| G8  | Öffentliche DTOs leaken keine Strapi-Internas (`data`, `attributes`, `documentId`, `meta.pagination` der Quelle) und keine Fremd-IDs (WebUntis-IDs, `location_id`, Google-Kalender-ID).                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| G9  | PostgreSQL wird nie öffentlich gebunden.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| G10 | Persönliche Dienste laufen **direkt** vom Gerät zum offiziellen Anbieter: Mail, Notenspiegel (HISinOne und HIS-QIS), Moodle, Nextcloud, Nextcloud Talk (Community-Gruppen) sowie Anträge/Feedback. **Kein** Backend-Proxy, **keine** serverseitige Speicherung, **kein** Logging-Umweg.                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| G11 | Für die Direktdienste gilt: nur HTTPS bzw. implizites TLS, feste Host-Allowlist **je Dienst und je Prüfungsportal** (kein gemeinsamer Pool), Redirects auf fremde Hosts werden abgelehnt, Zertifikatsprüfung nie deaktiviert, kein Certificate-Pinning. Die Origin-Prüfung umfasst Schema, Host, Port und schließt `userInfo` aus.                                                                                                                                                                                                                                                                                                                                                                                      |
| G12 | Zugangsdaten, Token und der Statuslink der Anträge liegen **ausschließlich** im Keychain/Keystore beziehungsweise verschlüsselt lokal; persönliche Inhalte einschließlich hochgeladener Nachweise nur **verschlüsselt** lokal. Nie in `SharedPreferences` oder einer unverschlüsselten Box.                                                                                                                                                                                                                                                                                                                                                                                                                             |
| G13 | Quellenübergreifende Zusammenführung im Kalender geschieht **ausschließlich lokal** in Flutter. Kein Server sieht die kombinierte Ansicht.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              |

## 3. Komponenten

### 3.1 `apps/cms` — Strapi 5 Community

- TypeScript, Draft & Publish für Posts, offizielle i18n-Plugin-Funktionen für `de`/`en`.
- Content-Types: `channel`, `tag`, `location`, `post`, `contact-area`, `contact-person`,
  `public-calendar`, `room`.
- `location` (Standort) ist optional an `channel` und `public-calendar`; ein Channel und sein
  Kalender müssen denselben Standort haben (`src/editorial/channel-location-guard.ts`). Die
  Campus API liefert ihn an Kanälen und Kalendern aus und listet die aktiven Standorte unter
  `/v1/locations`.
- `room` ist technische Referenzdatenhaltung: katalogverwaltete Felder gehören
  `packages/campus-map` und sind serverseitig gegen normale Bearbeitungswege geschützt,
  redaktionelle Felder und Kontaktrelationen bleiben editierbar
  ([campus-map.md](campus-map.md)).
- Slugs sind **nicht** lokalisiert und unique — das ist ein eigenes CI-Gate, damit der stabile
  Bezeichner nicht pro Locale auseinanderläuft.
- Uploads im persistenten Volume unter `/opt/app/public/uploads`. Ausgeliefert werden sie **nicht**
  direkt an die App, sondern über `GET /v1/media/uploads/:filename` der Campus API — die App spricht
  nie mit Strapi (G2), und der lokale Provider veröffentlicht ohnehin nur relative URLs. Der
  Endpunkt lässt ausschließlich Bilder aus genau diesem Verzeichnis durch.
- Upload-Grenzen (`apps/cms/config/plugins.ts`): `sizeLimit` ist **explizit** gesetzt
  (`UPLOAD_SIZE_LIMIT_BYTES`, Default 12 MiB wie die Obergrenze des Medien-Proxys der Campus API;
  größere Dateien kämen nie in der App an) — ohne den Wert gilt der Plugin-Default von 1 GB pro
  Datei gegen ein Volume ohne Quota. `plugin.upload.security.allowedTypes`/`deniedTypes` wird
  serverseitig durchgesetzt (Inhaltsprüfung über die ersten 4100 Bytes); das ist gegen die
  installierte Strapi-Version durch `apps/cms/test/upload-security.test.ts` belegt, nicht nur
  angenommen. `image/svg+xml` steht **explizit** auf der Deny-Liste: `image/*` würde es sonst
  matchen, und Uploads werden von derselben Origin wie das Admin-Panel ausgeliefert.
  Bekannte Grenze: die Inhaltsprüfung erkennt Textformate nicht, eine SVG-Datei mit `.png`-Namen
  wird daher als `image/png` angenommen und auch so ausgeliefert — als Bild, nicht als Dokument.
- Rollen: Redaktion (ohne Publish), Herausgeber (mit Publish), Super-Admin separat.
  Für den Start genügt ein manuell angelegter Super-Admin; SMTP folgt später.
- Health: `GET /_health`.

### 3.2 `apps/backend` — Campus API + Worker

Eine Codebasis, zwei Einstiegspunkte:

| Einstiegspunkt | Start                 | Aufgabe                                                                                                                                 |
| -------------- | --------------------- | --------------------------------------------------------------------------------------------------------------------------------------- |
| API            | `node dist/main.js`   | HTTP-Server auf `0.0.0.0:3000`                                                                                                          |
| Worker         | `node dist/worker.js` | Zeitgesteuerte Synchronisierung: Mensa, Stundenplan, Kalender, Hochschulsport; nächtliches Aufräumen der Reaktionen gelöschter Beiträge |

Module:

```text
src/
  config/            typisierte, validierte Konfiguration (Zod), einmalig beim Boot geprüft
  common/            Locale-Auflösung, Fehlerfilter, Pagination,
                     Query-Validierung, Content-Block-Sanitizer
  modules/
    health/          /health/live, /health/ready
    strapi/          gekapselter StrapiClient (Timeout, Retry, typisierte Fehler)
    posts/           /v1/posts/*
    contacts/        /v1/contact-areas/*
    canteen/         /v1/canteens/*, Sync-Service, meine-mensa-Client + Zod-Schema
    timetable/       /v1/timetable/*, Sync-Service, WebUntis-Client + Zod-Schema
    public-calendar/ /v1/calendars/*, Katalog- und Event-Sync, ICS-Client + RFC-5545-Parser,
                     Google-Freigabelink-Validierung
    rooms/           /v1/rooms/*, Raumkatalog aus Strapi, RoomReference für Kontakte
    locations/       /v1/locations, Standort-Mapping und `location`-Filter für Kanäle/Kalender
    sports/          /v1/sports, Sync-Service, anny-Client + Zod-Schema, Zuordnung über Namen
  cli/               administrative Kommandos: OpenAPI erzeugen, Mensen seeden,
                     Mensa-, Stundenplan- und Hochschulsport-Sync manuell auslösen
  main.ts            API-Bootstrap
  worker.ts          Worker-Bootstrap
```

Der Worker läuft als **eigener Container** aus demselben Image. Er teilt sich die Datenbank mit der
API, aber nicht den Prozess — ein Sync-Fehler kann die API nicht blockieren. Jeder Job hat einen
eigenen Overlap-Guard; Mensa, Stundenplan, Kalender und Hochschulsport sind unabhängig voneinander
schaltbar.

Ein abgeschalteter Bereich bekommt gar keinen Job. Alle Cron-Ausdrücke werden schon beim Start
gegen dasselbe Format geprüft, das der Worker nutzt; ein Tippfehler bricht den Start mit dem Namen
der Variablen ab (nie mit ihrem Wert). Bei `SIGTERM`/`SIGINT` startet der Worker keinen neuen Lauf
mehr, lässt laufende Jobs bis zu 25 s zu Ende laufen (Compose gewährt 30 s) und schließt die
Datenbankverbindung erst danach. Läufe, die trotzdem `running` geblieben sind (Absturz, Kill),
schließt der nächste Start als `failed` mit Klassifikation `interrupted`.

Die Sync-Läufe sind die einzige Diagnose (es gibt keine Logs). Der Worker löscht einmal pro Nacht
(`SYNC_RUN_RETENTION_CRON`, Standard `50 3 * * *`) Läufe, die älter als
`SYNC_RUN_RETENTION_DAYS` (Standard 30) sind. Der jüngste erfolgreiche Lauf jeder Quelle bleibt
unabhängig vom Alter erhalten, weil die API `lastSuccessfulSyncAt` und beim Stundenplan das
bestätigte Fenster aus ihm liest.

### 3.3 `apps/mobile` — Flutter

Feature-first, Riverpod für State, go_router für Navigation, dio als HTTP-Client:

```text
lib/
  core/
    theme/           typisierte Design-Tokens, Light- und Dark-Theme, Kontrastprüfung
    network/         Dio-Client, API-Konfiguration via --dart-define, typisierte Fehler
    cache/           hive_ce-Repositories, Stale-Metadaten, verschlüsselte Box
    prefs/           SharedPreferences für kleine Skalare
    documents/       geteilter Dokument-Viewer (Bild, PDF, Text) + OS-Teilen
    links/           SafeLinkLauncher (nur https/mailto/tel)
    locale/          Locale-Modus und Formatierung
  l10n/              ARB-Dateien de/en (gen_l10n)
  features/
    news/  canteen/  contacts/  settings/  about/  legal/    Pfad 1, über die Campus API
    timetable/                                               Pfad 1, serverseitig schaltbar
    campusmap/                                               Pfad 1 (Namen) + lokales Asset (Geometrie)
    sports/                                                  Pfad 1, Hochschulsport; Buchung nur
                                                             per Link auf anny im Browser
    calendar/                                                lokale Zusammenführung + öffentliche Kalender
    mail/  grades/  moodle/                                  Pfad 2, direkt vom Gerät
    todos/                                                   rein lokal, ohne Netz
    notifications/                                           lokale Benachrichtigungsplanung,
                                                             ohne Netz und ohne Push-Dienst
                                                             ([adr/0001](adr/0001-push-benachrichtigungen.md))
    requests/                                                Pfad 2, direkt an das Gremiensystem
                                                             (Anträge, Feedback, Statusabruf —
                                                             [requests.md](requests.md))
    more/                                                    Hub für alles, was nicht angeheftet ist
```

Navigation: **vier frei wählbare Module plus ein festes „Mehr"**, jedes mit eigenem
Navigationsstack. Bei einer Neuinstallation voreingestellt sind **Start · News · Chats · E-Mail ·
Mehr**; die ersten vier sind in den Einstellungen austauschbar und per Drag-and-drop sortierbar.
Installationen aus der Zeit vor „Start", die nie eine eigene Leiste gespeichert haben, behalten
**News · Kalender · Mensa · E-Mail**; „Start" steht für sie unter „Mehr". Die App öffnet immer auf
dem ersten Tab der Leiste.

**Start** (`lib/features/start/`) ist eine Übersicht aus vier Bausteinen, die sich ein- und
ausblenden und umsortieren lassen: Shortcuts in bis zu acht frei gewählte Bereiche (am Griff
sortierbar), „Heute" (was
heute im Kalender noch ansteht), „Mensa heute" (die heutigen Gerichte der gewählten Mensa nach den
eigenen Filtern) und „Ungelesen & Aufgaben" (ungelesene E-Mails im lokalen Posteingangs-Cache,
Chats mit Neuem, offene Aufgaben — jede Zeile einzeln wählbar). Start liest ausschließlich, was die
Bereiche selbst schon halten — dieselben Provider wie deren eigene Bildschirme; es lädt und
speichert nichts eigenes außer der Anordnung (drei kurze Listen in den Einstellungen).

Woraus diese Navigation besteht, entscheidet **ein** typisierter Modulkatalog
(`lib/app/app_modules.dart`): Storage-ID, Route, voller und kurzer Titel, Icons, Kategorie,
Sortierung und ob ein Modul anheftbar ist. Bottom Navigation, Navigationseinstellungen,
Onboarding, die Mehr-Ansicht und die Reparatur ungültiger gespeicherter Konfigurationen lesen
alle denselben Katalog — getrennt gepflegte Listen würden genau so lange übereinstimmen, bis
jemand eine davon vergisst.

Die Mehr-Ansicht wird daraus abgeleitet: Was angeheftet ist, erscheint dort **nicht** zusätzlich;
alles andere steht unter seiner kanonischen Kategorie (**Studium**, **Campus**, **App**).
Jeder Bereich ist anheftbar, auch Kontaktkarten und Einstellungen. Nur „Über die App" nicht: Es
gehört zum Block „Rechtliches" am Ende von „Mehr" neben Impressum und Datenschutz. Gespeichert
werden ausschließlich die vier stabilen Modul-IDs in ihrer Reihenfolge; unbekannte IDs, Duplikate
oder eine falsche Anzahl werden beim Lesen repariert, sodass keine Konfiguration ein Modul
unerreichbar machen kann.

`API_BASE_URL` wird über `--dart-define` als exakte HTTPS-Origin ohne Pfad, Query oder Fragment
gesetzt. Jede Loopback-Adresse, einschließlich lokalem HTTP, erfordert zusätzlich das
ausdrückliche `ALLOW_LOCAL_API=true`; Release- und Profile-Builds verweigern sie immer. Die Strapi-URL gelangt
**nie** in die App.

Die Direktdienste sind jeweils hinter einem Port gekapselt (`MailGateway`, `GradesGateway`,
`MoodleRepository`). UI und Riverpod-Controller kennen **keine** `enough_mail`-, Dio-, Cookie-
oder HTML-Typen — das hält die Fremdbibliothek austauschbar und die Tests frei von echten
Netzaufrufen.

Beim Mailcache ist `MailCacheStore` der Port. `EncryptedMailCache` serialisiert Kopfzeilen,
Inhalte, Adressindex und optionale Anhangbytes über den gemeinsamen Kryptobaustein in eine
eigene verschlüsselte Box. `MailCacheManager` verantwortet Aktivierung,
Memory-only-Degradation, Altcache-Entfernung, Write-Fence und verifizierten Wipe.
`MailLocalDataCoordinator` koordiniert Cache, Credentials und den persistenten Lösch-Intent vor
Kontowiederherstellung und Account-Entfernung. Damit bleiben Mailtransport, Cache-Lebenszyklus und
Sitzungs-State getrennte Verantwortlichkeiten.

Die **lokale Benachrichtigungsplanung** (`features/notifications`) folgt demselben Port-Muster.
`NotificationPlanner` ist eine reine Funktion: Sie bekommt die Kandidaten der Kategorien, die
Einstellungen, den Berechtigungsstatus, „jetzt" und die Gerätezeitzone und liefert den
**vollständigen Sollzustand** — nie ein Delta. `NotificationScheduler` überträgt diesen Zustand
serialisiert (`cancelAll()`, dann neu einplanen) an den einzigen Ort, der
`flutter_local_notifications` kennt: `data/local_notification_gateway.dart`. Aktualisieren,
Ersetzen und Stornieren haben deshalb keinen eigenen Codepfad — ein abgesagter Termin wird beim
nächsten Lauf schlicht nicht mehr erzeugt.

Wann neu geplant wird, steht in **keiner** Auslöserliste: `notificationCandidatesProvider` liest
die Quellen und Einstellungen als Provider, sodass Riverpod nach jedem erfolgreichen Abruf und
jeder Präferenzänderung von selbst neu plant. Nur was kein App-Zustand ist — Rückkehr in den
Vordergrund, Zeitzonenwechsel, Tageswechsel, Sprachwechsel — behandelt `NotificationHost`.
Kein Netzaufruf, kein Hintergrundcode, kein Gerätetoken und kein serverseitiger Datensatz sind
beteiligt. Details und Gerätematrix: [notifications.md](notifications.md).

### 3.4 `packages/campus-map`

Kanonischer Kartenkatalog, SVG-Validator und Generator der gebündelten Flutter-Kartenassets.
Dependency-frei wie `packages/openapi`. Die Ausgabe ist deterministisch und wird committet; ein
CI-Gate erkennt Drift zwischen Quelle und generiertem Asset. Details:
[campus-map.md](campus-map.md).

### 3.5 `packages/openapi`

Der aus den NestJS-DTOs erzeugte, versionierte OpenAPI-Vertrag. Er ist das gemeinsame Artefakt
zwischen Backend und Flutter und wird in CI gegen den Code geprüft.

### 3.6 Direktintegrationen (Pfad 2)

Sechs geräteseitige Integrationen ohne jede Backend-Beteiligung. Jede hat ein eigenes Dokument mit
Bedrohungsmodell, Sicherheitszusagen und manueller Testcheckliste.

| Dienst           | Ziel                                                                                                                                                                                                                                                                                                                                      | Transport                                           | Umfang                                                                                                                                                                                                                                                                                                                                                                                                                                                                 | Doku                               |
| ---------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------- |
| Studenten-Mail   | `mail.hs-anhalt.de`                                                                                                                                                                                                                                                                                                                       | IMAPS 993, SMTP 587 mit Pflicht-STARTTLS; EWS HTTPS | Mail lesen, suchen, antworten, senden; Ordner/Anhänge; nach Opt-in persönlichen Standardkalender ausschließlich lesen                                                                                                                                                                                                                                                                                                                                                  | [student-mail.md](student-mail.md) |
| Notenspiegel     | `sscportal.ssc.hs-anhalt.de`; für einen erzeugten HISinOne-Nachweis zusätzlich nur `sscportal.ssc.hs-anhalt.de/qisserver/rds?state=docdownload`, das per Redirect zweistufig auf die separate Origin `untrust-sscportal.ssc.hs-anhalt.de` desselben Pfads/Zustands weiterleitet (enge Pfad-/Parameter-Prüfung auf genau diese zwei Hosts) | HTTPS, HTML-/JSF-Parsing (keine offizielle API)     | Jedes Konto greift auf sein ausgewähltes Portal zu. HIS-QIS verwendet ausschließlich `service.ssc.hs-anhalt.de`. Auf HISinOne zusätzlich **nur lesend**: die drei festen Bescheinigungs-Druck-Buttons direkt auf der Notenübersichtsseite (volle Formularabgabe, kein AJAX) sowie eine eigene Seite „Studienservice" mit mehreren Tabs: Bescheinigungsübersicht/-abruf, Personendaten/Kontaktdaten, Studiengangsübersicht — dieselben Zugangsdaten, kein zweiter Login | [grades.md](grades.md)             |
| Moodle           | `moodle.hs-anhalt.de`                                                                                                                                                                                                                                                                                                                     | HTTPS, Moodle-Webservice (REST)                     | Kurse, Materialien, Aufgaben, Ankündigungen, Deadlines; bewusst gesendete Forenantworten                                                                                                                                                                                                                                                                                                                                                                               | [moodle.md](moodle.md)             |
| Nextcloud        | `cloud.hs-anhalt.de`                                                                                                                                                                                                                                                                                                                      | HTTPS, Login Flow v2, OCS und WebDAV                | Browser-Anmeldung mit widerrufbarem App-Passwort; Ordner/Download, gestreamter Upload ohne Überschreiben, bestätigtes Löschen, keine Freigaben aus dem Dateiexplorer; kein persistenter Dateicache                                                                                                                                                                                                                                                                     | [nextcloud.md](nextcloud.md)       |
| Anträge/Feedback | `REQUESTS_BASE_URL` (Build-Environment, **nie** Quellcode-Konstante, **muss** HTTPS sein)                                                                                                                                                                                                                                                 | HTTPS, öffentliche JSON-API                         | Feedback einreichen und Status bestehender Vorgänge per `POST` abrufen. Finanzanträge öffnen im Browser; Entwürfe und Statuslink bleiben auf dem Gerät                                                                                                                                                                                                                                                                                                                 | [requests.md](requests.md)         |

Der Antragsdienst ist **nicht nutzerauthentifiziert**. Er steht hier trotzdem, weil die Begründung
dieselbe ist wie bei den übrigen Direktdiensten: Feedback kann einen Namen und persönliche Angaben
tragen, und der Statuslink eines Vorgangs ist ein Geheimnis — genau solche Daten sollen kein
Campi-Anhalt-Backend erreichen. Es gibt hier keine Sitzung zum Beenden — der entsprechende Weg heißt
daher „lokale Daten löschen" und nicht „abmelden".

Die Mensakartenprüfung startet erst nach einer Aktion in der App. Android nutzt
ISO-DEP und iOS Core NFC im Vordergrund. Von der letzten erfolgreichen Lesung
speichert die App den Saldo in Cent und die Uhrzeit verschlüsselt auf dem Gerät.
Die Kartenkennung und die Rohantwort werden weder gespeichert noch übertragen.

Gemeinsame, nicht verhandelbare Zusagen (G10–G12):

- Feste Host-Allowlist, vor **jedem** Request geprüft. Ein Redirect auf einen anderen Host oder auf
  Klartext wird abgebrochen — ein Token oder Cookie kann so nie an einen fremden Host gelangen.
- Zertifikats- und Hostname-Prüfung sind immer aktiv; es gibt nirgends ein „accept all certificates“.
- Zugangsdaten und Token wandern nie in Logs, Exceptions, `toString()` oder Fehlermeldungen.
  Fehler sind klassifizierte Aufzählungswerte mit lokalisierten Texten, ohne Rohdaten der Quelle.
- Kein Hintergrund-Polling. Solange die App aktiv ist, synchronisieren News alle 5 Minuten,
  Kalenderdaten alle 10 Minuten, Mail alle 10 Minuten, Moodle und Stundenplan stündlich sowie
  Kontakte täglich. Beim App-Start laufen diese Quellen ebenfalls an; News aktualisiert zusätzlich
  bei jedem Vordergrundwechsel, Kalender frühestens 10 Minuten nach dem letzten Versuch. Noten
  folgen weiterhin einer 24-Stunden-Regel. Moodle und Noten behalten Single-Flight und manuelle
  Übersteuerung.
- Das dienstbezogene `−` beziehungsweise „Verbindung und lokale Daten löschen“ entfernt die
  Credential-Kopie beziehungsweise den Token dieses Diensts, Cache, Cache-Schlüssel, Zeitstempel
  und den zugehörigen State logisch. Ein optionaler zentraler Hochschulzugang bleibt erhalten. Beim Mailkonto wird
  Erfolg erst nach bestätigter Abwesenheit der persistenten Artefakte gemeldet. Ein Teilfehler
  hält die Sitzung gesperrt und wird beim Retry oder nächsten Start fortgesetzt.
- „Hochschulzugang vollständig löschen“ ruft für alle verbundenen Dienste genau diese kanonischen
  Wipes auf, zusätzlich das Abmelden von Nextcloud Talk (eigener Login Flow, aber ebenfalls ein
  persönlicher Zugang). Erst wenn jeder erfolgreich war, wird die zentrale Identität zuletzt verifiziert
  gelöscht. Bei Teilfehlern bleiben erfolgreiche Dienst-Wipes bestehen, fehlgeschlagene Dienste
  werden benannt, und die zentrale Identität bleibt für den Retry erhalten.
- „Passwort für alle Dienste ändern“ aktualisiert die bestehenden Anmeldungen für E-Mail,
  Noten und Moodle. Jeder Dienst prüft das neue Passwort für das bereits verbundene Konto.
  Die App meldet fehlgeschlagene Anmeldungen einzeln. Der zentrale Schlüsselspeicher
  übernimmt das Passwort, sobald einer der zugehörigen Dienste es akzeptiert hat.
  Nextcloud verwendet weiterhin die Anmeldung im Browser.
- Die
  Anträge haben stattdessen ihre eigene Aktion **„Lokale Antragsdaten und Nachweise löschen“**
  (Einstellungen → Daten): sie entfernt Entwürfe, eingereichte Vorgänge, Anhänge und beide
  Verschlüsselungsschlüssel und meldet einen unvollständigen Lauf als solchen. Mit dem Statuslink
  geht dabei der **einzige** Zugang zu einem bereits eingereichten Vorgang verloren; die Aktion
  sagt das vor der Bestätigung.
- Der logische Wipe nimmt den App-Zugriff und verwirft den Cache-Schlüssel; er verspricht kein
  forensisches Secure Erase von Flash-Zellen, Betriebssystem-Snapshots oder Backups.

Die frühere HIS-QIS-Integration bleibt **inhärent fragil**, weil das Portal keine JSON-API anbietet
und über Spaltenüberschriften geparst wird. Sie ist deshalb nativ gesperrt; das alte Parser-Modul
wird nicht produktiv aufgerufen. Dasselbe gilt für die WebUntis-View-API in Pfad 1.

## 4. Datenhaltung

### 4.1 Trennung

| Datenbank          | Rolle        | Inhalt                                                            | Zugriff durch           |
| ------------------ | ------------ | ----------------------------------------------------------------- | ----------------------- |
| `campus_cms_<env>` | `campus_cms` | Strapi-Tabellen, redaktionelle Inhalte                            | nur Strapi              |
| `campus_app_<env>` | `campus_app` | importierte Mensa-, Stundenplan- und Kalenderdaten, Sync-Zustände | nur Campus API + Worker |

Redaktionelle Inhalte werden **nicht** in die operative Datenbank gespiegelt. Die API liest sie bei
Bedarf über Strapi. Die **einzige** Ausnahme ist der Katalog der öffentlichen Kalender: Er wird als
minimales operatives Read-Model gespiegelt, damit ein Kalender erst nach Validierung **und** erstem
erfolgreichen ICS-Sync erscheint und ein Strapi-Ausfall die öffentliche API nicht lahmlegt.

**Persönliche Daten aus Pfad 2 liegen in keiner dieser Datenbanken.** Es gibt weder Tabelle noch
Spalte für E-Mails, Noten, Moodle-Inhalte, Antragsentwürfe, hochgeladene Nachweise oder
Statuslinks — sie existieren ausschließlich auf dem Gerät.

### 4.2 Operatives Schema (Prisma)

Die Modelle nach fachlichen Gruppen. Vollständig: [`../apps/backend/prisma/schema.prisma`](../apps/backend/prisma/schema.prisma).

**Mensa**

```text
Canteen                 slug (unique), sourceLocationId (unique), displayName, campusLabel, active
Meal                    sourcePlanId (unique) ← Upsert-Schlüssel, canteenId, date, counterId,
                        isSprint, name, subtitle, extras[], ingredientCodes[],
                        sourceUpdatedAt, importedAt
MealPrice               mealId + group (unique), amount (Decimal) — jede Preisgruppe eine Zeile,
                        eine fehlende Gruppe ist eine fehlende Zeile, nie ein geschätzter Wert
IngredientDefinition    code (PK), labelDe, labelEn?, kind (ingredient | marker)
SyncRun                 source, canteenId?, startedAt, finishedAt, status, recordsReceived,
                        recordsUpserted, recordsRejected, errorMessage
```

**Stundenplan (WebUntis, öffentliche Ansicht)**

```text
TimetableContext        source + externalId (unique), Schuljahr, validFrom/validTo — die ID ist
                        dynamisch und wird zur Laufzeit gelesen, nie hartkodiert
TimetableGroup          source + externalId (unique), shortName, longName, department, active,
                        lastSeenAt — Deaktivierung erst nach vollständigem Erfolgslauf
TimetableEntry          source + externalKey (unique) ← Upsert-Schlüssel, startsAt/endsAt (UTC),
                        date, title, subjectCode, type, status, sourceStatus, teachers, rooms
TimetableEntryGroup     explizite n:m — ohne sie würde ein Gruppensync eine Stunde löschen,
                        die andere Gruppen noch besuchen
TimetableSyncRun        kind (context | groups | entries), status, bestätigtes Fenster, Zähler,
                        klassifizierter Fehlercode
```

**Öffentliche Kalender (öffentlicher Google-ICS-Feed)**

```text
PublicCalendar          slug (unique), googleCalendarId (nur serverseitig), Anzeigefelder,
                        operationalStatus, lastEtag/lastModified/lastContentHash,
                        lastSuccessfulSyncAt
PublicCalendarEvent     calendarId + occurrenceKey (unique), uid, recurrenceId, title,
                        description?, location?, startsAt/endsAt, allDay, status
PublicCalendarSyncRun   kind (catalog | events), status, Fenster, Zähler, redigierter Fehler
```

**Hochschulsport (öffentliche Liste auf anny)**

```text
SportsOffer             sourceResourceId (unique) ← Upsert-Schlüssel, sourceSlug, name,
                        kind (course | action | info), site?, card?, audience, priceStudents?,
                        priceStaff? (Decimal), active, lastSeenAt
SportsCard              sourceResourceId (unique), type (gym | flex | special), name, Preise
                        (Decimal), active, lastSeenAt
SportsSyncRun           status (success | failed | empty | partial), Zähler, klassifizierter
                        Fehlercode ohne Fremdtext
```

Durchgehende Regeln:

- Geldwerte sind `Decimal`, niemals `float`.
- `Meal.imageUrl` existiert **nicht** — die Bild-URL der Quelle wird bewusst nicht persistiert.
- Externe IDs werden gespeichert, damit Upserts stabil bleiben, aber **nie** ausgeliefert. Clients
  sehen ausschließlich Campus-UUIDs und Slugs.
- Roh-ICS wird **nie** gespeichert; `ATTENDEE`/`ORGANIZER` werden nicht einmal gelesen.
- Jede `*SyncRun`-Tabelle speichert nur Zähler und einen klassifizierten Fehler — nie Header, URLs,
  Rohdaten oder Personennamen.

### 4.3 Gerätelokale Speicher (Pfad 2 und lokale Funktionen)

| Daten                                                                              | Speicher                                                                                             |
| ---------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------- |
| Zugangsdaten Mail, Notenspiegel · Moodle-Token · Nextcloud-App-Passwort            | `flutter_secure_storage` (Keychain/Keystore)                                                         |
| Gewähltes Prüfungsportal des Notenkontos                                           | `flutter_secure_storage`                                                                             |
| Schlüssel der verschlüsselten Boxen (256 Bit, CSPRNG)                              | `flutter_secure_storage`                                                                             |
| Noten, Moodle-Inhalte                                                              | verschlüsselte `hive_ce`-Box                                                                         |
| Nextcloud-Verzeichnislisten und bewusst geladene Dateien                           | nur flüchtig im Arbeitsspeicher; kein persistenter Cache                                             |
| Talk-App-Passwort und Loginname (getrennt vom Dateizugang)                         | `flutter_secure_storage`, Präfix `talk.*`, im Hintergrund lesbar (`first_unlock_this_device`)        |
| Talk-Unterhaltungen, letzte Nachrichten, lokale Chat-Ordner, gemeldete Hinweis-IDs | verschlüsselte `hive_ce`-Box `campus_talk_cache_v1` (Schlüssel `talk.cache.key.v1`)                  |
| E-Mail-Kopfzeilen, begrenzte Inhalte, Adress-/Suchindex, optionale Anhänge         | verschlüsselte `hive_ce`-Box (Retention: 500 Header, 200 Bodies, 100 MiB)                            |
| Antragsentwürfe, eingereichte Vorgänge, **Statuslinks**                            | verschlüsselte `hive_ce`-Box `campus_requests_secure_v1` (Schlüssel `campus_requests_secure_key_v1`) |
| Frühere Antragsnachweise inkl. **Kopie des Studierendenausweises** (nur löschbar)  | verschlüsselte `hive_ce`-Box `campus_request_files_v1` (Schlüssel `campus_request_files_key_v1`)     |
| Aufgabenliste                                                                      | verschlüsselte `hive_ce`-Box `campus_todos_secure_v1` (Schlüssel `todos.key.v1`)                     |
| Gemerkte Events                                                                    | verschlüsselte `hive_ce`-Box `campus_saved_events_secure_v1` (Schlüssel `savedEvents.key.v1`)        |
| Eigene Chat-Hintergrundbilder                                                      | Dateien im App-Support-Ordner, unter iOS vom Gerätebackup ausgenommen                                |
| News, Kanäle, Kontakte, Mensadaten, Kalender-/Stundenplanfenster                   | `hive_ce` (Inhaltscache; 128 Einträge/20 MiB, Namespace-LRU, 90-Tage-Fenster-Retention)              |
| Kanal-Abos, Kalenderquellen einschließlich Exchange-Opt-in, Sprache, Theme, Mensa  | `SharedPreferences` (kleine Skalare)                                                                 |
| Benachrichtigungs-Opt-in und Kategorieschalter                                     | `SharedPreferences` (vier kleine Skalare)                                                            |
| NFC-Mensaguthaben und Kartenantwort                                                | **keine Persistenz**; nur flüchtig im Arbeitsspeicher der geöffneten Anzeige                         |

Alle Einträge — Zugangsdaten wie Box-Schlüssel — werden mit derselben, an genau einer
Stelle definierten Konfiguration abgelegt (`apps/mobile/lib/core/security/app_secure_storage.dart`).
Sie ist **gerätegebunden** (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`): nichts davon
gelangt in ein Gerätebackup oder den iCloud-Schlüsselbund und lässt sich auf einem anderen
Gerät wiederherstellen. Der Preis ist bewusst gewählt — beim Gerätewechsel werden die Konten
erneut angemeldet. Ein Test verhindert, dass eine einzelne Stelle wieder eigene Optionen setzt.

Aufgabenliste und gemerkte Events lagen bis Dezember 2026 in unverschlüsselten Boxen
(`campus_todos_v1`, `campus_saved_events_v1`), die unter iOS auch ins Gerätebackup gingen. Beim
ersten Öffnen kopiert die App sie in die verschlüsselten Boxen, markiert die Kopie und löscht die
alte Box; ein fehlgeschlagenes Löschen wird beim nächsten Öffnen nachgeholt, ohne erneut zu
kopieren (`apps/mobile/lib/core/cache/encrypted_user_box.dart`). Hive verschlüsselt nur Werte,
nicht die Schlüssel der Einträge: Gemerkte Events stehen deshalb unter einem HMAC-SHA-256 der
Event-Referenz mit einem zufälligen Salz, das selbst verschlüsselt in der Box liegt, und die Box
wird nach dem Umschlüsseln verdichtet, damit die alten Schlüssel aus der Datei verschwinden. Weil
der Boxschlüssel gerätegebunden ist, beginnen beide Listen nach der Wiederherstellung eines
iOS-Backups auf einem anderen Gerät leer. Eigene Chat-Hintergrundbilder sind unter iOS vor dem
ersten Bild vom Backup ausgenommen (`isExcludedFromBackup`); ohne diese Ausnahme speichert die App
kein Bild. Android erlaubt für die App ohnehin kein Backup.

Die Klartextregeln der Plattformen (iOS ATS, Android `usesCleartextTraffic=false`) gelten nur für
deren eigene Netzwerkschichten. dio und enough_mail verbinden sich über `dart:io`, das keine der
beiden Regeln erreicht. Jeder Client lehnt Klartext deshalb selbst ab, bevor etwas gesendet wird:
die Campus-API (außer zu diesem Gerät während der Entwicklung), die Exchange-Sitzung, Moodle,
Nextcloud, Talk, die Prüfungsportale, das Antragsportal und Mail. Die Tests dazu stehen in
`apps/mobile/test/core/network/cleartext_refusal_test.dart` und den dort genannten Dateien.

Die Android-Netzwerkkonfiguration der Release- und Profile-Builds
(`apps/mobile/android/app/src/main/res/xml/network_security_config.xml`) liegt versioniert im
Repository und erlaubt nur HTTPS gegen die Zertifizierungsstellen des Systems, ohne Ausnahme für
einzelne Hosts. Nur die Debug-Variante erlaubt HTTP zu diesem Rechner (`localhost`, `127.0.0.1`,
`10.0.2.2`). `apps/mobile/test/tool/android_network_security_config_test.dart` sichert beides ab.

Der Mailcache nutzt `campus_mail_cache_secure_v2`; sein gerätegebundener Schlüssel
`mail.cache.key.v2` liegt im Keychain/Keystore. Beim Upgrade wird der unverschlüsselte
Testcache `campus_mail_cache_v1` ungeöffnet und idempotent entfernt, nicht inhaltlich migriert.
Kann der Altcache nicht sicher entfernt oder der sichere Speicher nicht genutzt werden, degradiert
Mail auf Memory-only und erzeugt niemals eine unverschlüsselte Persistenz.

Der allgemeine Inhaltscache führt pro Dokument Namespace, Erstell- und Zugriffszeit. Beim Öffnen
der Box und nach erfolgreichen Schreibvorgängen werden ungültige Einträge, alte Bereichsfenster
und anschließend die am längsten nicht verwendeten Dokumente entfernt. Je
Stundenplan-/Kalender-Scope bleibt das jüngste erfolgreiche Fenster bei der Altersbereinigung
erhalten; eine einzelne Antwort, die das gesamte Bytebudget überschreitet, ersetzt keinen zuvor
nutzbaren Cacheeintrag.

Ein gewöhnlicher Cachefehler darf **nie** zum Absturz führen — er degradiert auf Memory-only oder
einen Netzabruf. Umgekehrt **löscht** eine leere, ungültige oder fehlgeschlagene Antwort **nie** den
letzten guten Stand.

## 5. Locale-Vertrag der Campus API

Priorität der Auflösung:

1. Query-Parameter `locale` (`de` | `en`) — höchste Priorität.
2. Header `Accept-Language`, sofern kein `locale`-Parameter gesetzt ist.
3. Standard `de`.

Ein **nicht unterstützter expliziter** `locale`-Parameter wird mit `400` abgelehnt. Ein nicht
unterstützter `Accept-Language`-Wert fällt still auf `de` zurück.

Jede inhaltliche Antwort trägt:

```json
{
  "meta": {
    "requestedLocale": "en",
    "resolvedLocale": "en",
    "translationFallback": false
  }
}
```

`translationFallback` ist `true`, sobald mindestens ein ausgeliefertes Feld aus der Fallback-Locale
stammt. Externe Mensa-Gerichtsnamen werden **nie** übersetzt; sie sind bei `locale=en` immer
Fallback und werden entsprechend markiert.

## 6. Resilienz der Synchronisierung

Alle drei Worker-Jobs folgen demselben Grundsatz: **eine leere, ungültige oder fehlgeschlagene
Fremdantwort löscht niemals den letzten erfolgreichen Datenbestand.** Aufgeräumt wird nur innerhalb
eines bestätigten Zeitfensters und nur nach einer erfolgreichen, nicht-leeren Antwort. Dieser Punkt
ist für jeden Job durch Integrationstests gegen eine echte Datenbank abgesichert.

### 6.1 Mensa

```text
Worker-Tick (CANTEEN_SYNC_CRON, Standard "0 */2 * * *")
   │
   ├─ SyncRun anlegen (status = running)
   ├─ HTTP GET mit Timeout und Retry mit exponentiellem Backoff
   │     └─ Fehler ⇒ SyncRun(failed) · KEIN Löschen bestehender Daten · Abbruch
   ├─ Antwort gegen Zod-Schema validieren
   │     └─ ungültig ⇒ SyncRun(failed) · KEIN Löschen · Abbruch
   ├─ location_id jedes Eintrags gegen die angefragte Mensa prüfen
   │     └─ Mismatch ⇒ Eintrag verwerfen und zählen
   ├─ leere data-Liste ⇒ SyncRun(empty) · KEIN Löschen · Abbruch
   └─ Upsert über sourcePlanId
         └─ Aufräumen NUR innerhalb des erfolgreich synchronisierten Zeitraums
            und NUR nach erfolgreicher, nicht-leerer Antwort
```

`lastSuccessfulSyncAt` ist der jüngste `SyncRun` mit `status = success`. `dataStale` ist `true`,
wenn dieser Zeitpunkt älter als `CANTEEN_STALE_AFTER_MINUTES` ist.

Davon getrennt läuft die optionale lokale NFC-Guthabenprüfung ohne Campus API und ohne Worker. Nach
der Auswahl von DESFire-Anwendung `5F8415` wird nur bei erfolgreichem Statuswort der Wert gelesen;
vier Nutzdatenbytes werden als vorzeichenbehafteter 32-Bit-Wert in Little Endian interpretiert und
in Tausendstel Euro dargestellt. Ein Protokoll-, Längen- oder Plausibilitätsfehler beendet den
Vorgang mit einem Fehlerzustand und erzeugt keinen scheinbaren Nullsaldo.

### 6.2 Stundenplan

Zwei getrennte Jobs, beide über `WEBUNTIS_ENABLED` schaltbar (Default `false`):

- **Gruppenkatalog** (`WEBUNTIS_GROUP_SYNC_CRON`, Default `0 2 * * *`) — eine Gruppe wird erst
  nach einem **vollständig** erfolgreichen Katalogimport deaktiviert, nie aufgrund eines Teillaufs.
  Derselbe Lauf pflegt transaktional die Semester↔Gruppen-Zuordnung für
  `GET /v1/timetable/periods`. Ein Schuljahr mit leerem Katalog (WebUntis listet das nächste
  Schuljahr Wochen, bevor es Klassen hat) wird übersprungen: Seine Gruppen und Zuordnungen bleiben
  unverändert, die übrigen Schuljahre werden trotzdem aktualisiert. Erst wenn kein Schuljahr eine
  Klasse liefert, endet der Lauf als `empty` und lässt den letzten guten Stand vollständig unangetastet.
- **Einträge** (`WEBUNTIS_ENTRY_SYNC_CRON`, Default `15 2 * * *`) — die öffentliche Ansicht
  verlangt inzwischen genau eine Klasse pro Request. Der Worker lädt die Klassen aller Schuljahre,
  die das Zeitfenster schneiden, und übernimmt die Ergebnisse erst nach einem vollständigen Lauf.
  Wegen der höheren Abrufzahl laufen Katalog und Einträge standardmäßig einmal täglich.

Die Schuljahres-IDs werden dynamisch aus `/schoolyears` gelesen, einschließlich kommender Semester.
Zeiten kommen als zonenlose
Wandzeit und werden beim Import nach UTC gerechnet — würde man sie roh speichern, verschöbe sich
jede Stunde. Unbekannte Vokabeln in `type`/`status` werden auf `unknown` abgebildet und brechen den
Import **nicht**.

Die App kann neben dem bewusst gewählten Hauptkurs bis zu zwölf weitere Studiengruppen oder
Gruppen mit einzeln gewählten Modulen abonnieren. Der Modulkatalog kommt aus bereits importierten
Campus-Zeilen über `GET /v1/timetable/modules`; die Auswahl bleibt lokal. Die App lädt die
Campus-UUID-Endpunkte der beteiligten Gruppen parallel, filtert Modul-Abos lokal, führt gemeinsame
Termine anhand der stabilen Eintrags-ID genau einmal zusammen und aggregiert alles ausschließlich
auf dem Gerät. Scheitert eine Zusatzgruppe, bleibt der Hauptstundenplan nutzbar; scheitert der
Hauptkurs, wird kein Zusatzplan irreführend als Hauptplan beschriftet. Die gemeinsame Obergrenze
von zwölf zusätzlichen Gruppen hält Netzwerk- und Cache-Aufwand auch bei Modul-Abos begrenzt.

### 6.3 Öffentliche Kalender

Zwei getrennte Jobs, beide über `PUBLIC_CALENDAR_ENABLED` schaltbar (Default `false`):

- **Katalog** — spiegelt validierte Strapi-Definitionen ins operative Read-Model. Eine fehlerhafte
  oder unvollständige Strapi-Antwort löscht den letzten gültigen Katalog nie. Google-Kalender
  werden auch ohne Kanal für den Website-Abruf übernommen; die App bietet weiterhin nur
  Kanal-Kalender an. Zugeordnete Kalender übernehmen die Kanalfarbe; ein zweiter Kalender
  am selben Kanal wird verworfen. Eigene Termine bleiben redaktionell in Strapi.
- **Events** — pro Kalender: ICS laden (bytebegrenzt) → validieren → parsen → im Zielfenster
  expandieren → **eine Transaktion** aus Upsert und Löschen ausschließlich im bestätigten Fenster.
  Der Job nutzt einen Worker-Pool mit höchstens vier parallelen Feeds, behält die deterministische
  Katalogreihenfolge bei und isoliert auch unerwartete Einzelfehler.

Bemerkenswerte Zustände:

| Fall                                | Verhalten                                                              |
| ----------------------------------- | ---------------------------------------------------------------------- |
| Gültiger leerer Feed                | erfolgreicher leerer Snapshot, **kein** Fehler                         |
| Unveränderter Hash / HTTP 304       | teure Parse-/Persistenzphase überspringen, Zeitstempel trotzdem setzen |
| Timeout, Netzfehler, 5xx, 429       | letzten Stand behalten, Kalender `stale`, weiter ausliefern            |
| Beschädigt, zu groß, Limit gerissen | keine destruktive Übernahme; `stale` bzw. `invalid` ohne Vorstand      |
| Freigabe entzogen (403, 404, 410)   | Status `revoked`/`unavailable`, Termine gelöscht, aus dem Katalog raus |

Der ICS-Client folgt **keinen** Redirects (3xx wird abgelehnt), konstruiert Scheme, Host und Pfad
selbst und nimmt **keine** Basis-URL aus Strapi oder dem Environment entgegen. Wiederholungsregeln
werden nur im Zielfenster expandiert, mit harten Obergrenzen pro Event und pro Lauf gegen
„recurrence bombs“. Details: [public-calendars.md](public-calendars.md).

Für jeden Feed entstehen strukturierte Betriebsmetriken zu Status, Gesamtlaufzeit, tatsächlich
empfangenen UTF-8-Bytes, Fehlerklasse und Datensatzanzahlen. Sie enthalten weder URL noch
Google-Kalender-ID, Slug oder Termininhalte; die interne Feed-Zuordnung verbleibt im Sync-Run.

### 6.4 Hochschulsport

Ein Job alle 6 Stunden und beim Start, über `SPORTS_ENABLED` schaltbar (Default `true`). Ein Lauf
liest alle Seiten der Liste und die Leistungen jedes Eintrags, ordnet sie über eine reine Funktion
zu und schreibt das Ergebnis in **einer Transaktion**.

| Fall                                          | Verhalten                                                               |
| --------------------------------------------- | ----------------------------------------------------------------------- |
| Erster Seitenabruf scheitert                  | `failed`, Bestand unverändert                                           |
| Seite oder Leistungen fehlen, Liste unstimmig | `partial`, Bestand unverändert                                          |
| Leere Liste                                   | `empty`, Bestand unverändert                                            |
| Vollständiger Lauf                            | Upsert über die anny-ID; Fehlende werden `active = false`, nie gelöscht |

Der Client folgt keinen Redirects, begrenzt jede Antwort in Bytes, wartet zwischen Anfragen und
beachtet `Retry-After`. `SportsSyncRun` speichert nur Zähler und einen Fehlercode. Details:
[sports.md](sports.md).

## 7. Betrieb

### 7.1 Container

| Image                                           | Port           | Health                                  | User     |
| ----------------------------------------------- | -------------- | --------------------------------------- | -------- |
| `ghcr.io/leviora-studio/campus-koethen/cms`     | `0.0.0.0:1337` | `GET /_health`                          | non-root |
| `ghcr.io/leviora-studio/campus-koethen/backend` | `0.0.0.0:3000` | `GET /health/live`, `GET /health/ready` | non-root |
| `postgres:16.16-alpine` (offiziell, gepinnt)    | intern         | `pg_isready`                            | —        |

Der Worker nutzt dasselbe Backend-Image mit abweichendem Startkommando. Zielplattform der
veröffentlichten Images: **ausschließlich `linux/amd64`**.

**Härtung:** Basis-Images (Node in beiden Dockerfiles, Postgres in Compose und CI) sind über den
Digest ihres Multi-Plattform-Index gepinnt, nicht nur über den Tag; Tag und Digest werden nur
gemeinsam geändert. Alle Dienste der Server-Compose-Dateien laufen mit `no-new-privileges`, ohne
Linux-Capabilities (`cap_drop: [ALL]`) und auf einem schreibgeschützten Root-Dateisystem. Schreiben
dürfen sie nur in ihre Volumes und in begrenzte `tmpfs`-Verzeichnisse: `/tmp` überall, zusätzlich
`/opt/app/.tmp` im CMS und das Socket-Verzeichnis von Postgres. Auch Postgres läuft von Anfang an
als Benutzer `postgres` (`user: postgres`) statt mit einem Root-Entrypoint und braucht damit keine
einzige Capability mehr; geprüft mit dem gepinnten Image auf einem frischen Volume und auf einem,
das noch mit Root-Entrypoint angelegt wurde (Daten bleiben erhalten). Geprüft mit der
Server-Compose-Datei und lokal gebauten Images: Erstinitialisierung und Neustart der Datenbank,
`db-init`, Migration, API, Worker, CMS mit Bild-Upload samt Bildvarianten, `rooms-sync --dry-run`
und der Testdaten-Dry-Run.

**Wie diese Images entstehen:** `.github/workflows/ci.yml` ruft
`.github/workflows/images.yml` erst auf, nachdem Backend, CMS, Flutter, Kartenpaket und
Security-Gates erfolgreich waren. Das Image wird zunächst nur in den Runner geladen und mit Trivy
auf alle nicht begründet ausgenommenen, behebbaren HIGH/CRITICAL-CVEs geprüft. Erst ein sauberer
Build wird mit SBOM und maximaler Build-Provenance nach GHCR veröffentlicht.

`main` erhält die Tags `main` und `sha-<voller Commit SHA>`. Ein Git-Tag erhält zusätzlich seinen
eigenen Namen, für diesen Release also `2.0.2`. Deployments verwenden ausschließlich den
unveränderlichen `sha-`-Tag; CI verbindet sich nie mit einem Server und deployt nichts.

### 7.2 Health-Semantik

- `/health/live` prüft **nur** den Prozess. Es darf nie durch eine Abhängigkeit fehlschlagen,
  sonst würde ein Datenbankausfall unnötige Container-Neustarts auslösen.
- `/health/ready` prüft kontrolliert und **mit Timeout** die Datenbank und die erreichbare
  Strapi-Instanz.
- Jeder Datenbankzugriff hat ein Zeitlimit für die Verbindung und für die einzelne Anweisung;
  API und Worker haben getrennte Werte. Details: [operations.md](operations.md), Abschnitt
  „Zeitlimits der Datenbank“.

### 7.3 Umgebungswechsel

```dotenv
# DEV
STRAPI_BASE_URL=https://cms-dev.<domain>
DATABASE_URL=postgresql://campus_app:<secret>@postgres:5432/campus_app_dev

# PROD
STRAPI_BASE_URL=https://cms.<domain>
DATABASE_URL=postgresql://campus_app:<secret>@postgres:5432/campus_app_prod
```

Kein manueller URL-Austausch in mehreren Dateien, kein umgebungsspezifischer Code.

### 7.4 Kante (Reverse Proxy)

Die Campus API ist öffentlich und unauthentifiziert. Ihre **Eingabegrenzen** sind eng
(`pageSize` ≤ 50, ≤ 25 Filterwerte, begrenzte Datumsbereiche, gedeckelte Ergebnismengen), aber
die _Kosten pro Anfrage_ waren unbegrenzt oft abrufbar — insbesondere
`GET /v1/media/uploads/:filename` (bis 12 MB je Anfrage durch den API-Prozess) und
`GET /v1/calendars/events` (bis 2000 Termine über 100 Kalender). Ein Rate Limit im Node-Prozess
griffe erst, nachdem die Anfrage ihn bereits beschäftigt.

Der Vertrag über die Kante liegt deshalb versioniert im Repository:
[`infrastructure/vps/edge/`](../infrastructure/vps/edge/README.md). Verbindlich sind dort
Default-Deny auf Pfadebene (nur `/v1/`, `/health/live`, `/health/ready` und das bewusst
oeffentliche `/docs`), getrennte sehr großzügige Shared-NAT- und globale Schutzlimits,
Verbindungsgrenzen, `client_max_body_size` (die API ist read-only), Upstream-Keepalive,
Timeouts, ein auf öffentliche redaktionelle Bilder begrenzter Edge-Cache und die erlaubten
Methoden. Die Dimensionierungsannahme sind 3.000 Studierende, von denen viele dieselbe
öffentliche Campus-IP teilen können; garantierter Durchsatz bleibt bis zu einem Lasttest offen.

Für die erikspace.eu-Testumgebung liegen dort ein HTTP-only-ACME-Bootstrap und zwei direkt
installierbare finale VHosts für API und CMS. Sie enthalten die konkreten Testdomains,
Loopback-Ports und TLS-Pfade. Das Deployment bleibt trotzdem ausdrücklich manuell
(AGENTS.md §3, kein SSH aus CI): Änderungen an der Kante werden versioniert und anschließend
bewusst auf dem VPS installiert, geprüft und neu geladen.

## 8. Bewusste Nicht-Entscheidungen

| Thema                                                  | Status                                                                                                                                                                                                                                                               |
| ------------------------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Redis                                                  | nicht im MVP — Datenmengen sind klein; nur öffentliche redaktionelle Bilder werden an der Nginx-Kante gecacht                                                                                                                                                        |
| SMTP                                                   | später — Strapi-Admins werden zunächst manuell angelegt                                                                                                                                                                                                              |
| Sentry / Analytics                                     | dauerhaft ausgeschlossen im MVP                                                                                                                                                                                                                                      |
| Automatisches Deployment                               | ausgeschlossen — Images werden gebaut, Deployment bleibt manuell                                                                                                                                                                                                     |
| Offsite-Backups                                        | offenes Release-Gate, **nicht** eingerichtet                                                                                                                                                                                                                         |
| WebUntis-Stundenplan                                   | vollständig umgesetzt, aber `WEBUNTIS_ENABLED=false` bis zur organisatorischen Freigabe                                                                                                                                                                              |
| Öffentliche Kalender                                   | vollständig umgesetzt, aber `PUBLIC_CALENDAR_ENABLED=false` bis Kalender in Strapi gepflegt sind                                                                                                                                                                     |
| Google API Key / OAuth / SDK                           | dauerhaft ausgeschlossen — der Worker liest ausschließlich den öffentlichen ICS-Feed                                                                                                                                                                                 |
| Backend-Proxy für Mail, Noten, Moodle, Nextcloud, Talk | dauerhaft ausgeschlossen — genau deshalb laufen diese Dienste direkt vom Gerät                                                                                                                                                                                       |
| Hintergrund-Sync bei geschlossener App                 | Optionaler Mail-Abgleich und generischer Hintergrundabruf (heute: Talk-Hinweise) mit JobScheduler bzw. BGAppRefreshTask; geplante Erinnerungen stellt das Betriebssystem zu                                                                                          |
| Push über einen externen Dienst (FCM/APNs)             | ausgeschlossen — Benachrichtigungen werden lokal aus vorhandenen Gerätedaten geplant, siehe [adr/0001](adr/0001-push-benachrichtigungen.md). Die Grundlage (Planer, Scheduler, Berechtigung, Einstellungen) ist umgesetzt; die fachlichen Kategorien folgen getrennt |
| Schreibzugriffe auf Moodle                             | ausschließlich bewusst gesendete Forenantworten über eine feste `wsfunction`; keine generische Schreibschnittstelle                                                                                                                                                  |
| Persönlicher WebUntis-Login                            | außerhalb des MVP; genutzt wird ausschließlich die öffentliche Gruppenansicht                                                                                                                                                                                        |
| Raumpläne, Raumverfügbarkeit, Indoor-Navigation        | außerhalb des MVP; Architektur bleibt erweiterbar                                                                                                                                                                                                                    |

### Reaktionen und Umfragen im Feed

Die Redaktion pflegt die optionale Umfrage am Beitrag in Strapi. Stabile Umfrage- und
Optionsschlüssel verbinden die Übersetzungen mit den Stimmen. Eine neue Umfrage am selben
Beitrag erhält einen neuen Schlüssel.

Reaktionen und Stimmen liegen in der operativen Datenbank. Eindeutige Schlüssel begrenzen die
Reaktion pro Beitrag und die Stimme pro Umfrage auf je eine Auswahl pro Installation. Das Backend
speichert den Hash der zufälligen Installationskennung. Die App aktualisiert die Anzahlen
sichtbarer Beiträge nach einer Auswahl und während der Anzeige alle fünf Sekunden. Der
Schreibzugang liegt außerhalb der öffentlichen API-Dokumentation. Die Installationskennung
identifiziert die Auswahl und kann von einem eigenen HTTP-Client nachgebildet werden.

Weil jede neue Kennung eine Zeile anlegt, nimmt ein Beitrag höchstens
`POST_ENGAGEMENT_MAX_PER_POST` Reaktionen an (Standard 10.000, ein Mehrfaches der erwarteten 3.000
Studierenden), jede Umfrage ebenso viele Stimmen. Darüber hinaus antwortet die API neuen Kennungen
mit `409 ENGAGEMENT_LIMIT_REACHED`; bereits gezählte Installationen können ihre Auswahl weiter
ändern oder zurücknehmen. Die Grenze zählt Installationen, keine Adressen: Studierende hinter einer
gemeinsamen Campus-NAT-Adresse bremst sie nicht. Die Schreibgrenze pro Adresse am Edge ist aus
demselben Grund großzügig bemessen (30 Anfragen pro Sekunde, Burst 300).

Der Worker entfernt einmal pro Nacht (`POST_ENGAGEMENT_CLEANUP_CRON`, Standard `40 3 * * *`;
abschaltbar mit `POST_ENGAGEMENT_CLEANUP_ENABLED=false`) die Reaktionen und Stimmen von Beiträgen,
die Strapi nicht mehr veröffentlicht. Ein zurückgezogener Beitrag zählt dabei als gelöscht: Wird er
später erneut veröffentlicht, beginnen seine Anzahlen bei null, und ein neuer Beitrag mit demselben
Slug übernimmt keine alten Stimmen. Gelöscht wird nur auf Grundlage einer vollständigen, nicht
leeren Beitragsliste. Eine leere Antwort, eine ungültige Seite, eine Liste kürzer als Strapis
eigene Gesamtzahl oder ein fehlgeschlagener Abruf löschen nichts (§6).
