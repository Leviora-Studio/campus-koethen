# Campus-Standorte

Campus Köthen App · `AGPL-3.0-only` · Copyright © 2026 Leviora Studio and Jona Loreen Sommer

Die Hochschule Anhalt hat drei Standorte, die diese App abdeckt: **Köthen**, **Bernburg** und
**Dessau**. Ein Standort entscheidet, was **zuerst** erscheint. Er blendet nichts aus: Wer in Köthen
studiert, isst vielleicht in Dessau.

## 1. Die Wahl

- Im Einrichtungsassistenten gibt es den Schritt „Dein Standort“ (Schritt 3 von 9, direkt nach der
  Begrüßung und vor allem, was er vorbelegt). Es ist eine Einfachauswahl, **nichts ist vorgewählt**,
  und der Schritt lässt sich überspringen.
- In den Einstellungen unter „Standort“ lässt sich die Wahl jederzeit ändern.
- Gespeichert wird sie lokal (`site.preferred.v1`: `koethen`, `bernburg` oder `dessau`). Ohne Wahl
  verhält sich die App wie für Köthen.

## 2. Was sie bewirkt

| Bereich        | Wirkung                                                                                                                                                                                                                         |
| -------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Mensa          | Die Mensen des eigenen Standorts stehen zuerst und sind in der Auswahl unter einer Standortüberschrift gruppiert (nur, wenn mehr als ein Standort angeboten wird). Ohne eigene Wahl zeigt die App die erste Mensa des Standorts |
| Lageplan       | Die Offline-Übersicht öffnet den gewählten Standort. Die Standortauswahl im Lageplan ändert die Einstellung nicht. Raum- und Gebäudelinks führen zum verlinkten Etagenplan.                                                     |
| Kontakte       | Die Bereiche sind nach Standort gegliedert, der eigene zuerst; Überschriften nur, wenn mehr als ein Standort Bereiche hat                                                                                                       |
| Hochschulsport | Die Kurse sind nach Standort gruppiert, der eigene zuerst (ohne Wahl Köthen), danach „Standortübergreifend“. Die Filter-Chips stehen auf „Alle“ und ändern die Einstellung nicht                                                |

Eine **von Hand gewählte Mensa** hat Vorrang vor der Standort-Vorauswahl. Das
**Standardgebäude** gilt für Etagenpläne innerhalb seines Standorts.

## 3. Herkunft der Standortangabe

| Quelle          | Feld                                                                                                  | Fehlt es?                                 |
| --------------- | ----------------------------------------------------------------------------------------------------- | ----------------------------------------- |
| Kartenkatalog   | `siteKey` je Gebäude (`packages/campus-map`, validiert)                                               | Köthen. Alle bisherigen Pläne sind Köthen |
| Mensen          | `site` in `/v1/canteens` aus `canteens.config.ts` (`siteKey`)                                         | unbekannt: die App ordnet sie hinten ein  |
| Kontaktbereiche | `site` in `/v1/contacts/areas*` aus dem CMS-Feld `site` (Aufzählung)                                  | Köthen                                    |
| Hochschulsport  | `site` in `/v1/sports`, im Worker aus Name, dann Slug des anny-Eintrags ([sports.md](sports.md) §4.4) | leer: „Standortübergreifend“              |

Die App kennt keine Standortlisten außerhalb dieser Felder. Ein weiterer Standort ist eine Änderung
am Enum `CampusSite` (App), `CAMPUS_SITES` (Backend) und `SITE_KEYS` (Kartenpaket) zugleich.

## 4. Stand der Daten

- **Mensen:** Dessau (`location_id` 13) und Bernburg (`8`) sind angebunden und liefern echte Pläne.
- **Lagepläne:** Für Bernburg, Dessau und Köthen sind schematische Standortübersichten mit
  Gebäudeverzeichnis gebündelt. Etagenpläne gibt es für vier Gebäude in Köthen.
  Details und vollständige SVG-Fassungen in [campus-map.md](campus-map.md).
- **Kontakte:** Das CMS-Feld ist neu. Bereits gepflegte Bereiche gelten als Köthen, bis sie neu
  gespeichert werden; Bereiche für Bernburg und Dessau legt die Redaktion an.
