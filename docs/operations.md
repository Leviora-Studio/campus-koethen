# Betrieb

Wie man die laufenden Dienste liest und pflegt, ohne dass sie Logs schreiben. Ergänzt
[`infrastructure/vps/README.md`](../infrastructure/vps/README.md) (Einrichtung, Rollout) und
[`architecture.md`](architecture.md) (Aufbau).

Campus API, Worker und Strapi schreiben keine Anwendungs-, Zugriffs- oder Sync-Logs, und der
Docker-Logtreiber ist `none` (AGENTS.md §3). Was im Betrieb geschieht, steht deshalb an drei
Stellen: im Exit-Code und Healthcheck der Container, in einer einzigen Zeile auf stderr, wenn ein
Dienst nicht starten kann, und in den Tabellen der Synchronisationsläufe.

## Ein Dienst startet nicht

`docker compose ps --all` zeigt den Container als `restarting` oder mit Exit-Code `1`.
`docker compose logs` zeigt nichts: Der Logtreiber `none` hebt keine Ausgabe auf. Die Meldung
liest man, indem man den Dienst einmal im Vordergrund startet:

```bash
docker compose run --rm --no-deps worker
docker compose run --rm --no-deps api
```

Ein angehängter Lauf gibt stdout und stderr auch mit dem Logtreiber `none` aus; nur
`docker logs` verweigert das Lesen (geprüft mit Docker). `run` veröffentlicht keine Ports und
stört den laufenden Dienst nicht.

Die Ausgabe ist kurz, zum Beispiel:

```text
Campus worker failed to start: EnvValidationError
Invalid environment configuration:
  - CANTEEN_SYNC_CRON: must be a valid cron expression
```

- Sie nennt die Art des Fehlers, etwa `EnvValidationError`.
- Bei einer ungültigen Konfiguration folgen die betroffenen Schlüssel und der Grund, **nie ein
  Wert**.
- Jede andere Fehlermeldung wird bewusst weggelassen: Eine abgelehnte Datenbankverbindung oder
  ein Strapi-Fehler kann Host, Benutzername oder Token enthalten. Bei einem anderen Fehler als
  `EnvValidationError` prüft man deshalb Erreichbarkeit und Zugangsdaten von Datenbank und
  Strapi selbst.

Alle `*_CRON`-Ausdrücke werden beim Start geprüft. Ein Tippfehler hält den Worker an, statt dass
ein Abgleich still nie läuft.

## Synchronisationsläufe lesen

Jeder Abgleich schreibt einen Lauf in die App-Datenbank:

| Tabelle                     | Quelle               | Fehlerfeld                      |
| --------------------------- | -------------------- | ------------------------------- |
| `sync_runs`                 | Mensa                | `"errorMessage"`                |
| `timetable_sync_runs`       | Stundenplan (`kind`) | `"errorCode"`, `"errorMessage"` |
| `public_calendar_sync_runs` | Öffentliche Kalender | `"errorCode"`, `"errorMessage"` |
| `sports_sync_runs`          | Hochschulsport       | `"errorCode"`                   |

`status` ist `running`, `success`, `empty` (die Quelle lieferte nichts, der letzte Stand bleibt)
oder `failed`. Die Spalten heißen wie im Prisma-Schema und brauchen in SQL Anführungszeichen.

Verbindung mit dem Admin-Benutzer aus `.env` (`POSTGRES_ADMIN_USERNAME`, Standard
`campus_admin`) zur App-Datenbank (`APP_DATABASE_NAME`):

```bash
docker compose exec db psql -U campus_admin -d <APP_DATABASE_NAME>
```

```sql
-- Die letzten Läufe einer Quelle
SELECT status, "startedAt", "finishedAt", "errorCode", "errorMessage"
FROM timetable_sync_runs ORDER BY "startedAt" DESC LIMIT 10;

-- Was gerade läuft
SELECT 'mensa' AS quelle, "startedAt" FROM sync_runs WHERE status = 'running'
UNION ALL SELECT kind, "startedAt" FROM timetable_sync_runs WHERE status = 'running'
UNION ALL SELECT kind, "startedAt" FROM public_calendar_sync_runs WHERE status = 'running'
UNION ALL SELECT 'sport', "startedAt" FROM sports_sync_runs WHERE status = 'running';
```

Ein erfolgreicher Stundenplanlauf mit `"errorMessage"` wie `1 school year(s) without classes
skipped; their groups kept` ist kein Fehler: Ein Schuljahr ohne Klassen (meist das kommende,
noch nicht gepflegte) wird übersprungen, seine vorhandenen Gruppen bleiben.

## Worker stoppen und neu starten

Auf `SIGTERM` (also `docker compose stop` oder `up -d` mit neuem Image) nimmt der Worker keine
neuen Läufe mehr an, wartet bis zu 25 Sekunden auf die laufenden und schließt dann die
Datenbankverbindung. Compose wartet 30 Sekunden (`stop_grace_period`), bevor es den Prozess
beendet. Ein zweites Signal wird ignoriert.

Jeder Abgleich schreibt seine Daten in einer Transaktion (Zeitbudget 120 Sekunden). Wird ein Lauf
trotzdem abgebrochen, rollt die Datenbank sie zurück: Der letzte gute Stand bleibt.

## Zeitlimits der Datenbank

Weder die API noch der Worker warten unbegrenzt auf PostgreSQL. Die Werte stehen im Code
(`apps/backend/src/prisma/database-timeouts.ts`) und sind bewusst keine Umgebungsvariablen: Ein
vergessener Eintrag würde dem Worker das kurze Limit der API geben und laufende Importe abbrechen.

| Prozess                             | Verbindung | Einzelne Anweisung |
| ----------------------------------- | ---------: | -----------------: |
| API                                 |        5 s |               10 s |
| Worker und die Sync-/Seed-Kommandos |        5 s |              120 s |

- **Verbindung:** So lange wartet eine Anfrage auf eine freie oder neue Datenbankverbindung.
  Danach scheitert sie, statt sich hinter einer hängenden Datenbank anzustauen.
- **Anweisung:** PostgreSQL bricht die Anweisung selbst ab (`statement_timeout`). Bei der API
  liegt das unter den 30 Sekunden, nach denen die Kante aufgibt; beim Worker entspricht es dem
  Zeitbudget der Transaktion, in der ein Abgleich schreibt.

Eine abgebrochene Anfrage der API endet als Fehlerantwort. Ein abgebrochener Abgleich rollt
zurück und wird als `failed` protokolliert: Der letzte gute Stand bleibt. `/health/ready` hat
weiterhin sein eigenes, kürzeres Limit.

## Hängende Läufe

Ein Lauf, dessen Worker beendet wurde, bliebe sonst für immer `running`. Beim nächsten Start setzt
der Worker deshalb jeden Lauf, der noch `running` ist, auf `failed` mit `interrupted` im
Fehlerfeld und dem Startzeitpunkt des Workers als `"finishedAt"`.

Solange der Worker läuft, startet derselbe Abgleich nie zweimal gleichzeitig, und jeder Abruf hat
ein Zeitlimit. Ein Lauf, der bei laufendem Worker viele Minuten `running` bleibt, arbeitet also
nicht mehr. Ein Neustart des Workers schließt ihn als `interrupted` ab:

```bash
docker compose restart worker
```

## Aufbewahrung der Läufe

Jeder Abgleich schreibt eine Zeile; die öffentlichen Kalender allein etwa 150 am Tag je Kalender.
Täglich um `SYNC_RUN_RETENTION_CRON` (Standard `50 3 * * *`, in `WORKER_TIME_ZONE`) löscht der
Worker Läufe, die älter als `SYNC_RUN_RETENTION_DAYS` sind (Standard 30, erlaubt 7 bis 3650).

Der jüngste erfolgreiche Lauf jeder Quelle bleibt, wie alt er auch ist: je Mensa, je
Stundenplanart, je Kalender und Art, beim Sport einer. Die API liest daraus „zuletzt
aktualisiert“ und beim Stundenplan das bestätigte Zeitfenster; ohne ihn sähe eine Quelle, die
einen Monat lang nicht abgeglichen wurde, wie nie abgeglichen aus.

## Datensicherung

Zu sichern sind die beiden Datenbanken im Volume `postgres_data` und die Strapi-Uploads im
Volume `strapi_uploads` (Volumes heißen `<COMPOSE_PROJECT_NAME>_…`). Vor jedem Rollout ist eine
Sicherung Pflicht (siehe VPS-README).

```bash
# Beide Datenbanken, je als Archiv für pg_restore
docker compose exec -T db pg_dump -U campus_admin -Fc <APP_DATABASE_NAME> > app-$(date +%F).dump
docker compose exec -T db pg_dump -U campus_admin -Fc <CMS_DATABASE_NAME> > cms-$(date +%F).dump

# Strapi-Uploads, mit dem Postgres-Image, das ohnehin auf dem Server liegt
docker run --rm --network none -v <COMPOSE_PROJECT_NAME>_strapi_uploads:/data:ro \
  --entrypoint tar postgres:16.16-alpine@sha256:f2f98726820d0342055351c6e9d36e705f5bfffb3dd53ff556325114b08afb6d \
  -czf - -C /data . > uploads-$(date +%F).tgz
```

Geprüft mit dem gepinnten Postgres-Image in derselben Härtung wie im Compose-Stack (Benutzer
`postgres`, schreibgeschütztes Dateisystem): `pg_dump` über `exec`, Wiederherstellung mit
`pg_restore --no-owner` in eine leere Datenbank, und das Archiv eines Volumes.

Die Sicherungen enthalten personenbezogene Daten (Strapi-Konten der Redaktion) und gehören
verschlüsselt an einen Ort außerhalb des Servers. **Ziel, Rhythmus, Aufbewahrung und ein
geprobter Restore sind noch offen** — ein Release-Gate in
[`product/mvp.md`](product/mvp.md). Diese Datei legt sie nicht fest.

## Abhängigkeiten

Was die Abhängigkeiten schützt:

- **Node:** `pnpm audit --audit-level high` in der CI; das Lockfile ist eingefroren
  (`--frozen-lockfile`).
- **Flutter/Dart und Android:** `dart run tool/audit_dependencies.dart` (in `apps/mobile`, auch in
  der CI) prüft jedes gesperrte Paket aus `pubspec.lock` und jede Bibliothek, die der
  Android-Release-Build ausliefert, gegen die OSV-Datenbank. Die Android-Bibliotheken stehen in
  `apps/mobile/android/app/gradle.lockfile`. Ein Release-Build verwendet genau die dort
  gesperrten Versionen; fehlt dort eine Bibliothek, scheitert die Auflösung. Nach einem Flutter- oder
  Plugin-Update wird es in `apps/mobile/android` neu geschrieben und mit eingecheckt. Die CI
  schreibt es aus den aktuellen Plugins ebenfalls neu und scheitert, wenn es vom eingecheckten
  abweicht; sonst würde das Audit veraltete Versionen prüfen:

  ```bash
  ./gradlew :app:dependencies --configuration releaseRuntimeClasspath --write-locks
  ```

- **iOS:** Die nativen Teile der Plugins kommen über Flutters Swift-Package-Manager-Integration
  aus den Pub-Paketen; keines lädt ein entferntes Swift-Paket. Sie folgen also `pubspec.lock`.
- **Kein Dependabot:** Das Repository hat bewusst keine `.github/dependabot.yml`; Dependabot-Warnungen
  und -Sicherheitsupdates sind in den Repository-Einstellungen aus. Abhängigkeiten werden von Hand
  aktualisiert, jedes Major-Update als eigene, geprüfte Änderung. Bekannte Sicherheitslücken in den
  gesperrten Versionen meldet das Dependency-Audit der CI für Node, Pub und Android bei jedem Lauf.
  Die Node-Version ist in `.node-version` und `.nvmrc` gepinnt und zieht mit den Image-Digests von
  Hand nach.

Zurückgestellte Major-Updates (Stand 08.12.2026). Major-Updates werden nach der Vorgabe des
Audits nicht nebenbei eingespielt, sondern je als eigene, geprüfte Änderung:

| Paket                                        | Gesperrt auf | Verfügbar | Hinweis                                  |
| -------------------------------------------- | ------------ | --------- | ---------------------------------------- |
| NestJS (`@nestjs/*`)                         | 11           | 12        |                                          |
| ESLint, `@eslint/js`                         | 9            | 10        |                                          |
| TypeScript                                   | 5.9          | 7         | Backend und CMS                          |
| dotenv                                       | 17           | 18        |                                          |
| Prisma                                       | 7.10         | 8         | bisher nur Release Candidates            |
| React, `react-dom`, `react-router-dom` (CMS) | 18 / 6       | 19 / 7    | blockiert: Strapi 5.65 verlangt 18 und 6 |
