# Fixtures: anny.co (Hochschulsport)

Lesend abgerufen am 06.12.2026 von der öffentlichen Customer API
(`https://b.anny.co/api/v1`, Organisation `hochschulsport`) und auf die genutzten Felder reduziert.
Konzeption und Regeln: [`docs/sports.md`](../../../../../docs/sports.md).

| Datei                    | Inhalt                                                                         |
| ------------------------ | ------------------------------------------------------------------------------ |
| `resources-page-1.json`  | Liste, Seite 1 (50 Einträge). Felder: `id`, `slug`, `name`, `bookings_enabled` |
| `resources-page-2.json`  | Liste, Seite 2 (23 Einträge)                                                   |
| `services.json`          | Leistungen aller 73 Einträge, nach Slug. Felder: `id`, `name`, `price`         |
| `demo-resources.json`    | **Demo:** synthetische Grenzfälle (unbekannte und gemischte Leistung, …)       |
| `demo-services.json`     | **Demo:** Leistungen zu `demo-resources.json`                                  |
| `demo-empty-list.json`   | **Demo:** leere Liste                                                          |
| `demo-missing-page.json` | **Demo:** Seite 1 von 2, die zweite Seite fehlt                                |
| `demo-invalid.txt`       | **Demo:** ungültiges JSON (absichtlich nicht parsebar)                         |
| `demo-rate-limited.json` | **Demo:** Beschreibung einer `429`-Antwort mit `Retry-After`                   |

Entfernt wurden `description`, `plain_description`, `email`, Bilder, Koordinaten und alle anderen
nicht genutzten Felder. Die Einträge enthalten keine Personendaten. Alle `demo-*`-Dateien sind
erfunden und als Demo gekennzeichnet; sie stammen nicht von anny.

Tests greifen nie auf das Netz zu. Diese Dateien werden nicht zur Laufzeit geladen, nur von Tests
und vom CLI-Kommando `sync:sports -- --fixture`.
