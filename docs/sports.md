<!-- Campus Köthen App · AGPL-3.0-only · Copyright © 2026 Leviora Studio and Jona Loreen Sommer -->

# Hochschulsport (Kursübersicht über anny)

**Status:** Konzeption, noch nicht umgesetzt. Stand der Quelldaten: 06.12.2026.

Die App zeigt alle Kurse des Hochschulsports an den drei Standorten Köthen, Bernburg und Dessau.
Zu jedem Kurs steht, welche Karte man dafür braucht. Ein Link öffnet die Buchungsseite auf
[anny](https://anny.co/b/hochschulsport). Gebucht wird ausschließlich dort. Die App kennt kein
anny-Konto, kein Login und keine Buchung.

## 1. Umfang

**Enthalten**

- Alle Kurse aller Standorte. Der eigene Standort (`site.preferred.v1`) steht zuerst, nichts wird
  ausgeblendet (wie in [sites.md](sites.md)).
- Je Kurs: Name, Standort, nötige Karte, Hinweis „Nur für Mitarbeitende“, bei SPECIAL-Kursen
  beide Gebühren (Studierende und Mitarbeitende), Link zu anny.
- Ein Kartenbereich mit GYM-CARD und FLEX-CARD (Preis für Studierende und Mitarbeitende,
  Kauf-Link) sowie einem Info-Link zur SPECIAL-CARD.
- Ein eigener Bereich „Aktionen“ für einmalige Veranstaltungen.
- Einträge ohne erkennbare Karte erscheinen mit „Infos auf anny“.
- Einträge ohne erkennbaren Standort erscheinen unter „Standortübergreifend“.
- Hinweis „Angaben ohne Gewähr“ zu Preisen und Kartenangaben.
- Das Modul ist wie alle anderen Module in der Navigation einstellbar.

**Nicht enthalten**

- Beschreibungstexte, Bilder, Kursleitung, Hallen und E-Mail-Adressen aus anny.
- Termine, freie Plätze und Belegung.
- Login bei anny, eigene Buchungen, Buchen oder Stornieren aus der App, Kartenkauf in der App.
- Maschinelle Übersetzung der Kursnamen.

## 2. Datenfluss

Hochschulsport-Daten sind öffentliche Campusdaten und laufen über den serverseitigen Pfad (Pfad 1
in [data-sources.md](data-sources.md)), genau wie Mensa und öffentliche Kalender:

```text
anny Customer API (öffentlich, ohne Token)
   → Campus-Worker: Abruf, Zod-Validierung, Zuordnung
   → PostgreSQL (operative Datenbank)
   → Campus API GET /v1/sports
   → App (hive_ce-Cache) → Link öffnet anny im Browser
```

- Die App ruft `b.anny.co` **nie** direkt ab. Sie öffnet nur fertige Links aus der Campus API im
  externen Browser.
- Es gibt kein anny-Token, keinen OAuth-Client und keine Anbindung persönlicher anny-Konten.

## 3. Quelle

| Zweck                    | Aufruf                                                                      |
| ------------------------ | --------------------------------------------------------------------------- |
| Kurse und Kartenprodukte | `GET {base}/organizations/{slug}/resources?page[size]=50&page[number]={n}`  |
| Leistungen je Eintrag    | `GET {base}/resources/{resourceSlug}/services`                              |
| Buchungslink (nur Link)  | `{bookingBase}/{resourceSlug}`, zum Beispiel `https://anny.co/b/book/zumba` |

- `base` = `https://b.anny.co/api/v1`, `slug` = `hochschulsport`, `bookingBase` =
  `https://anny.co/b/book`. Alle drei kommen aus dem Environment.
- Header `Accept: application/vnd.api+json`. Antwortformat JSON:API (`data[].id`,
  `data[].attributes`, `meta.page.last-page`).
- Der Client sendet einen eigenen, neutralen `User-Agent` ohne Personen- oder Projektdaten. Mit dem
  Standard-User-Agent von Python (`Python-urllib`) antwortete anny am 06.12.2026 mit `403`, mit
  `curl` und einem neutralen eigenen Wert mit `200`.
- `page[size]` ist auf 1–50 begrenzt. Am 06.12.2026 waren es 73 Einträge auf zwei Seiten.
- Ein vollständiger Abruf umfasst damit etwa 75 Anfragen. Die öffentliche Grenze von anny liegt bei
  150 Lese-Anfragen pro Minute und höchstens 4 identischen Anfragen pro Sekunde. Bei `429` gilt
  `Retry-After`.
- Verwendete Felder des Eintrags: `id`, `slug`, `name`, `bookings_enabled`. Verwendete Felder der
  Leistung: `name`, `price`. Alles andere wird verworfen, insbesondere `description`,
  `plain_description`, `email`, Bilder und Koordinaten.

## 4. Zuordnung

Die Zuordnung ist eine reine, getestete Funktion im Backend. Sie wertet Namen aus, weil anny keine
eigenen Felder für Karte, Zielgruppe, Standort oder Art des Eintrags hat. Die Regeln gelten in
dieser Reihenfolge.

### 4.1 Art des Eintrags

| Regel                                                        | Art      | Beispiel                                               |
| ------------------------------------------------------------ | -------- | ------------------------------------------------------ |
| Name beginnt mit `GYM-CARD`, `FLEX-CARD` oder `SPECIAL-CARD` | `card`   | „GYM-CARD - WiSe26/27“                                 |
| Name enthält ein Datum `TT.MM.JJJJ`                          | `action` | „Darm-Vital-Check in Köthen 14.12.2026“                |
| Keine Leistung oder `bookings_enabled = false`               | `info`   | „Info - Reiten in Bernburg“, „Tennis Dessau SPORTPARK“ |
| Leistungen ergeben eine bekannte Karte (4.2)                 | `course` | „Volleyball Köthen“                                    |
| Alles andere                                                 | `info`   | „Kegelbahn Bernburg“, „Klettern Dessau“                |

`card`-Einträge erscheinen nicht in der Kursliste, sondern im Kartenbereich. Der Kartentyp ergibt
sich aus dem Namensanfang. Die Preise kommen aus Leistungen wie „GYM-CARD - Studierende“ und
„GYM-CARD - Mitarbeitende“. Die SPECIAL-CARD hat keine Leistung und wird nur als Info-Link gezeigt.

### 4.2 Nötige Karte (aus den Namen der Leistungen)

| Name der Leistung                                   | Karte     | Preise                         |
| --------------------------------------------------- | --------- | ------------------------------ |
| `Anmeldung mit FLEX-CARD`                           | `flex`    | keine                          |
| `Anmeldung mit GYM-CARD`                            | `gym`     | keine                          |
| beginnt mit `SPECIAL-CARD`, enthält `Studierende`   | `special` | `price` → Gebühr Studierende   |
| beginnt mit `SPECIAL-CARD`, enthält `Mitarbeitende` | `special` | `price` → Gebühr Mitarbeitende |
| `Anmeldung Gesundheitskurs`                         | `none`    | keine                          |
| `Mitarbeiterkurs`                                   | `none`    | keine (Zielgruppe siehe 4.3)   |

- Alle Leistungen eines Eintrags müssen zur selben Karte führen. Sonst, oder bei einem unbekannten
  Namen, wird der Eintrag zu `info` („Infos auf anny“). Es wird nie geraten.
- Fehlt bei SPECIAL eine der beiden Gebühren, bleibt sie leer und wird nicht angezeigt.
- Vergleiche ignorieren Groß-/Kleinschreibung und überzählige Leerzeichen.

### 4.3 Zielgruppe

`staff` („Nur für Mitarbeitende“), wenn eine Leistung `Mitarbeiterkurs` heißt **oder** der Name
des Eintrags `Mitarbeitende` oder `Mitarbeiter` enthält. Sonst `all`. Die zweite Regel ist nötig:
„Fitness für Mitarbeitende Bernburg“ hat als Leistung nur „Anmeldung Gesundheitskurs“.
Mitarbeitendenkurse werden angezeigt und gekennzeichnet, nicht ausgeblendet.

### 4.4 Standort

Erst der Name, dann der Slug, jeweils als ganzes Wort und mit `ö`/`o`/`oe` gleichwertig:
`Köthen` → `koethen`, `Bernburg` → `bernburg`, `Dessau` → `dessau`. Die Werte sind dieselben wie
`CAMPUS_SITES` im Backend und `CampusSite` in der App. Ohne Treffer bleibt der Standort leer, und
die App zeigt den Eintrag unter „Standortübergreifend“. Koordinaten werden nicht ausgewertet.

### 4.5 Stand der Zuordnung am 06.12.2026

Die Regeln wurden am 06.12.2026 gegen die Live-Daten durchgespielt. Die 73 Einträge ergeben:

- 3 Kartenprodukte (GYM-CARD, FLEX-CARD, SPECIAL-CARD-Info)
- 3 Aktionen (Darm-Vital-Check je Standort)
- 8 Info-Einträge: ohne Leistung oder nicht buchbar (Campus Care, Reiten Bernburg, Kanupolo Dessau,
  Padel Tennis, Squash und Tennis Dessau SPORTPARK) oder mit unbekannter Leistung (Kegelbahn
  Bernburg, Klettern Dessau)
- 59 Kurse: 28 Köthen, 21 Bernburg, 10 Dessau. Karte: 34 FLEX, 3 GYM, 13 SPECIAL, 9 ohne Karte.
  Davon 6 nur für Mitarbeitende (Pausenexpress an drei Standorten, Yoga Bernburg, Fitness für
  Mitarbeitende in Bernburg und Dessau).

Campus Care hat keinen Standort im Namen und erscheint unter „Standortübergreifend“.
„Learn to swim“ (Köthen) hat nur eine SPECIAL-Gebühr für Studierende (50 €).

## 5. Speicherung

Neue Prisma-Modelle in der operativen Datenbank (Muster: `Canteen`/`SyncRun`):

- `SportsOffer`: stabile Quell-ID (`sourceResourceId`, Upsert-Schlüssel), `sourceSlug`, `name`,
  `kind` (`course` | `action` | `info`), `site` (nullable), `card` (`flex` | `gym` | `special` |
  `none`, nullable bei `info`/`action`), `audience` (`all` | `staff`), `priceStudents` und
  `priceStaff` (`Decimal`, nullable), `active`, `lastSeenAt`.
- `SportsCard`: `type` (`gym` | `flex` | `special`), `sourceResourceId`, `sourceSlug`, `name`,
  `priceStudents`, `priceStaff` (`Decimal`, nullable), `active`, `lastSeenAt`.
- `SportsSyncRun`: Beginn, Ende, Status (`success` | `failed` | `empty` | `partial`),
  Anzahl Einträge, klassifizierter Fehlercode ohne Fremdtext.

Regeln:

- Eine leere, ungültige, unvollständige (nicht alle Seiten oder nicht alle Leistungen) oder
  fehlgeschlagene Antwort ändert den Bestand **nicht**. Sie wird nur als Lauf vermerkt.
- Ein Eintrag wird erst `active = false`, wenn er in einem **vollständigen, erfolgreichen** Lauf
  fehlt. Er wird nicht gelöscht, damit ein Fehler bei anny nicht die Liste leert.
- Es gibt keine Logs (AGENTS.md §3). Diagnose nur über `SportsSyncRun`.

## 6. Campus API

`GET /v1/sports?locale=de|en&site=koethen|bernburg|dessau` (Parameter optional, validiert).
`site` filtert nur, wenn gesetzt. Die App lädt ohne `site` und sortiert selbst.

```json
{
  "data": {
    "cards": [
      {
        "type": "gym",
        "name": "GYM-CARD - WiSe26/27",
        "priceStudents": "35.00",
        "priceStaff": "70.00",
        "bookingUrl": "https://anny.co/b/book/hs-gym-card"
      }
    ],
    "offers": [
      {
        "id": "<eigene UUID>",
        "name": "Bogenschießen Köthen",
        "kind": "course",
        "site": "koethen",
        "card": "special",
        "audience": "all",
        "priceStudents": "10.00",
        "priceStaff": "20.00",
        "bookingUrl": "https://anny.co/b/book/bogenschiessen"
      }
    ]
  },
  "meta": {
    "requestedLocale": "en",
    "resolvedLocale": "de",
    "translationFallback": true,
    "lastSuccessfulSyncAt": "2026-12-06T18:00:00.000Z",
    "dataStale": false
  }
}
```

- `id` ist eine eigene ID. Die anny-ID wird nicht ausgeliefert. Der anny-Slug steckt nur im fertigen
  `bookingUrl`, analog zu `googleOpenUrl` (AGENTS.md §7).
- Geldwerte als Dezimal-String, nie als Float.
- Kursnamen sind deutscher Quelltext. Bei `locale=en` ist `translationFallback = true`. Die Texte zu
  `kind`, `card`, `audience` und `site` liefert die App über ARB.
- Nur `active` Einträge. Sortierung: Name.
- `dataStale`, wenn der letzte erfolgreiche Lauf älter als `SPORTS_STALE_AFTER_MINUTES` ist.

## 7. Abrufregeln

| Regel           | Wert                                                                            |
| --------------- | ------------------------------------------------------------------------------- |
| Feature-Flag    | `SPORTS_ENABLED`, Standard `true`                                               |
| Intervall       | alle 6 Stunden (`SPORTS_SYNC_CRON="0 */6 * * *"`), plus beim Start              |
| Quelle          | `SPORTS_SOURCE_BASE_URL`, `SPORTS_ORGANIZATION_SLUG`, `SPORTS_BOOKING_BASE_URL` |
| Timeout / Retry | `SPORTS_HTTP_TIMEOUT_MS` 15 s, 2 Versuche bei 5xx/429/Transportfehler           |
| Abstand         | `SPORTS_REQUEST_SPACING_MS` 500 ms (ein Lauf ≈ 40 s, unter der anny-Grenze)     |
| Größenschutz    | `SPORTS_MAX_RESPONSE_BYTES`, Standard 2 MB je Antwort                           |
| Veraltet ab     | `SPORTS_STALE_AFTER_MINUTES`, Standard 1440                                     |
| Manueller Sync  | administratives CLI-Kommando, kein öffentlicher Sync-Endpunkt                   |
| Tests           | nur gegen anonymisierte Fixtures unter `apps/backend/test/fixtures/anny/`       |

## 8. App

- Neues Modul `AppModule.sports` (`storageValue: 'sports'`, Kategorie `campus`, eigene Route). Es ist
  damit wie alle Module in der Navigation einstellbar und erscheint sonst unter „Mehr“. Die
  Standardbelegung der Navigation ändert sich nicht.
- Feature-Ordner `apps/mobile/lib/features/sports/` mit `data`, `domain`, `application`,
  `presentation`. Repository über die Campus API (dio), Cache in `hive_ce`, Riverpod.
- Aufbau des Bildschirms:
  1. Kurzer Hinweis: Angebot des Hochschulsports der Hochschule Anhalt, Buchung über anny. Preise
     und Kartenangaben ohne Gewähr.
  2. **Karten:** GYM-CARD, FLEX-CARD mit beiden Preisen und Link, SPECIAL-CARD als Info-Link
     („Gebühr je Kurs“).
  3. **Aktionen:** einmalige Veranstaltungen mit Standort und Link.
  4. **Kurse** nach Standort gruppiert, eigener Standort zuerst, danach „Standortübergreifend“.
     Filter-Chips „Alle / Köthen / Bernburg / Dessau“, Vorauswahl „Alle“.
- Kurs-Zeile: Name, Kartenhinweis als Text mit Symbol („FLEX-CARD“, „GYM-CARD“, „SPECIAL · 10 € /
  20 €“, „Ohne Karte“, „Infos auf anny“), Kennzeichnung „Nur für Mitarbeitende“ als Text. Nie nur
  über Farbe. Tippen öffnet `bookingUrl` im externen Browser.
- SPECIAL-Preise mit Beschriftung: „Studierende 10 € · Mitarbeitende 20 €“. Fehlt ein Preis, entfällt
  dieser Teil.
- Offline: Cache mit Hinweis auf das Alter der Daten, wie bei der Mensa. Leerer Zustand und
  Fehlerzustand mit Link auf `https://anny.co/b/hochschulsport`.
- Alle sichtbaren Texte in `app_de.arb` und `app_en.arb`. Touch-Ziele ≥ 48 dp, Screenreader-Labels,
  dynamische Schriftgrößen, Design-Tokens statt Hexwerten.

## 9. Dokumentation, die mit der Umsetzung angepasst wird

- [data-sources.md](data-sources.md): neuer Abschnitt „anny.co — Hochschulsport“ (Endpunkte,
  beobachtete Eigenheiten, Abrufregeln) und Eintrag in der Übersicht „Serverseitige Quellen“.
- [api.md](api.md) und `packages/openapi`: `GET /v1/sports`.
- [product/mvp.md](product/mvp.md): Abschnitt Umfang und fachliche Anforderung Hochschulsport.
- [sites.md](sites.md): Zeile „Hochschulsport“ in der Wirkungstabelle und Herkunft der Standortangabe.
- [architecture.md](architecture.md): Modul `sports` im Backend und in der App.
- `AGENTS.md` §2.1: `anny.co` in den Satz „Kein direkter Zugriff … aus der App“ aufnehmen; Links im
  Browser öffnen bleibt erlaubt.
- Diese Datei: Status auf „umgesetzt“ setzen.
