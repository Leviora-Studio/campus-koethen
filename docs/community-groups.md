<!-- Campi Anhalt App · AGPL-3.0-only · Copyright © 2026 Leviora Studio and Jona Loreen Sommer -->

# Chats und Community-Gruppen über Nextcloud Talk

**Status:** umgesetzt (05.12.2026). Entscheidungen und Abweichungen der Umsetzung stehen in
[§ 13](#13-umsetzung-entscheidungen-und-abweichungen).

Campi Anhalt bekommt ein Verzeichnis von Gruppen-Chats, das auf Nextcloud Talk der Hochschule
(`https://cloud.hs-anhalt.de`) aufsetzt. Studierende finden Gruppen nach Standort und Kategorie,
treten mit einem Tipp bei und chatten direkt in der App. Das Campus-Backend erfährt dabei nie, wer
eine Gruppe erstellt oder welcher Gruppe jemand beitritt. Im selben Bereich „Chats“ lassen sich
auch private Direktchats mit einzelnen Personen beginnen (§ 7.2).

Maßgeblich bleiben [`../AGENTS.md`](../AGENTS.md), insbesondere §2 (Systemgrenzen), §7 (DTOs) und
[ADR-0001](adr/0001-push-benachrichtigungen.md) (Benachrichtigungen). Die für dieses Konzept
nötigen Änderungen daran stehen in [§ 9](#9-nötige-änderungen-an-projektregeln-und-dokumentation).

## 1. Ziel und Abgrenzung

- **Bisher:** WhatsApp-Communities pro Fachbereich mit festen Untergruppen. Telefonnummern sind für
  alle sichtbar, die Struktur ist starr und hat keinen Bezug zur Infrastruktur der Hochschule.
- **Neu:** keine Hierarchie, sondern eine flache Liste von Gruppen mit Tags (Standort, Kategorie),
  filterbar und durchsuchbar.
- **Abgrenzung:** Die App ersetzt die offizielle Talk-App nicht bei Anrufen und sofortigen
  Push-Benachrichtigungen; Anrufe bietet sie bewusst gar nicht an. Sie bietet die bessere
  Übersicht und den einfacheren Einstieg.

## 2. Kernidee

Jede Gruppe ist eine **offene Talk-Unterhaltung**. Talk ist die **einzige Quelle** für Name,
Beschreibung, Tags und Mitgliedschaft. Strapi legt nur fest, welche Standorte und Kategorien gültig
sind und welche Gruppen empfohlen oder ausgeblendet werden.

### 2.1 Tag-Zeilen in der Beschreibung

Die Tags stehen als letzte Zeilen der Beschreibung der Talk-Unterhaltung und sind auch in Talk
selbst lesbar:

```text
Wir spielen jeden Dienstag Schach.

Standort: Köthen, Bernburg
Kategorie: Freizeit
```

- **Standort** (Pflicht für das Verzeichnis): ein oder mehrere Standorte, durch Komma getrennt,
  oder `Standort: Alle`.
- **Kategorie** (optional): eine oder mehrere Kategorien, durch Komma getrennt.
- **Gültige Werte kommen dynamisch aus Strapi:** Standorte aus der bestehenden Collection
  `location` (`GET /v1/locations`, heute Köthen, Bernburg, Dessau), Kategorien aus der neuen
  Collection `community-category`. Ein neuer Eintrag erscheint ohne Codeänderung in Filter,
  Formular und Erkennung.
- **„Alle“ ist kein Strapi-Eintrag,** sondern fest in der App. Eine Gruppe mit `Standort: Alle`
  erscheint bei jedem Standortfilter, auch bei später ergänzten Standorten.
- **Opt-in:** Im Verzeichnis erscheinen nur offene Gruppen mit gültiger `Standort:`-Zeile.
  Versehentlich offen gestellte Unterhaltungen tauchen nicht auf.

### 2.2 Regeln für Lesen und Schreiben der Tag-Zeilen

**Tag-Block:** die längste zusammenhängende Folge von Tag-Zeilen am Ende der Beschreibung;
nachfolgende Leerzeilen werden ignoriert. Tag-Zeilen weiter oben im Text gelten nicht.

| Schlüssel (Groß-/Kleinschreibung egal) | Bedeutung  |
| -------------------------------------- | ---------- |
| `Standort:` oder `Location:`           | Standorte  |
| `Kategorie:` oder `Category:`          | Kategorien |

- **Werte** werden an Kommas getrennt, getrimmt und normalisiert: Kleinschreibung, `ä→ae`,
  `ö→oe`, `ü→ue`, `ß→ss`, Mehrfach-Leerzeichen zu einem.
- **Abgleich** gegen Slug und Namen (de und en) der Strapi-Einträge, jeweils normalisiert.
  `Koethen`, `köthen` und `koethen` treffen also alle den Standort Köthen.
- **„Alle“** für Standorte: `alle`, `alle standorte`, `all`, `all locations`.
- **Unbekannte Werte** werden ignoriert. Bleibt kein gültiger Standort und auch nicht „Alle“
  übrig, ist die Gruppe nicht im Verzeichnis (Ausnahme: empfohlene Gruppen, § 2.3).
- **Angezeigte Beschreibung** = Beschreibung ohne Tag-Block.
- **Schreiben:** Die App ersetzt einen vorhandenen Tag-Block oder hängt ihn mit einer Leerzeile
  an. Sie schreibt immer die **deutschen** Schlüssel und Namen (`Standort: Köthen, Bernburg`,
  `Standort: Alle`, `Kategorie: Freizeit`). Die Kategoriezeile entfällt, wenn keine gewählt ist.
- Die Gesamtlänge der Beschreibung respektiert das Limit des Servers
  (`spreed.config.conversations.description-length`, auf der Hochschul-Instanz 2.000 Zeichen).

### 2.3 Empfohlen und Ausgeblendet

Kennzeichnungen sind ein eigener Collection Type in Strapi (`community-group-flag`).

- **Rechte:** Standardmäßig sieht und bearbeitet ihn nur der Super-Admin. Er entscheidet über die
  Rollenrechte in Strapi, welche Rolle ihn pflegen darf. Es gibt **keine** automatische
  Rechtevergabe per Bootstrap. Dasselbe gilt für `community-category` und
  `community-guidelines`.
- **Empfohlen:** Die Gruppe steht oben im Verzeichnis und trägt ein Badge mit Symbol und dem Text
  „Empfohlen“ (englisch „Recommended“). Antippen bzw. Screenreader: „Empfohlen von der
  Studierendenschaft“. Der Begriff „zertifiziert“ wird nicht verwendet, damit nichts wie eine
  offizielle Hochschulfunktion wirkt (AGENTS.md §1).
- **Ausgeblendet:** Die App zeigt die Gruppe nicht im Verzeichnis, etwa bei Spam. In Talk
  existiert sie weiter, Mitglieder bleiben Mitglieder. Die Studierendenschaft kann eine Gruppe nicht
  löschen; das können nur Moderierende der Gruppe selbst (§ 7.2) oder ein Nextcloud-Admin.
- Fehlt einer empfohlenen Gruppe der Tag-Block, erscheint sie bei jedem Standort- und
  Kategoriefilter.
- Ist eine empfohlene Gruppe gelöscht, privat oder nicht mehr offen, überspringt die App sie still.
- Eine Gruppe, die zugleich empfohlen und ausgeblendet ist, gilt als ausgeblendet.

### 2.4 Was wo liegt

| Daten                                                          | Ort                                                                                          | Wer pflegt                                |
| -------------------------------------------------------------- | -------------------------------------------------------------------------------------------- | ----------------------------------------- |
| Gruppe, Name, Beschreibung, Tag-Block, Mitglieder, Nachrichten | Nextcloud Talk                                                                               | Moderatoren der Gruppe                    |
| Standorte                                                      | Strapi, bestehende Collection `location`                                                     | wie bisher                                |
| Kategorien                                                     | Strapi, neu: `community-category`                                                            | Rollen, denen der Super-Admin Rechte gibt |
| Kennzeichnungen „Empfohlen“ / „Ausgeblendet“                   | Strapi, neu: `community-group-flag`                                                          | zunächst nur Super-Admin                  |
| Regeln für Community-Gruppen                                   | Standard in ARB, optional überschrieben durch Strapi-Single-Type `community-guidelines`      | Rollen, denen der Super-Admin Rechte gibt |
| Gruppenbild                                                    | Nextcloud Talk; in der App nur im Arbeitsspeicher                                            | Moderatoren der Gruppe                    |
| Eigene Abschnitte der Chatliste                                | Nextcloud Talk, Schlagworte des eigenen Kontos; in der App verschlüsselt zwischengespeichert | jede Person selbst                        |

## 3. Architektur

```text
 Strapi (CMS)                 Campus API /v1                App auf dem Gerät              Nextcloud Talk
 Standorte, Kategorien,  ──▶  locations, community/*  ──▶  Verzeichnis                ◀── cloud.hs-anhalt.de
 Kennzeichnungen, Regeln      öffentlich, ohne Login        Chats                     ◀──▶ Gruppen, Tags,
                                                            Nur lokal: Cache,              Mitglieder, Nachrichten,
                                                            App-Passwort (Keychain)        Schlagworte (Abschnitte)
                                                                  │
                                                                  └──▶ Gremiensystem (Feedback, „Gruppe melden“)
```

- **Strapi → Campus API → App:** Standorte, Kategorien, Kennzeichnungen, Regeln. Öffentlich, ohne
  Personendaten, offline cachebar. Das Backend liest Strapi wie bisher nur über REST mit dem
  Read-only-Token.
- **App ↔ Nextcloud Talk:** offene Gruppen, eigene Unterhaltungen, Beitreten, Chats,
  Benachrichtigungen. Direkt vom Gerät, kein Proxy, keine serverseitige Speicherung.
- **App → Gremiensystem:** Meldungen über den bestehenden Feedback-Weg
  ([`requests.md`](requests.md)).
- **Nur auf dem Gerät:** Chat-Cache (der ganze Verlauf jedes Chats, § 13), der Suchindex der
  Chatliste (nur im Arbeitsspeicher), bereits gemeldete Benachrichtigungen. Die eigenen Abschnitte
  der Chatliste sind Schlagworte in Talk (§ 7.2) und liegen damit beim Konto auf der Instanz.

## 4. Strapi-Modell

Alle neuen Typen folgen dem Muster der bestehenden Typen `tag` und `location` (Slug-Regex
`^[a-z0-9]+(?:-[a-z0-9]+)*$`, `isActive`, Schema-Tests unter `apps/cms/test`).

**`community-category`** (Collection Type, `draftAndPublish: true`, i18n)

| Feld        | Typ                                   |
| ----------- | ------------------------------------- |
| `name`      | string, lokalisiert, Pflicht, max. 80 |
| `slug`      | string, nicht lokalisiert, eindeutig  |
| `isActive`  | boolean, Standard `true`              |
| `sortOrder` | integer, Standard `0`                 |

**`community-group-flag`** (Collection Type, `draftAndPublish: true`, nicht lokalisiert)

| Feld          | Typ                                                                           |
| ------------- | ----------------------------------------------------------------------------- |
| `joinUrl`     | string, Pflicht, eindeutig; nur `https://cloud.hs-anhalt.de/call/<token>`     |
| `kind`        | enumeration `recommended` \| `hidden`                                         |
| `editorLabel` | string, max. 120, nur zur Orientierung in Strapi, wird **nicht** ausgeliefert |
| `note`        | text, intern, wird **nicht** ausgeliefert                                     |
| `sortOrder`   | integer, Standard `0`, Reihenfolge der empfohlenen Gruppen                    |

**`community-guidelines`** (Single Type, `draftAndPublish: true`, i18n): `title` und `body`
(lokalisiert, Pflicht), im selben Format wie bestehende redaktionelle Texte.

## 5. Campus API

| Endpunkt                        | Inhalt                                                                                 |
| ------------------------------- | -------------------------------------------------------------------------------------- |
| `GET /v1/locations`             | besteht bereits: aktive Standorte `{ slug, name }`                                     |
| `GET /v1/community/categories`  | aktive Kategorien `{ slug, name }`, sortiert nach `sortOrder`, dann `name`             |
| `GET /v1/community/group-flags` | `{ recommended: [{ joinUrl, sortOrder }], hidden: [{ joinUrl }] }`, nur veröffentlicht |
| `GET /v1/community/guidelines`  | veröffentlichte Regeln `{ title, body }` oder `data: null`                             |

- Antwortformat, `locale`, `Accept-Language` und Metadaten wie bei den bestehenden Endpunkten
  (`requestedLocale`, `resolvedLocale`, `translationFallback`).
- Strapi-Antworten werden mit Zod validiert. Ungültige Einträge (etwa ein `joinUrl` mit fremdem
  Host) werden verworfen und ohne Secrets geloggt. Eine fehlgeschlagene oder leere Antwort löscht
  nie den letzten erfolgreichen Bestand (AGENTS.md §4).
- `joinUrl` ist das einzige Feld, das eine Talk-Kennung enthält. Es ist als Ausnahme in
  AGENTS.md §7 festzuhalten, analog zur `googleOpenUrl`.

## 6. Anbindung an Nextcloud Talk

### 6.1 Host- und Zugangsdaten-Policy

Wie bei Moodle ([`moodle.md`](moodle.md) § 3), zentral und nicht umgehbar:

- **Nur HTTPS, nur Host `cloud.hs-anhalt.de`**, vor jedem Request geprüft.
- **WebDAV nur unterhalb der eigenen Dateien:** Die Pfadprüfung `talkAllows` lässt
  `/remote.php/dav/files/…` nur zu, wenn der Aufruf die Nutzer-ID des verbundenen Kontos nennt,
  und dann nur unterhalb von `/remote.php/dav/files/{eigene Nutzer-ID}/`. Verglichen wird Segment
  für Segment nach dem Dekodieren: Fremde Konten, längere Namen mit gleichem Anfang, kodierte
  Schrägstriche, die Wurzel selbst und andere WebDAV-Bäume (`trashbin`, `versions`) bleiben
  gesperrt. OCS-Aufrufe nennen kein Konto und erreichen WebDAV deshalb gar nicht. Uploads und
  Downloads bilden ihre Adresse ohnehin ausschließlich aus der eigenen, geprüften Nutzer-ID.
- **Redirects werden nie mit Zugangsdaten verfolgt**; ein `3xx` wird abgelehnt.
- Header `OCS-APIRequest: true`, `Accept: application/json`, Basic-Auth mit Login-Name und
  App-Passwort. Ein aussagekräftiger User-Agent (`Campi Anhalt (Chats)`), damit
  das Gerät in Nextcloud unter „Geräte & Sitzungen“ erkennbar ist. Der User-Agent besteht nur
  aus druckbarem ASCII: `dart:io` sendet ein „ö“ als einzelnes Latin-1-Byte, und die
  Hochschul-Nextcloud beantwortet den Start von Login Flow v2 darauf mit `500`.
- App-Passwort und Login-Name nur in `flutter_secure_storage`; Inhalte nur im verschlüsselten
  `hive_ce`-Cache.
- In Fehlern, Logs und Crashreports landen weder App-Passwort, Poll-Token, vollständige URLs noch
  Antwortinhalte, nur klassifizierte Fehlerarten.

### 6.2 Login und Logout

1. `POST /index.php/login/v2` liefert `login` (URL für den Browser) und `poll.{token, endpoint}`.
   Beide URLs müssen auf den erlaubten Host zeigen.
2. Die App öffnet `login` im Browser. Die Anmeldung (Hochschulkennung, ggf. 2FA) passiert
   vollständig auf der Nextcloud-Seite.
3. Die App pollt `poll.endpoint` mit dem Token, bis `server`, `loginName` und `appPassword`
   zurückkommen (Abbruch nach 20 Minuten oder durch die Person). `server` muss der erlaubte Host
   sein.
4. **Vor** dem Speichern prüft `GET /ocs/v2.php/cloud/user` die Zugangsdaten.
5. **Abmelden:** `DELETE /ocs/v2.php/core/apppassword` widerruft das App-Passwort auf dem Server,
   danach werden alle lokalen Talk-Daten gelöscht. Bereits zugestellte Talk-Hinweise entfernt die
   App aus der Mitteilungszentrale (nur die der Kategorie Talk, Mail- oder Notenhinweise bleiben). „Hochschulzugang vollständig löschen“ meldet
   Talk über denselben Weg mit ab, obwohl Talk die zentrale Identität nicht verwendet; scheitert
   das, wird Talk benannt und die Identität bleibt für den Retry erhalten.
6. **Reste vor dem Login:** Ohne verbundenes Konto gehören lokale Talk-Daten niemandem (etwa nach
   einem Abmelden, dessen Löschen fehlschlug). Ein Login löscht sie daher zuerst; lässt sich das
   nicht bestätigen, startet er nicht. So sieht ein späteres Konto nie fremde Chats, auch offline
   nicht.

### 6.3 Verwendete Talk-Endpunkte

Pfade nach der Talk-API-Dokumentation (<https://nextcloud-talk.readthedocs.io/>). Vor der
Implementierung jeden Endpunkt dort und gegen die Capabilities der Instanz prüfen.

| Zweck                            | Endpunkt                                                                                                                                                                  |
| -------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Fähigkeiten                      | `GET /ocs/v2.php/cloud/capabilities`                                                                                                                                      |
| Eigene Unterhaltungen            | `GET /ocs/v2.php/apps/spreed/api/v4/room`                                                                                                                                 |
| Offene Unterhaltungen            | `GET /ocs/v2.php/apps/spreed/api/v4/listed-room?searchTerm=`                                                                                                              |
| Beitreten / Verlassen            | `POST …/room/{token}/participants/active` · `DELETE …/room/{token}/participants/self`                                                                                     |
| Gruppe löschen (Moderierende)    | `DELETE …/room/{token}`                                                                                                                                                   |
| Gruppe anlegen                   | `POST …/room` (`roomType: 2`, `roomName`)                                                                                                                                 |
| Direktchat mit einer Person      | `POST …/room` (`roomType: 1`, `invite`: Nutzer-ID); 200 = schon vorhanden, 201 = neu                                                                                      |
| Standardrechte neuer Gruppen     | `PUT …/room/{token}/permissions/default` (`permissions`)                                                                                                                  |
| Gruppenbild                      | `POST`/`DELETE`/`GET …/api/v1/room/{token}/avatar`                                                                                                                        |
| Beschreibung, offen schalten     | `PUT …/room/{token}/description` · `PUT …/room/{token}/listable` (`scope: 1`)                                                                                             |
| Teilnehmende, Moderator          | `GET`/`POST …/room/{token}/participants` · `POST …/room/{token}/moderators`                                                                                               |
| Favorit, Archiv                  | `POST`/`DELETE …/room/{token}/favorite` · `POST`/`DELETE …/room/{token}/archive`                                                                                          |
| Abschnitte (Schlagworte)         | `GET`/`POST …/api/v4/tags` · `PUT`/`DELETE …/tags/{id}` · `PUT …/tags/reorder` · `PUT …/tags/{id}/collapsed`                                                              |
| Abschnitte eines Chats           | `POST …/api/v4/room/{token}/tags` (`tagIds`)                                                                                                                              |
| Benachrichtigungsstufe           | `POST …/room/{token}/notify`                                                                                                                                              |
| Nachrichten lesen (Long Polling) | `GET /ocs/v2.php/apps/spreed/api/v1/chat/{token}`                                                                                                                         |
| Senden, Bearbeiten, Löschen      | `POST`/`PUT`/`DELETE …/api/v1/chat/{token}[/{messageId}]`; lautlos mit `silent` (`silent-send`)                                                                           |
| Lesemarker                       | `POST …/api/v1/chat/{token}/read`                                                                                                                                         |
| Erwähnungen                      | `GET …/api/v1/chat/{token}/mentions`                                                                                                                                      |
| Reaktionen                       | `POST`/`DELETE /ocs/v2.php/apps/spreed/api/v1/reaction/{token}/{messageId}`                                                                                               |
| Wer hat reagiert                 | `GET …/api/v1/reaction/{token}/{messageId}`                                                                                                                               |
| Erinnern (`remind-me-later`)     | `GET`/`POST`/`DELETE …/api/v1/chat/{token}/{messageId}/reminder` (`timestamp`)                                                                                            |
| Umfragen                         | `POST …/api/v1/poll/{token}` · `GET`/`POST`/`DELETE …/api/v1/poll/{token}/{pollId}`                                                                                       |
| Dateien, Sprachnachrichten       | WebDAV-Upload in den Talk-Ordner + Freigabe in die Unterhaltung (`talkMetaData`)                                                                                          |
| Personensuche                    | `GET /ocs/v2.php/core/autocomplete/get`                                                                                                                                   |
| Benachrichtigungen               | `GET /ocs/v2.php/apps/notifications/api/v2/notifications`                                                                                                                 |
| Status in Direktchats            | `includeStatus=true` an `GET …/api/v4/room`                                                                                                                               |
| Eigener Status (`user_status`)   | `GET`/`PUT …/apps/user_status/api/v1/user_status[/status]` · `PUT …/message/custom`/`…/message/predefined` · `DELETE …/user_status/message` · `GET …/predefined_statuses` |

Geprüftes Verhalten: Die Liste offener Unterhaltungen (`listed-room`) enthält **keine**
Unterhaltungen, in denen man schon Mitglied ist, und sucht nur im Namen
(`Manager::getListedRoomsForUser` im Talk-Quelltext).

## 7. Nutzerführung

Einstieg: eigener Eintrag „Chats“ unter „Mehr“, analog zu Moodle. Die Tab-Leiste bleibt
unverändert.

### 7.1 Verzeichnis „Gruppe finden“

Erreichbar über „+“ → „Gruppe finden und beitreten“ als eigene Seite (`/more/chats/directory`).

```text
[ Suche …  ]  Standort: [Köthen ▾]  Kategorie: [Alle ▾]  [ ] Nur empfohlene

EMPFOHLEN
  FB6-Chat               Köthen              Empfohlen
  Student Lounge         Köthen              Empfohlen  · Bereits Mitglied

COMMUNITY-GRUPPEN
  Schachclub             Köthen · Freizeit
  Linux-AG               Köthen, Bernburg · AG

                         [ + Eigene Gruppe erstellen ]
```

**Zusammenstellung der Liste:**

1. Parallel laden: offene Unterhaltungen und eigene Unterhaltungen (Talk), Standorte, Kategorien
   und Kennzeichnungen (Campus API, gecacht).
2. Kandidaten = offene Unterhaltungen ∪ eigene Unterhaltungen vom Typ Gruppe oder öffentlich mit
   `listable` ≥ 1. Doppelte nach Token zusammenführen; eigene tragen „Bereits Mitglied“.
3. Tag-Block lesen (§ 2.2). Im Verzeichnis ist, wer einen gültigen Standort hat oder empfohlen ist.
   Liefert die Campus API Standorte, Kategorien oder Kennzeichnungen nicht (weder Netz noch Cache),
   bleibt der jeweilige Teil leer; das Verzeichnis selbst wird trotzdem angezeigt. Nur das
   Erstellen und Bearbeiten braucht das vollständige Vokabular.
4. Ausgeblendete entfernen.
5. Empfohlene oben, sortiert nach `sortOrder`, dann Name; übrige alphabetisch.

**Filter (lokal auf dem Gerät):**

- **Standort:** „Alle Standorte“ (vorhandener l10n-Schlüssel `campusAllLocations`) plus die
  Standorte aus Strapi. „Köthen“ zeigt Gruppen mit Köthen oder `Alle`; empfohlene Gruppen ohne
  Tag-Block erscheinen immer.
- **Kategorie:** „Alle“ plus die Kategorien aus Strapi. Gruppen ohne Kategorie fallen bei
  gesetztem Kategoriefilter heraus, außer empfohlene ohne Tag-Block.
- **Nur empfohlene.**
- **Suche** über Name und angezeigte Beschreibung, normalisiert wie § 2.2.

**Beitreten** per Tipp; danach steht die Gruppe in der Chatliste. Ohne Talk-Login zeigt das
Verzeichnis einen Hinweis mit Anmeldeknopf, weil Name und Tags live aus Talk kommen.

### 7.2 Chats

```text
Chats                                   [Filter] [+] [⋯]
══════════════════════════════════════════════════════
[ 🔍 Chats durchsuchen                               ]
[  Alle 2  |  Personen 1  |  Gruppen  ]

STUDIUM  3 ─────────────────────────────────────── ⌄
  (AB) Anna Beispiel                         14:05
       Bis morgen in der Bibliothek            (2)
  (◎)  Lerngruppe Mathe                     Gestern
WEITERE CHATS  5 ───────────────────────────────── ⌄
  …
```

- Alle Unterhaltungen, in denen man Mitglied ist: Direktchats, Gruppen, private Gruppen und
  „Notizen an dich“, mit Ungelesen-Zähler, Zeit der letzten Aktivität und Vorschau.
- **Kopf:** Titel „Chats“, daneben **Filter** (Sortierung nach letzter Aktivität, Ungelesenen oder
  Name; Favoriten oben; nur ungelesene), **„+“** und das Kontomenü (Archivierte Chats,
  Benachrichtigungen, Schlagworte verwalten, Abmelden). Ein angepasster Filter zeigt ein gefülltes
  Symbol mit Punkt und sagt es im Tooltip. Sortierung und Favoriten oben bleiben als kleine
  Einstellungen gespeichert; „nur ungelesene“ ist ein flüchtiger Blick und wird nicht gespeichert.
- **Archiv** (Capability `archived-conversations-v2`), wie in Talk im Browser: Archivierte Chats
  stehen nicht in der Liste und zählen nicht zu den Ungelesen-Zählern der Reiter. Gibt es welche,
  steht über der Liste ein schmaler Eintrag **„Archiviert“** mit dem Archivsymbol in der Bildspalte,
  der Zahl der archivierten Chats und, falls welche Ungelesenes haben, deren Zahl als Badge. Er
  führt zu **„Archivierte Chats“** (`/more/chats/archive`, auch über das Kontomenü erreichbar, dort
  mit Hinweis, wie man archiviert, wenn das Archiv leer ist): neueste zuerst, ein Tipp öffnet den
  Chat, **„Zurückholen“** neben jedem Chat holt ihn in die Liste zurück, mit „Rückgängig“ in der
  Bestätigung. Die Suche der Chatliste findet archivierte Chats trotzdem und kennzeichnet sie mit
  „Archiviert“; währenddessen tritt der Eintrag zurück. Archivieren aus den Chat-Optionen bestätigt,
  wo der Chat nun zu finden ist, ebenfalls mit „Rückgängig“. Der Archivstatus liegt bei Talk und
  gilt daher auf allen Geräten. Frühere Versionen hatten dafür einen Filter „Archivierte Chats“;
  dessen gespeicherter Wert wird nur noch beim Zurücksetzen der Einstellungen entfernt.
- **„+“:** „Chat mit Person starten“ (Personensuche im Adressbuch der Hochschul-Nextcloud ab zwei
  Zeichen, die eigene Person wird nicht angeboten. Die App fragt nach dem ganzen Text und nach
  jedem Wort einzeln, höchstens drei Anfragen, und führt die Treffer zusammen. So findet
  „Lisa Meier“ auch „Meier, Lisa“. Oben stehen Namen, bei denen jedes Wort einen Namensteil
  beginnt, also auch Vornamen. Wen Nextcloud nicht liefert, kann die App nicht zeigen. Suchfelder
  korrigieren nicht automatisch; Talk liefert einen vorhandenen Direktchat
  zurück statt eines zweiten), „Gruppe finden und beitreten“ (§ 7.1), „Neue Gruppe erstellen“
  (§ 7.4, nur mit passender Capability). Einen Abschnitt bietet „+“ nicht an (siehe unten).
- **Suche** über den Namen der Chats und, darunter unter „Nachrichten“, über den Text der auf dem
  Gerät gespeicherten Nachrichten (alle Suchwörter, ab zwei Zeichen, neueste zuerst, höchstens 50).
  Ein Treffer öffnet den Chat an dieser Nachricht. Gesucht wird nur lokal; kein Suchbegriff geht an
  Talk. Der Index entsteht beim ersten Suchen aus dem verschlüsselten Cache und liegt nur im
  Arbeitsspeicher. **Reiter** „Alle“, „Personen“ (Einzelchats, auch frühere)
  und „Gruppen“ (Gruppen und öffentliche Gruppen). Suche und Reiter werden nicht gespeichert.
- **Abschnitte** sind die Schlagworte („conversation tags“) von Nextcloud Talk, nur mit der
  Capability `conversation-tags` (Talk 24 und neuer): umbenennen, verschieben, löschen, ein- und
  ausklappen (Pfeil am Abschnittskopf oder Tipp darauf). Talk speichert Namen,
  Reihenfolge, Einklappen und Zuordnung pro Konto auf der Instanz; dieselben Abschnitte erscheinen
  daher in Talk im Browser und auf anderen Geräten. Die Gliederung folgt Talk im Browser: Sobald
  es einen eigenen Abschnitt gibt, steht die Liste in Abschnitten; „Favoriten“ (Chats mit Stern)
  und „Weitere Chats“ (weder Favorit noch einem Abschnitt zugeordnet) sind Talks eingebaute
  Abschnitte, die sich verschieben und einklappen, aber nicht umbenennen oder löschen lassen. Ein
  Chat kann in mehreren Abschnitten stehen. Talk erlaubt höchstens 100 eigene Abschnitte und 20
  pro Chat; die App begrenzt Namen auf 60 Zeichen. Ein langer Druck auf den Abschnittskopf öffnet
  Umbenennen, Chats auswählen, Nach oben/unten, Alle einklappen, Alle ausklappen und Löschen (mit
  Bestätigung; die Chats bleiben). Ein Abschnitt ohne Chats wird nicht angezeigt, auch nicht bei
  aktivem Reiter, Suche oder „nur ungelesene“; ein eigenes Schlagwort ohne Chat behält seinen Platz
  in der Reihenfolge und erscheint dort wieder, sobald ein Chat dazukommt. Solange kein eigenes
  Schlagwort einen Chat hat, bleibt die Liste ungegliedert. Während einer Suche sind alle Abschnitte
  aufgeklappt. Offline
  zeigt die App die zuletzt geladenen Schlagworte aus dem verschlüsselten `hive_ce`-Cache;
  Änderungen gehen nur online. Abschnitte, die frühere Versionen nur lokal gespeichert haben,
  überträgt die App beim ersten Laden mit frischer Chatliste einmalig nach Talk (gleichnamige
  Schlagworte werden wiederverwendet) und löscht sie danach lokal; schlägt die Übertragung fehl,
  bleiben sie für den nächsten Versuch erhalten. Einen neuen Abschnitt legt man wie in Talk an,
  indem man einen Chat zuordnet: „Zu Abschnitt hinzufügen“ → „Neuen Abschnitt erstellen“ legt das
  Schlagwort an und ordnet den Chat sofort zu. Leere Abschnitte ohne Chat entstehen so nicht.
- **Schlagworte verwalten** (Kontomenü „…“, nur mit `conversation-tags`): alle Schlagworte in
  Talks Reihenfolge, die eingebauten „Favoriten“ und „Weitere Chats“ eingeschlossen, jeweils mit der
  Zahl der Chats (archivierte nicht mitgezählt). Eigene Schlagworte lassen sich umbenennen und
  löschen, alle per Ziehen am Griff oder über „Nach oben/unten“ neu ordnen, auch solche ohne Chats.
  Die neue Reihenfolge geht als Ganzes an Talk (`PUT …/tags/reorder`).
- **Langer Druck auf einen Chat** öffnet seine Optionen, darunter „Zu Abschnitt hinzufügen“
  (Mehrfachauswahl der Abschnitte und „Neuen Abschnitt erstellen“).
- Ergänzend die geräteübergreifenden Talk-Funktionen Favorit und Archiv.
- Gruppe oder Direktchat verlassen, Benachrichtigungsstufe pro Chat.
- Gruppe löschen: nur wenn Talk `canDeleteConversation` meldet (eigene Gruppe, Moderationsrechte).
  Ein Bestätigungsdialog nennt die Wirkung für alle Mitglieder und dass es endgültig ist. Talk löscht
  den Chatverlauf; geteilte Dateien bleiben bei der hochladenden Person. Lehnt Talk ab (400/403),
  bleibt die Gruppe lokal erhalten.
- Gruppenbild ändern oder entfernen: für Moderierende einer Gruppe, wenn die Instanz die Capability
  `avatar` meldet, in der Gruppeninfo (§ 7.3) und optional schon beim Erstellen (§ 7.4). Die Auswahl läuft über den System-Fotopicker (`image_picker`, nur Galerie, keine
  Kamera, kein Zugriff auf die übrige Mediathek). Die App schneidet das Foto mittig quadratisch zu,
  verkleinert es auf höchstens 512 px und sendet es als PNG ohne Metadaten (Talk nimmt nur
  quadratische PNG- oder JPEG-Bilder an). Das geladene Bild liegt nur im Arbeitsspeicher, nach
  `avatarVersion` getrennt, nie auf der Festplatte. Angezeigt werden nur PNG und JPEG, geprüft an
  der Dateisignatur; Emoji-Bilder (SVG) zeigen das normale Gruppensymbol.

### 7.3 Chat

Antworten, Erwähnungen, Reaktionen, Bearbeiten und Löschen eigener Nachrichten, Dateien senden und
öffnen, Lesemarker, Long Polling solange der Chat offen ist. Wie bei Messengern schließt
Ziehen an den Nachrichten oder ein Tipp zwischen sie die Tastatur. Anrufe, Video und
Bildschirmfreigabe gibt es in der App nicht, auch keinen Knopf, der sie in der Talk-App oder im
Browser öffnet.

Ein geöffneter Chat liegt wie bei Messengern über der Menüleiste der App; sie erscheint erst wieder
beim Zurückgehen zur Chatliste. Die Liste darunter behält dabei ihren Stand. Dasselbe gilt für die
Vorschau einer Datei oder eines Fotos, überall in der App (Chat, E-Mail, Nextcloud, Moodle, Noten,
Anträge): Sie nutzt den ganzen Bildschirm, der Hinweis auf die Testumgebung bleibt sichtbar.

Verlauf: Ein Datums-Chip („Heute“, „Gestern“, Wochentag, sonst das Datum) öffnet jeden Tag.
Aufeinanderfolgende Nachrichten derselben Person innerhalb von fünf Minuten bilden eine Gruppe: engere
Abstände, auf der Seite der sendenden Person engere Ecken, in Gruppenchats der Name nur an der ersten
und die Initialen neben der letzten Blase. Uhrzeit und „bearbeitet“ stehen unten rechts in der Blase.
Eigene Nachrichten tragen einen Haken „Gesendet“ und zwei Haken „Von allen gelesen“, sobald Talk über
`X-Chat-Last-Common-Read` meldet, dass alle mit öffentlichem Lesestatus so weit gelesen haben
(Capability `chat-read-status`; nicht in „Notiz an mich“). Beim Öffnen markiert eine Linie
„Ungelesene Nachrichten“ den Anfang des Ungelesenen; bei mehr als sechs ungelesenen Nachrichten öffnet
der Chat dort. Wer nach oben gelesen hat, kommt mit einem Knopf zurück zu den neuesten Nachrichten,
mit der Zahl der inzwischen eingegangenen. Ein Tipp auf das Zitat einer Antwort springt zur
ursprünglichen Nachricht und hebt sie kurz hervor.

Gesten: Nach rechts wischen antwortet, nach links wischen öffnet die Nachrichteninfo (jeweils mit
einem kurzen Haptik-Signal an der Schwelle), doppelt tippen öffnet die Reaktionsleiste über der
Nachricht, langes Drücken alle Aktionen. Für Screenreader gibt es dieselben Aktionen als benannte
Aktionen der Nachricht.

Nachrichteninfo (auch über „Info“ in den Aktionen): Gesendet und gegebenenfalls Bearbeitet mit Datum
und Uhrzeit (bei Bearbeitung durch eine andere Person mit deren Namen, Talk-Felder
`lastEditTimestamp` und `lastEditActorDisplayName`), bei eigenen Nachrichten der Lesestatus aus
Talks gemeinsamem Lesemarker („Von allen gelesen“ beziehungsweise „Gelesen“ im Direktchat), bei
ablaufenden Nachrichten der Löschzeitpunkt (`expirationTimestamp`). Talk kennt keine
Zustellbestätigung und keinen Lesezeitpunkt je Person; die Info sagt das ausdrücklich, statt Werte
vorzutäuschen.

Reaktionen: Die Leiste bietet 👍 ❤️ 😂 😮 😢 🙏 und ein „+“. Das „+“ öffnet die Emoji-Auswahl: zuerst
die in diesem Chat schon benutzten Emojis, dann eine kuratierte Auswahl je Kategorie; jedes andere
Emoji lässt sich über die Tastatur eingeben (genau ein Emoji, sonst ein Hinweis). Talk nimmt jedes
Emoji an. Unter der Nachricht stehen die Reaktionen mit Anzahl; die eigene hat einen kräftigeren Rand
und eine fette Zahl. Langes Drücken darauf zeigt, wer reagiert hat.

Erinnern (Capability `remind-me-later`): Aus den Aktionen einer Nachricht setzt die App eine
Talk-Erinnerung – „Heute später“ (18 Uhr, bis 17 Uhr angeboten), „Morgen“ (8 Uhr), „Am Wochenende“
(Samstag 8 Uhr, montags bis donnerstags) und „Nächste Woche“ (Montag 8 Uhr), wie Talks eigene
Clients, oder eine gewählte Zeit. Eine bestehende Erinnerung lässt sich dort entfernen. Die
Erinnerung liegt im eigenen Talk-Konto; Talk benachrichtigt über die Nextcloud-Benachrichtigungen,
also auch in der Talk-App und im Browser.

Lautlos senden (Capability `silent-send`): Langes Drücken auf den Sendepfeil bietet „Lautlos senden“
an; die Nachricht geht dann ohne Benachrichtigung für die anderen, auch bei Erwähnungen.

Räume: Raumcodes aus dem Stundenplan (`K023-216`) und vollständig bezeichnete Räume (`B.202`) werden
in Nachrichten mit einem Ortssymbol unterstrichen und öffnen den Lageplan. Erkannt wird nach denselben
vorsichtigen Regeln wie im Kalender (`RoomResolver`); eine bloße Zahl wie „Raum 216“ bleibt Text,
weil sie in mehreren Gebäuden vorkommen kann. Die Erkennung läuft nur auf dem Gerät mit dem Raumkatalog
der Campus API; der Nachrichtentext verlässt das Gerät dafür nicht.

Bearbeiten und Löschen bietet die App nur an, solange Talk sie annimmt: eigene Textnachrichten
bearbeiten bis 24 Stunden nach dem Senden (in „Notiz an mich“ ohne Grenze, wenn die Instanz
`edit-messages-note-to-self` meldet), löschen bis 6 Stunden (ohne Grenze mit
`delete-messages-unlimited`; Talk 24 auf `cloud.hs-anhalt.de` meldet das immer, dort gilt also nur
die Grenze fürs Bearbeiten). Die App blendet beide Aktionen schon **5 Minuten vor** Talks Grenze aus,
als Puffer für eine nachgehende Geräteuhr und fürs Tippen. Lehnt Talk trotzdem ab (`400`
`{"error":"age"}`), meldet die App das als „zu alt“ statt als fehlende Berechtigung. Beim Bearbeiten
verlässt sie dann den Bearbeitungsmodus und lässt den Text im Eingabefeld stehen, sodass er sich als
neue Nachricht senden lässt; nichts Getipptes geht verloren.

Kopfzeile: Gruppen- oder Profilbild und Name. Ein Tipp darauf öffnet die **Gruppeninfo** bzw.
**Kontaktinfo**: Bild, Name, Art des Chats, Beschreibung, Favorit, Benachrichtigungsstufe, Archiv,
Abschnitte; bei Gruppen zusätzlich die Mitglieder (Moderierende zuerst), Gruppe melden, verlassen
und – wenn Talk es erlaubt – löschen. Moderierende ändern dort Gruppenbild und Beschreibung (der
Tag-Block bleibt dabei erhalten), Standort und Kategorie und ernennen weitere Moderierende.

Eingabezeile: Links ein „+“, in der Mitte ein abgerundetes Eingabefeld, rechts bei leerem Feld
Kamera und Mikrofon; ab dem ersten Zeichen oder mit einem vorgemerkten Anhang steht dort der runde
Sendepfeil. Eine Antwort oder Bearbeitung zeigt über dem Feld eine Karte mit Person und Text.

Anhänge: Das „+“ bietet „Fotos und Videos“ (System-Fotopicker über `image_picker`, kein Zugriff
auf die übrige Mediathek), „Kamera“, „Dateien“ (Dateien-App über `file_selector`) und in Gruppen
„Umfrage“. Mehrfachauswahl ist möglich, höchstens 10 Anhänge pro Nachricht. Die Auswahl
lädt noch nichts hoch: Die Anhänge stehen mit Vorschau, Name und Größe über dem Eingabefeld und
lassen sich dort entfernen. Erst der Sendepfeil lädt sie nacheinander hoch und teilt sie in den
Chat, danach geht ein eingegebener Text als eigene Nachricht hinterher. Schlägt ein Upload fehl,
bleiben der fehlgeschlagene und alle folgenden Anhänge samt Text stehen. Fotos und Videos heißen im
Chat wie bei einer Kamera `IMG_JJJJMMTT_hhmmss` bzw. `VID_…` (bei mehreren mit `_2`, `_3` …), weil
der Fotopicker nur technische Namen liefert. Ein Kamerafoto wird wie jeder Anhang vorgemerkt und
erst mit dem Sendepfeil gesendet.

Kamera: Die App hat eine eigene Kameraansicht (Paket `camera`, das über den QR-Scanner ohnehin
enthalten ist), weil sich die Systemkamera nicht erweitern lässt. Wie bei Messengern führt links
unten ein Knopf direkt in den System-Fotopicker; rechts wechselt er zwischen vorderer und hinterer
Kamera, oben schaltet er den Blitz (aus, automatisch, an). Nur Fotos, kein Ton. Ohne
Kamerazugriff sagt die Ansicht das, verweist auf die Einstellungen und bietet trotzdem die
Galerie an. Im Hintergrund gibt die App die Kamera frei.

Aufnahmeort: Enthält ein Foto GPS-Daten, trägt sein Anhang einen Schalter „Ohne Standort senden“
(Voreinstellung) ↔ „Mit Standort senden“. Ohne Standort entfernt die App die GPS-Daten auf dem Gerät
vor dem Upload: iOS schreibt die Metadaten verlustfrei mit ImageIO neu und kodiert nur Formate neu,
die sich nicht umschreiben lassen; Android löscht die GPS-Tags mit `ExifInterface` in einer privaten
temporären Kopie, die sofort wieder gelöscht wird. Das Ergebnis wird erneut geprüft; lässt sich der
Ort nicht entfernen, wird nichts gesendet und das Foto bleibt in der Eingabezeile. Andere Metadaten
bleiben erhalten.

Fotos im Chat erscheinen als Bild in der Nachricht, ganz und im eigenen Seitenverhältnis; ein Tipp
öffnet sie im Vollbild. Geladen wird über den WebDAV-Download. Für die laufende Talk-Sitzung bleiben
Fotos und Sprachnachrichten im Arbeitsspeicher (höchstens 128 MB, die zuletzt gezeigten zuerst), damit
ein wieder geöffneter Chat sie sofort zeigt. Fotos bis 12 MB werden zusätzlich auf dem Gerät gehalten,
damit sie auch nach einem Neustart ohne erneuten Download erscheinen: in einer eigenen verschlüsselten
`hive_ce`-Box (`campus_talk_photos_v1`, Schlüssel im Keychain/Keystore unter `talk.photos.key.v1`),
höchstens 150 MB, die am längsten nicht gezeigten fallen zuerst heraus. Die Einträge liegen unter
neutralen Platznamen; welcher Pfad zu welchem Platz gehört, steht nur im verschlüsselten Index, weil
Hive die Schlüssel selbst nicht verschlüsselt. Das Abmelden von Talk löscht Box und Schlüssel und
prüft beides. Fotos über 15 MB, nicht lesbare Bilder und fehlgeschlagene Downloads zeigen den
normalen Dateiknopf.

Sprachnachrichten: Das Mikrofon startet eine Aufnahme (AAC in `.m4a`, mono; iOS
`AVAudioRecorder`, Android `MediaRecorder`). Solange sie läuft, ersetzt eine Leiste das Eingabefeld:
verwerfen, Laufzeit, senden. Aufnahmen unter einer Sekunde werden verworfen. Die Datei liegt im
temporären Ordner der App und wird nach dem Senden, beim Verwerfen und beim Verlassen des Chats
gelöscht; ein fehlgeschlagener Upload behält sie für einen neuen Versuch. Gesendet wird sie als
`AUD_JJJJMMTT_hhmmss.m4a` mit `talkMetaData` `{"messageType":"voice-message"}`, wenn die Instanz
`voice-message-sharing` meldet, sonst als normale Datei.

Audios im Chat: Jede Audiodatei erscheint wie eine Sprachnachricht als Player in der Nachricht,
auch ohne Talks Sprachnachricht-Kennzeichen (erkannt am MIME-Typ `audio/*`, sonst an der Endung).
Links steht das Bild der sendenden Person, bei Sprachnachrichten mit Mikrofon-Abzeichen, daneben
Abspielen/Pause, ein Regler für die Position und die Länge bzw. die laufende Zeit. Den Regler kann
man auch vor dem Abspielen verschieben; die Wiedergabe beginnt dann dort. Die Datei wird geladen,
sobald die Nachricht erscheint – wie Fotos über den WebDAV-Download nur in den Arbeitsspeicher und
zwei Minuten nach dem Verlassen des Bildschirms freigegeben –, und das Gerät liest nur ihre Länge
aus (iOS `AVAudioPlayer`, Android `MediaMetadataRetriever` über eine Datenquelle im Speicher).
Abgespielt wird ebenfalls aus dem Arbeitsspeicher; die nativen Player schreiben nichts auf die
Festplatte. Dateien über 25 MB, fehlgeschlagene Downloads und Audio, das das Gerät nicht lesen
kann, zeigen den normalen Dateiknopf. Echte Profilbilder gibt es nur im Direktchat (das Bild der
Unterhaltung); für eigene Nachrichten und Gruppenmitglieder zeigt die App Initialen, weil Profilbilder
einzelner Personen nur über Nextclouds Avatar-Endpunkt `/index.php/avatar/` abrufbar wären, der
nicht in der Talk-Allowlist steht.
Mikrofon und Kamera fragt das Betriebssystem beim ersten Gebrauch ab (iOS
`NSMicrophoneUsageDescription`, `NSCameraUsageDescription`; Android `RECORD_AUDIO`).

Umfragen (Capability `talk-polls`, nur in Gruppen; Talk kennt keine Umfragen in Direktchats): Frage
(höchstens 500 Zeichen), 2 bis 10 Antworten (je höchstens 200 Zeichen), eine oder mehrere Antworten
wählbar, Ergebnisse sofort oder erst nach dem Ende sichtbar. Im Chat steht eine Karte; ihr Blatt
zeigt Abstimmen, „Stimme ändern“, die Ergebnisse mit Anzahl und Anteil und für die erstellende
Person oder Moderierende „Umfrage beenden“ mit Bestätigung. Entwürfe (Status 2) legt die App nicht an.

### 7.4 Eigene Gruppe erstellen

1. Formular: Name, Beschreibung, Standort(e) oder „Alle Standorte“, optional Kategorie(n). Die
   Auswahl kommt aus Strapi. Zum Anlegen braucht die App nur die Standorte; liefert die Campus API
   keine Kategorien, öffnet das Formular trotzdem, nur ohne Kategorieauswahl.
2. Sichtbarkeit:
   - **Im Verzeichnis anzeigen:** offene Talk-Unterhaltung (`listable` für alle Konten) mit
     Tag-Block in der Beschreibung.
   - **Privat:** normale Gruppe nur auf Einladung, ohne Tag-Block, nicht im Verzeichnis.
3. Die App zeigt die Regeln für Community-Gruppen (unten) und darunter den Hinweis zu den
   Tag-Zeilen. Erstellen geht erst, wenn die Person das Bestätigungsfeld angehakt hat.
4. Direkt nach dem Anlegen setzt die App die Standardrechte für Teilnehmende (wenn die Instanz
   `conversation-permissions` meldet): Nachrichten senden, Reaktionen hinzufügen, einem Anruf
   beitreten und das Mikrofon aktivieren. Einen Anruf starten, die Lobby überspringen, Kamera und
   Bildschirmfreigabe bleiben den Moderierenden vorbehalten. Wert `405` (1 + 4 + 16 + 128 + 256);
   ohne die Capability `react-permission` entfällt das Reaktionsbit 256 (`149`), weil Reaktionen
   dort am Chatrecht hängen. „Einem Anruf beitreten“ (4) setzt der Rechte-Editor der Talk-Weboberfläche
   immer mit, so zeigt Talk dieselbe Auswahl an.
5. Optional ein Gruppenbild (wenn die Instanz `avatar` meldet), gewählt wie in § 7.2 und direkt
   nach dem Anlegen gesetzt. Schlägt das fehl, gilt das wie die übrigen Nacharbeiten (§ 13,
   Bekannte Lücken).
6. Die App schlägt vor, einen zweiten Moderator zu ernennen (Personensuche, hinzufügen,
   befördern), damit die Gruppe nicht verwaist.

Moderatoren können Standort und Kategorie später in der App ändern; die App schreibt dann den
Tag-Block neu.

**Regeln für Community-Gruppen.** Bewusst kurz gehalten. Der Text liegt als Standard in den
ARB-Dateien (`app_de.arb`, `app_en.arb`). Ist in Strapi `community-guidelines` veröffentlicht,
zeigt die App stattdessen diese Fassung; so lassen sich die Regeln später ohne App-Update erweitern.

| Element             | Deutsch                                                                                                                                                                                                                                                                                  | Englisch                                                                                                                                                                                                                                                                    |
| ------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Titel               | Regeln für Community-Gruppen                                                                                                                                                                                                                                                             | Community group guidelines                                                                                                                                                                                                                                                  |
| Text                | Wir wünschen uns in allen Gruppen einen freundlichen und respektvollen Umgang miteinander. Unterstützt euch gegenseitig, wenn es Probleme gibt. Kommt ihr im Ernstfall nicht weiter, holt euch Hilfe beim Studierendenrat. So schaffen wir gemeinsam eine angenehme Atmosphäre für alle. | Please treat each other in a friendly and respectful way in all groups. Support one another when problems come up. If you can't resolve a serious situation, ask the student council (Studierendenrat) for help. Together we can create a pleasant atmosphere for everyone. |
| Bestätigung         | Ich habe die Regeln gelesen und halte mich daran.                                                                                                                                                                                                                                        | I have read the guidelines and will follow them.                                                                                                                                                                                                                            |
| Hinweis zu den Tags | Die Zeilen „Standort:“ und „Kategorie:“ am Ende der Beschreibung halten die Gruppe im Verzeichnis. Bitte nicht löschen.                                                                                                                                                                  | The “Standort:” and “Kategorie:” lines at the end of the description keep the group in the directory. Please don't delete them.                                                                                                                                             |

### 7.5 Gruppe melden

An jeder Community-Gruppe gibt es „Gruppe melden“:

1. Hinweis: Um diese Gruppe zu melden, nutze die Feedback-Funktion und wähle den Bereich
   „Gruppe melden“.
2. Ein Knopf öffnet direkt das Feedback-Formular der App (`FeedbackFormScreen`). Gruppenname und
   Beitrittslink sind im Text vorausgefüllt.
3. Den Bereich „Gruppe melden“ legt die Studierendenschaft im Gremiensystem an. Sobald er
   freigegeben ist, erscheint er automatisch in der Bereichsauswahl. Die App wählt ihn **nicht**
   selbst aus (Bereichs-IDs kommen nur vom Server, siehe `requests.md`).

### 7.6 Funktionsumfang

| Stufe            | Funktionen                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| ---------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Kern             | Login/Logout, Verzeichnis mit Filtern und Suche, Beitreten, Verlassen, Gruppe löschen, Chatliste mit Reitern, Suche, Filter und Ungelesen-Zähler, Abschnitte, Direktchats mit Personen, Chat mit Antworten (auch per Wischen), Nachrichteninfo, Erwähnungen, Reaktionen mit beliebigem Emoji, Wer-hat-reagiert, Erinnern, lautlos senden, Lesestatus, Raumlinks, Bearbeiten, Löschen, Dateien, Fotos aus Galerie und Kamera (Aufnahmeort abwählbar), Fotos im Chat, Sprachnachrichten, Umfragen, Lesemarker, Gruppen- und Kontaktinfo, Gruppe erstellen mit Standardrechten und optionalem Bild, Gruppenbild, Beschreibung bearbeiten, Tags bearbeiten, Benachrichtigungsstufe, Melden |
| Ausbau           | Threads, angepinnte Nachrichten, Moderation (Rechte, Rollen, Entfernen, schreibgeschützt), Suche im Chat, geplante Nachrichten, Standort teilen, Kontakte teilen, Teilen aus Nextcloud                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| Nicht in der App | Anrufe und Video, Bildschirmfreigabe, Breakout-Räume, Aufzeichnung (kein Einstieg aus der App)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         |

### 7.7 Direktchat aus einer Kontaktkarte

Unter Mehr → „Kontaktkarten“ kann die Person „Chat-Kontakt mitgeben“ wählen. Der QR-Code
enthält dafür ausschließlich die eigene Nutzer-ID aus dem aktuell verbundenen Talk-Konto
(`cloud/user`). Die Option ist anfangs nicht gewählt: Mit der ID kann jede Person, die den
QR-Code hat, einen Chat beginnen. Die Freigabe ist unabhängig vom Profilbild und an die
Talk-Sitzung gebunden. Nach Trennung oder Kontowechsel muss die ID für eine neu geteilte Karte erneut ausgewählt
werden.

Empfangene IDs gelten als unbestätigte Kontaktangaben und können verschlüsselt mit der Karte
auf dem Gerät gespeichert werden. Die App prüft die ID auf zulässige Länge und Zeichen sowie
gegen die eigene Talk-Nutzer-ID. Erst der Tipp auf „In Campi Anhalt chatten“ startet
`startDirectChat(userId)` gegen die feste Hochschul-Nextcloud und öffnet die bestehende
Chat-Route. Talk gibt für einen vorhandenen Direktchat dessen Raum zurück. Ist die Chatliste
noch nicht geladen, lädt die App sie neu, statt den Chat-Cache mit diesem einen Raum zu
überschreiben. Ohne verbundenes
Konto verweist die Aktion auf den bestehenden Login. Scannen und Speichern erstellen keine
Unterhaltung und senden keine Nachricht. Campus API, Strapi, Telemetrie und Protokolle
erhalten die ID nicht. Das Trennen von Talk entfernt den Talk-Cache. Bewusst gespeicherte
Karten lassen sich unter Mehr → „Kontaktkarten“ löschen.

### 7.8 Darstellung

Unter Chats → „…“ → „Darstellung“ gelten Einstellungen für alle Chats; in der Kontakt- oder
Gruppeninfo führt „Farbe und Hintergrund“ zu denselben Wahlen nur für diesen Chat („Wie alle
Chats“ hebt sie wieder auf).

- **Abstände:** Großzügig, Standard, Kompakt, getrennt für die Chatliste und die Nachrichten.
  Auch kompakt bleiben Zeilen mindestens 48 dp hoch.
- **Chatfarbe:** „Wie die App“ folgt der Akzentfarbe der App; sonst eine der fünf
  Akzentfarben. Hell, Dunkel und hoher Kontrast bleiben erhalten.
- **Hintergrund:** Ohne, 21 mitgelieferte Vorlagen (`apps/mobile/assets/chat_wallpapers`, je
  eine helle und eine dunkle Fassung) oder ein eigenes Bild. Die Vorlagen hat das Projekt
  bereitgestellt; ihre Nutzungsrechte sind vor einem Store-Release schriftlich festzuhalten
  (AGENTS.md § 5).
- **Eigenes Bild:** wird aus der Fotoauswahl übernommen und nur im App-Speicher des Geräts
  abgelegt. Es wird nicht hochgeladen, nicht mit Talk geteilt und nicht gesichert.
- Der Hintergrund liegt unter der Eingabe; sie ist leicht durchscheinend, bei hohem Kontrast
  deckend. Der Kopf ist immer deckend, damit Nachrichten beim Scrollen nicht durch Name und
  Knöpfe scheinen.

Alle Darstellungswahlen sind kleine lokale Einstellungen; Chat-Inhalte berühren sie nicht.

### 7.9 Status

Ist auf der Instanz die Nextcloud-App `user_status` aktiv (Capability `user_status.enabled`),
zeigt das Menü der Chatliste „Mein Status“. Ohne die Capability fehlt der Eintrag, und die App
fragt keinen Status ab.

- **Erreichbarkeit:** Online, Abwesend, Beschäftigt (nur mit `supports_busy`), Nicht stören,
  Unsichtbar. Die Wahl gilt sofort.
- **Statusnachricht:** Emoji (mit `supports_emoji`) und höchstens 80 Zeichen, mit „Entfernen
  nach“ (nie, 30 Minuten, 1 Stunde, 4 Stunden, heute, diese Woche). Die Vorschläge sind
  Nextclouds eigene Vorlagen in der Sprache des Kontos.
- Der Status gilt für das ganze Konto auf der Hochschul-Nextcloud. Andere Personen dort sehen
  ihn, auch außerhalb von Talk. Der Bildschirm sagt das.
- **Status anderer:** In Direktchats liefert Talks Raumliste den Status der anderen Person. Die
  App zeigt ihn als Zeichen am Profilbild (Form und Wort, nicht nur Farbe) und in der
  Kontaktinfo. Unsichtbare Personen erscheinen wie in Nextcloud ohne Zeichen.
- Status bleiben nur im Arbeitsspeicher. Der Talk-Cache speichert sie nicht.

## 8. Benachrichtigungen

Benachrichtigungen entstehen **lokal** auf dem Gerät durch einen Hintergrundabruf. Es gibt keinen
Push-Server, kein APNs und kein FCM.

- **Opt-in:** eigener Schalter „Benachrichtigungen für Gruppen-Chats“, standardmäßig aus. Wer die
  offizielle Talk-App nutzt, bekommt sonst doppelte Hinweise.
- **Bei offener App:** Long Polling im geöffneten Chat. Die sichtbare Chatliste fragt Talks
  Raumliste alle 5 Sekunden an Ort und Stelle ab, sonst die App im Vordergrund alle 30 Sekunden
  (nur wenn die Liste schon geladen ist), damit neue Nachrichten in nicht geöffneten Chats ohne
  Neuladen erscheinen. Im Hintergrund läuft kein Timer.
- **Im Hintergrund:** Abruf von `GET /ocs/v2.php/apps/notifications/api/v2/notifications`,
  gefiltert auf Talk. Die Einstellungen der Person pro Unterhaltung sind dort schon berücksichtigt.
  Bereits gemeldete IDs merkt sich die App im Keychain/Keystore (nicht im Hive-Cache: der
  Hintergrundabruf läuft in einem eigenen Isolate, und eine Hive-Box darf nicht in zwei Isolates
  zugleich offen sein). Er öffnet keinen Hive-Cache; nur wenn es etwas zu melden gibt, fragt er
  Talks Raumliste ab und hält sie im Arbeitsspeicher.
- Unterhaltungen, die in Talk als „sensibel“ markiert sind, erzeugen nur einen allgemeinen Text
  ohne Inhalt.
- **Abmelden während eines Laufs:** Android und iOS binden den Hintergrundabruf an die aktuelle
  Talk-Sitzung, bevor er das App-Passwort liest. Die App prüft die Sitzung beim Merken der IDs und
  vor jeder Benachrichtigung. Zu Beginn der Abmeldung sperrt die App die native Übergabe an das
  Betriebssystem. Auf Android storniert die App kürzlich übergebene Hinweise direkt über ihre IDs.
  Auf iOS wartet die App auf die Rückmeldung zu bereits übergebenen Hinweisen und unterdrückt deren
  Anzeige im Vordergrund während der Sperre. Auf beiden Plattformen entfernt sie Talk-Hinweise aus
  der Mitteilungszentrale.

| Plattform | Mechanismus            | Realistische Verzögerung                                                                            |
| --------- | ---------------------- | --------------------------------------------------------------------------------------------------- |
| Android   | JobScheduler (§ 13)    | 15 Minuten Minimum, meist 15 bis 60 Minuten; im Energiesparmodus und bei manchen Herstellern länger |
| iOS       | Background App Refresh | kein festes Intervall, vom System gesteuert; kein Abruf nach Wegwischen im App-Umschalter           |

Die App sagt offen, dass Hinweise verzögert kommen können und die offizielle Talk-App für sofortige
Benachrichtigungen besser ist. App-Passwort und Cache-Schlüssel müssen im Hintergrund lesbar sein
(iOS: Keychain mit `afterFirstUnlockThisDeviceOnly`). Der Mechanismus wird so gebaut, dass Mail und Moodle ihn
später mitnutzen können; deren Anbindung gehört nicht zu diesem Konzept.

## 9. Nötige Änderungen an Projektregeln und Dokumentation

| Stelle                                    | Änderung                                                                                                        |
| ----------------------------------------- | --------------------------------------------------------------------------------------------------------------- |
| AGENTS.md §2                              | Nextcloud Talk als sechste ausdrücklich beschlossene Direktanbindung, nur `https://cloud.hs-anhalt.de`          |
| AGENTS.md §7                              | `joinUrl` als erlaubtes DTO-Feld mit Talk-Kennung, analog `googleOpenUrl`                                       |
| ADR-0001 und `notifications.md`           | Nachtrag: lokaler Hintergrundabruf, weiterhin kein Push-Dienst                                                  |
| `architecture.md`, `api.md`               | neue Datenflüsse und Endpunkte                                                                                  |
| `content-editor-guide.md`                 | neue Typen, Rollenrechte, Empfehlen/Ausblenden, Regeln                                                          |
| Datenschutzhinweise (de/en, Docs und App) | Talk-Anbindung, App-Passwort, Abschnitte als Talk-Schlagworte, lokale Benachrichtigungen, Meldung über Feedback |
| `legal/dependency-licenses.md`            | neue Abhängigkeiten                                                                                             |

## 10. Testergebnis auf cloud.hs-anhalt.de (05.12.2026)

Getestet mit einem normalen Studierendenkonto und App-Passwort. Testnachricht und
Test-Unterhaltung wurden danach gelöscht.

| Prüfung                                                                  | Ergebnis                                    |
| ------------------------------------------------------------------------ | ------------------------------------------- |
| Server-Version                                                           | Nextcloud 34.0.3, Talk 24.0.5, 105 Features |
| Login per App-Passwort                                                   | funktioniert                                |
| Unterhaltungen lesen, suchen, Einzelchat anlegen, senden, löschen        | funktioniert                                |
| Unterhaltungen anlegen (`can-create`)                                    | erlaubt                                     |
| Offen für alle Konten, öffentlicher Link, schreibgeschützt, Beschreibung | erlaubt                                     |
| Threads, Umfragen, Anpinnen, Bannen, Reaktionen                          | vorhanden                                   |
| Push-Schnittstelle (Notifications-App)                                   | aktiv                                       |
| Teams-App (Circles)                                                      | nicht vorhanden                             |
| Föderation, Aufzeichnung, Telefon-Einwahl                                | abgeschaltet                                |
| Bestehende offene Unterhaltungen                                         | nur 2 auf der gesamten Instanz              |

Folgen: Ohne Teams-App gibt es keine automatische Mitgliedschaft über Gruppen. Anhänge landen im
Ordner `/Talk` der Person und zählen gegen ihren Speicherplatz. Event-Unterhaltungen löscht der
Server nach 28 Tagen; Community-Gruppen sind deshalb normale Gruppen.

## 11. Organisation

- Empfohlene Gruppen gehören langfristig einem Funktionskonto der Studierendenschaft. Bis dahin
  werden sie mit einem persönlichen Konto angelegt, mit sofort mindestens einem zweiten Moderator.
  Später wird das Funktionskonto Moderator; die formale Besitzer-Rolle kann vermutlich nur ein
  Admin übertragen. Der Beitrittslink ändert sich dabei nicht.
- Offene Punkte:
  - [ ] Feedback-Bereich „Gruppe melden“ im Gremiensystem anlegen und freigeben
  - [ ] Kategorien in Strapi anlegen und Rollenrechte für die neuen Typen vergeben

## 12. Nicht im Umfang

- Anrufe, Video, Bildschirmfreigabe, Breakout-Räume und Aufzeichnung in der App.
- Echte Push-Benachrichtigungen über APNs oder FCM und ein eigener Push-Proxy.
- Eine Hierarchie aus Communities und Untergruppen.
- Löschen von Gruppen durch die Studierendenschaft.
- Hintergrundabruf für Mail und Moodle.

## 13. Umsetzung: Entscheidungen und Abweichungen

Stand 05.12.2026. Code: `apps/cms/src/api/community-*`, `apps/backend/src/modules/community`,
`apps/mobile/lib/features/community`, `apps/mobile/lib/core/background`.

**Abweichungen vom Konzept**

- **Android-Hintergrundabruf mit `JobScheduler` statt WorkManager.** Der bestehende Mailjob nutzt
  bereits `JobScheduler`; ein zweiter nativer Läufer nach demselben Muster kommt ohne neue
  Abhängigkeit aus (`BackgroundRefreshJobService`, 15 min, 27 s Laufzeit). Verzögerungen wie in
  § 8 beschrieben. iOS nutzt `BGAppRefreshTask` mit eigener Kennung `…background-refresh`.
- **Erster Hintergrundlauf ist nur eine Grundlinie:** Er merkt sich die vorhandenen
  Benachrichtigungs-IDs, ohne Hinweise zu zeigen, damit nach dem Einschalten keine Flut alter
  Meldungen erscheint. Höchstens fünf Hinweise pro Lauf; gemerkte IDs höchstens 500.
- **Unbekannte Unterhaltungen gelten als sensibel:** Ist eine Unterhaltung nicht in Talks
  Raumliste, schlägt deren Abruf fehl oder ist sie als sensibel markiert, zeigt der Hinweis nur den
  allgemeinen Text.

**Entscheidungen innerhalb des Konzepts**

- Talk hat ein **eigenes App-Passwort** (Präfix `talk.*`), getrennt vom Dateiexplorer. Abmelden
  bei Talk lässt den Nextcloud-Dateizugang bestehen und umgekehrt.
- Die Kategorie N7 `talk.message` ist auch nach dem globalen Opt-in **aus**; eingeschaltet wird sie
  über einen eigenen Schlüssel (`notifications.categories.on.v1`). Der native Job ist nur
  eingeplant, solange N7 an und Talk verbunden ist.
- Kategorien werden auf Deutsch und Englisch geladen, damit Tag-Zeilen beider Sprachen erkannt
  werden. Empfohlene Gruppen ohne Standort-Tag passen zu jedem Standortfilter.
- Eine gültige, leere Strapi-Liste wird übernommen; Fehler und ungültige Antworten behalten den
  letzten guten Stand. Das Backend verwirft einzelne ungültige Einträge ohne Logging.
- Beim Erstellen werden Name und Tags **vor** dem Anlegen geprüft, damit keine verwaisten Gruppen
  entstehen. Erwähnungen werden als `@"id"` eingefügt.
- OCS-Antworten gelten mit `statuscode` 100 (OCS v1) oder 200–299 (OCS v2, spiegelt den
  HTTP-Status) als erfolgreich; eine gesendete Nachricht kommt als `201`.
- „Gruppe melden“ öffnet das Feedback-Formular per Navigator mit vorausgefülltem Text (Name und
  Beitrittslink); ein Bereich wird nicht vorausgewählt.
- Das Modul „Chats“ steht unter Mehr in der Kategorie Campus; die Tab-Leiste bleibt unverändert.
- Fotos gehen standardmäßig **ohne** Aufnahmeort: Wer den Ort teilen will, schaltet ihn pro Foto
  bewusst ein. Lässt sich der Ort nicht sicher entfernen, sendet die App nicht.
- Das „+“ enthält bewusst nicht alles aus dem „+“ der Talk-App: **Standort teilen** bräuchte einen
  Kartendienst und den Gerätestandort (ein weiterer Drittanbieter, neue Berechtigung), **Kontakte
  teilen** bräuchte Zugriff auf das Adressbuch, **Teilen aus Nextcloud** liefe über den
  getrennten Dateiexplorer mit eigenem App-Passwort (§ 13, oben). Alle drei bleiben Ausbau und
  setzen eine eigene Entscheidung voraus.
- Kamera und Mikrofon fragt die App erst beim ersten Gebrauch an, nie beim Start. Das Mikrofon läuft
  nur, solange die Aufnahmeleiste sichtbar ist.
- **Ganzer Verlauf auf dem Gerät.** Wie bei Messengern holt die App jeden Chat vollständig auf
  das Gerät (höchstens 5000 Nachrichten pro Chat) und hält ihn im verschlüsselten Cache, in
  Blöcken zu 250 Nachrichten. Beim Aktualisieren der Chatliste gleicht sie jeden Chat mit Talk ab:
  erst die neueste Seite (100), dann ältere Seiten zu 200, bis sie den gespeicherten Stand trifft.
  Fehlt noch ältere Geschichte, lädt sie pro Runde höchstens zehn weitere Seiten nach, die Chats
  mit der jüngsten Aktivität zuerst. Eine leere oder fehlgeschlagene Antwort lässt den
  gespeicherten Verlauf stehen. Leert jemand den Verlauf in Talk (`history_cleared`), verwirft die
  App alles davor. Im Arbeitsspeicher bleiben nur die zwölf zuletzt aktiven Chats bereit.
- **Abschnitte sind Talk-Schlagworte** statt einer eigenen lokalen Liste: So sind sie dieselben wie
  in Talk im Browser und gehen beim Gerätewechsel nicht verloren. Dafür liegen ihre Namen und
  Zuordnungen beim Konto auf der Instanz; die Datenschutzhinweise sagen das. Abmelden löscht nur
  den lokalen Cache, die Schlagworte bleiben in Talk.

**Nicht bestätigt, daher an Capabilities gebunden**

- Zeichensatz des `joinUrl`-Tokens: angenommen `[A-Za-z0-9]{4,64}`.
- Archiv-Endpunkt (`archived-conversations-v2`) und das Feld `isSensitive`: ohne Capability
  ausgeblendet beziehungsweise wie „sensibel“ behandelt.
- Verzeichnis-Sichtbarkeit: `listable = 1` (alle angemeldeten Konten der Instanz).

**Bekannte Lücken**

- Schlägt nach dem Anlegen einer Gruppe das Setzen von Beschreibung, Tags oder Sichtbarkeit fehl,
  existiert die Gruppe in Talk ohne Tags. Die App bietet dann **nicht** erneut „Erstellen“ an
  (sonst entstünde eine zweite Gruppe), sondern meldet das, führt wie beim Erfolg zur zweiten
  Moderation und in den Chat; Standort und Kategorie lassen sich über die Optionen der Gruppe (langer Druck in der Chatliste)
  nachtragen.
  Ein automatischer Wiederholversuch fehlt.
- Nicht mit einem echten Konto geprüft (Vorgabe): Login Flow v2, Verzeichnis, Beitritt, Chat,
  Erstellen, Tags, Melden, Hinweise und Widerruf. Die manuelle Abnahme steht als Release-Gate in
  [`product/mvp.md`](product/mvp.md) § 6.
- Die offenen organisatorischen Punkte aus § 11 bleiben offen.
