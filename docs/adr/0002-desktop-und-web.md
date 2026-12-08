# ADR-0002 — Eine Flutter-App für alle Plattformen, zuerst macOS; Windows und Web später

Campi Anhalt App · `AGPL-3.0-only` · Copyright © 2026 Leviora Studio and Jona Loreen Sommer

| Feld          | Wert                                                                          |
| ------------- | ----------------------------------------------------------------------------- |
| Status        | **Angenommen**                                                                |
| Datum         | 2026-12-08                                                                    |
| Autor         | Erik Engler                                                                   |
| Vorgabe       | Erik, 2026-12-08: zuerst nur macOS über den App Store; Windows und Web später |
| Ticket        | —                                                                             |
| Ersetzt       | —                                                                             |
| Ersetzt durch | —                                                                             |

## 1. Kontext

Campi Anhalt gibt es heute für iOS und Android. Beide Versionen kommen aus einer gemeinsamen
Flutter-Codebasis in `apps/mobile`. Studierende sollen die App künftig auch am Rechner nutzen
können. Außerdem ist eine schlanke Webversion mit öffentlichen Inhalten gewünscht.

Ausgangslage im Code (Stand dieses ADR):

- `apps/mobile` hat die Plattformziele `android`, `ios` und `web`. `macos/` und `windows/` gibt
  es noch nicht.
- Die meisten Plugins unterstützen macOS und Windows bereits, darunter `flutter_secure_storage`,
  `file_selector`, `path_provider`, `shared_preferences`, `url_launcher`, `share_plus`,
  `package_info_plus`, `flutter_local_notifications`, `flutter_timezone`, `image_picker`,
  `pdfrx` und `flutter_zxing` (Lesen und Erzeugen von QR-Bildern).
- Nur auf Mobilgeräten verfügbar sind `home_widget`, der Kamera-Scan von `flutter_zxing`
  (auf dem Desktop nur mit `camera_desktop`) und `app_settings` auf Windows.
- Eigener nativer Code ohne Desktop-Gegenstück: Mensakarte (NFC), Sprachaufnahme,
  Foto-Standort, Moodle-Audio, Hintergrundabruf und Mail-Benachrichtigungen. Hintergrundabruf
  und Mail-Benachrichtigungen sind bereits auf Android und iOS begrenzt. Die übrigen Kanäle
  würden auf dem Desktop eine `MissingPluginException` auslösen.
- `appSecureStorage()` setzt bisher nur `IOSOptions`. Auf macOS würden ohne eigene Optionen die
  Standardwerte des Plugins gelten (`KeychainAccessibility.unlocked`), also nicht die auf iOS
  bewusst gewählte Klasse `first_unlock_this_device`.

## 2. Entscheidung

1. **Eine App für alle Plattformen.** iOS, Android, macOS und später Windows werden aus derselben
   Codebasis `apps/mobile` gebaut. Es gibt kein getrenntes Desktop-Projekt. Screens, Logik,
   Datenzugriff, Übersetzungen und Design-Tokens bleiben gemeinsam.
2. **Das Layout richtet sich nach der Fenstergröße, nicht nach der Plattform.** Ein schmales
   Fenster zeigt die Handy-Navigation, ein breites eine seitliche Navigation mit begrenzter
   Inhaltsbreite. Davon profitieren auch iPads.
3. **Was eine Plattform kann, wird zentral abgefragt.** Funktionen ohne Unterstützung auf der
   laufenden Plattform werden ausgeblendet und nicht erst beim Aufruf abgefangen.
4. **Erster Schritt ist nur macOS.** Die macOS-App wird regulär über den Mac App Store verteilt
   (§ 4).
5. **Windows kommt später** und bekommt vor dem Start ein eigenes ADR (§ 6).
6. **Die Webversion kommt später** als eigene, schlanke App unter `apps/web` und bekommt vor dem
   Start ein eigenes ADR (§ 7).

## 3. Rollen

Für die macOS-App gilt dieselbe Rollenverteilung wie für iOS und Android (AGENTS.md § 1):

- **Entwicklung und Bereitstellung über die App Stores:** Erik Engler, handelnd unter
  „Leviora Studio“.
- **Betrieb des Campus-Backends und Herausgabe der redaktionellen Inhalte:** die
  Studierendenschaft der Hochschule Anhalt. Die macOS-App nutzt dieselbe Campus API wie die
  mobilen Apps. Am Backend ändert sich nichts.
- Die Hochschule Anhalt hat keine dieser Rollen. Campi Anhalt bleibt eine unabhängige,
  inoffizielle App, auch auf dem Mac.

Für die spätere Webversion gilt eine andere Rollenverteilung, siehe § 7.

## 4. macOS

### 4.1 Plattformziel und Kennungen

- `apps/mobile` bekommt das Plattformziel `macos` (`flutter create --platforms=macos`).
- Die macOS-App verwendet **dieselbe Bundle-ID wie iOS, `campus-koethen`**, und wird im
  **bestehenden App-Eintrag** in App Store Connect als weitere Plattform ergänzt
  (Universal Purchase). Es entsteht keine neue App und keine neue Store-Kennung. Das entspricht
  der Regel aus AGENTS.md § 1, Store-Kennungen nicht zu ändern.
- Die Mindestversion von macOS wird bei der Umsetzung festgelegt. Sie liegt mindestens bei
  macOS 12, weil `pdfrx` das verlangt.

### 4.2 Funktionsumfang

| Bereich                                                            | macOS                                 |
| ------------------------------------------------------------------ | ------------------------------------- |
| Öffentliche Campusdaten über die Campus API                        | ja                                    |
| Mail, Noten, Moodle, Nextcloud-Dateien, Nextcloud Talk, Anträge    | ja, Regeln aus § 2 gelten unverändert |
| Kalender mit lokaler Zusammenführung                               | ja                                    |
| Campuskarte                                                        | ja                                    |
| Kontaktkarten: QR-Code anzeigen, QR-Bild aus Datei lesen           | ja                                    |
| Kontaktkarten: QR-Code mit der Kamera scannen                      | nein, vorerst                         |
| Mensakarte per NFC                                                 | nein                                  |
| Homescreen-Widget                                                  | nein                                  |
| Sprachaufnahme, Foto-Standort, Moodle-Audio (eigene native Kanäle) | nein, vorerst                         |
| Hintergrundabruf und Mail-Benachrichtigungen                       | nein                                  |

„Vorerst“ heißt: Eine spätere macOS-Umsetzung ist möglich, gehört aber nicht zum ersten Schritt.

Die Direktanbindungen aus AGENTS.md § 2 bleiben auf macOS exakt so eng wie auf iOS und Android:
dieselben Hosts, dieselben Pfade, kein Backend-Proxy, Zugangsdaten nur im Schlüsselbund.

### 4.3 Zugangsdaten und Schlüsselbund

- `appSecureStorage()` bekommt ausdrückliche `MacOsOptions` mit derselben Zugriffsklasse wie auf
  iOS (`first_unlock_this_device`) und ohne Synchronisierung über den iCloud-Schlüsselbund.
- Verwendet wird der Data-Protection-Schlüsselbund (`usesDataProtectionKeychain: true`, Standard
  des Plugins). Dafür braucht die App die Berechtigung `keychain-access-groups` und damit ein
  Provisioning-Profil.
- macOS-Builds werden deshalb immer signiert, auch lokal zum Testen. Unsignierte Builds scheitern
  beim Schlüsselbundzugriff.
- Ein Test sichert ab, dass die macOS-Optionen gesetzt sind, wie bei den iOS-Optionen.

### 4.4 Sandbox und Berechtigungen

Der Mac App Store verlangt die App Sandbox. Die App fordert nur an, was sie tatsächlich braucht:

- `com.apple.security.app-sandbox`
- `com.apple.security.network.client` für Campus API, IMAP/SMTP, EWS, Moodle, Nextcloud und die
  Prüfungsportale
- `com.apple.security.files.user-selected.read-write` für Dateiauswahl, Uploads und das Speichern
  von Anhängen und Dateien
- `keychain-access-groups` (§ 4.3)

Kamera, Mikrofon und Standort werden im ersten Schritt **nicht** angefordert.

### 4.5 Benachrichtigungen

ADR-0001 gilt unverändert: kein Push-Dienst, kein APNs, kein Gerätetoken, kein Server.

- Vorausgeplante lokale Benachrichtigungen dürfen auf macOS genutzt werden, sofern
  `flutter_local_notifications` sie dort zuverlässig plant.
- Kategorien, die einen Hintergrundabruf brauchen (N6 `mail.new`, N7 `talk.message`), gibt es auf
  macOS vorerst nicht. Ihre Schalter werden dort ausgeblendet.

### 4.6 Oberfläche

- Neue App-Hülle: ab einer festgelegten Breite seitliche Navigation statt Navigationsleiste
  unten, begrenzte Inhaltsbreite, Mindestfenstergröße.
- Die zentrale Abfrage der Plattformfähigkeiten (§ 2 Punkt 3) steuert, welche Einträge, Schalter
  und Aktionen sichtbar sind.
- Barrierefreiheit nach AGENTS.md § 9 gilt auch für Maus, Tastatur und große Fenster:
  Tastaturbedienung und Fokusreihenfolge werden geprüft.

### 4.7 Verteilung

- Regulär über den **Mac App Store**, im selben Ablauf wie iOS. Tests vorab über TestFlight für
  macOS.
- **Keine** Verteilung außerhalb des App Stores, also keine notarisierte DMG und kein eigener
  Update-Mechanismus.
- Kein automatisches Deployment aus CI (AGENTS.md § 3). Signieren und Hochladen bleiben lokal.

### 4.8 Übergang bis zur nativen macOS-App

iPhone- und iPad-Apps sind auf Macs mit Apple Silicon standardmäßig über den Mac App Store
verfügbar, sofern das nicht abgewählt wurde. In App Store Connect wird geprüft, wie diese
Einstellung für Campi Anhalt steht, und bewusst entschieden, ob die iPad-Version bis zur nativen
macOS-App verfügbar bleibt. Dabei fehlen dort NFC und das Widget, das Fenster bleibt handygroß,
und Intel-Macs sind ausgeschlossen.

### 4.9 Rechtliches und Store-Angaben

- Die Datenschutzerklärung nennt Apple bereits als Store-Betreiber. Bei der Umsetzung werden die
  rechtlichen Texte, README und `docs/product/mvp.md` darauf geprüft, ob sie Plattformen
  aufzählen, und um macOS ergänzt.
- Unabhängigkeitshinweis auf Deutsch und Englisch, About-Screen und rechtliche Seiten sind
  dieselben wie in der mobilen App.
- Die App-Datenschutzangaben in App Store Connect gelten für den gemeinsamen App-Eintrag und
  werden für macOS geprüft.

### 4.10 CI

Ein zusätzlicher CI-Job baut die macOS-App auf einem macOS-Runner zur Prüfung, ohne Deployment.
Drittanbieter-Actions werden auf Commit-SHAs gepinnt. Wie der CI-Build mit der
Schlüsselbund-Berechtigung umgeht, die ein Provisioning-Profil verlangt, ist offen (§ 10).

## 5. Was sich für iOS und Android ändert

Funktional nichts. Die neue App-Hülle für breite Fenster gilt auf allen Plattformen, also auch
auf iPads und großen Android-Tablets. Die zentrale Abfrage der Plattformfähigkeiten ersetzt
verstreute Plattformprüfungen, ohne das Verhalten auf iOS und Android zu ändern.

## 6. Später: Windows

Windows baut auf derselben Grundlage auf (eine App, Layout nach Fenstergröße, zentrale Abfrage
der Plattformfähigkeiten) und ist danach überwiegend Verpackung und Verteilung. Vor dem Start
wird ein eigenes ADR geschrieben. Absehbar sind:

- **Verteilung:** Microsoft Store als MSIX-Paket. Der Store signiert und aktualisiert die App.
- **Zugangsdaten:** Windows hat weder Keychain noch Keystore. Der Speichermechanismus von
  `flutter_secure_storage` unter Windows wird geprüft, und es wird ausdrücklich entschieden, ob
  er die Anforderung „gerätegebundener Keychain/Keystore“ aus AGENTS.md § 2 erfüllt. Das Ergebnis
  wird in AGENTS.md festgehalten.
- **Kennung:** Die vom Microsoft Store vergebene Paketkennung wird in AGENTS.md § 1 als
  unveränderlich eingetragen.
- **Rechtliches:** Microsoft wird als Store-Betreiber in den Datenschutztexten ergänzt, auf
  Deutsch und Englisch.
- **Build:** Windows-Builds brauchen einen Windows-Rechner oder Windows-Runner mit Visual Studio
  Build Tools einschließlich C++ ATL.

## 7. Später: Webversion

Die Webversion ist eine eigene, schlanke App mit öffentlichen Inhalten. Vor dem Start wird ein
eigenes ADR geschrieben. Festgehalten ist bereits:

- **Ordner:** `apps/web` im selben Monorepo.
- **Technik:** Astro mit Rendering auf dem Server. Interaktive Bausteine wie Datumswechsel oder
  Allergenfilter dürfen als React-Komponenten eingebunden werden.
- **Inhalt:** ausschließlich öffentliche Daten aus der Campus API unter `/v1`, etwa News,
  Mensaplan, Veranstaltungen, Sport, öffentliche Kalender, Kontakte und Bibliothek. Keine
  Anmeldung, keine Zugangsdaten, keine der Direktanbindungen aus AGENTS.md § 2.
- **API-Anbindung:** typisierter Client, erzeugt aus `packages/openapi`.
- **Design:** gemeinsame Quelle für Design-Tokens, aus der Dart-Konstanten und CSS-Variablen
  erzeugt werden, etwa unter `packages/design-tokens`.
- **Rollen:** Erik Engler entwickelt die Webversion. **Betreiberin der Website ist die
  Studierendenschaft der Hochschule Anhalt.** Impressum und Datenschutzerklärung der Website
  richten sich danach und enthalten den Unabhängigkeitshinweis auf Deutsch und Englisch.
- **Betrieb:** keine Zugriffsprotokolle am Webserver oder Reverse Proxy, kein Tracking,
  non-root-Container, kein automatisches Deployment aus CI.
- AGENTS.md bekommt `apps/web` als eigenes System mit der Grenze „nur öffentliche Daten über
  `/v1`“.

## 8. Verworfene Alternativen

- **Getrenntes Desktop-Projekt:** doppelte Pflege von Screens und Logik ohne Nutzen. Flutter
  zeichnet die Oberfläche selbst. Desktop ist nur eine weitere Zielplattform.
- **Nur die iPad-Version auf dem Mac:** kein Code nötig, aber kein Layout für große Fenster, keine
  Intel-Macs und keine Kontrolle über Mac-spezifische Berechtigungen. Höchstens Übergangslösung
  (§ 4.8).
- **Verteilung außerhalb des Mac App Stores:** verlangt Notarisierung und einen eigenen
  Update-Mechanismus. Kein Mehrwert gegenüber dem App Store.
- **Flutter Web für die öffentliche Website:** lange Ladezeit durch die Laufzeitumgebung, schlechte
  Auffindbarkeit in Suchmaschinen, keine Link-Vorschauen und schwächere Barrierefreiheit als
  echtes HTML. Die persönlichen Dienste sind im Browser ohnehin nicht umsetzbar: Es gibt dort
  kein IMAP/SMTP, und die direkten Anbieteraufrufe scheitern ohne verbotenen Backend-Proxy
  an CORS.
- **Reine React-App oder Next.js für die Website:** für überwiegend lesende Inhaltsseiten unnötig
  schwer. React bleibt für einzelne interaktive Bausteine innerhalb von Astro möglich.

## 9. Konsequenzen

- Jede neue Funktion muss angeben, auf welchen Plattformen sie verfügbar ist. Die zentrale
  Abfrage der Plattformfähigkeiten ist der einzige Ort dafür.
- Neue Plugins werden vor der Aufnahme auf ihre macOS-Unterstützung geprüft.
- Jede Änderung an Screens muss auch in breiten Fenstern funktionieren.
- macOS-Builds brauchen immer Signierung und einen Mac.
- Windows und Web sind vorbereitet, aber nicht beschlossen. Ihre ADRs können die Punkte aus § 6
  und § 7 noch ändern.

## 10. Offene technische Punkte

- Wie der macOS-CI-Build mit `keychain-access-groups` und dem nötigen Provisioning-Profil umgeht.
- Mindestversion von macOS (mindestens 12).
- Ab welcher Fensterbreite die seitliche Navigation erscheint.
- Ob die iPad-Version bis zur nativen macOS-App auf dem Mac verfügbar bleibt (§ 4.8).

## 11. Arbeitspakete für macOS

1. In App Store Connect die Verfügbarkeit der iPad-Version auf Apple-Silicon-Macs prüfen und
   entscheiden (§ 4.8).
2. Zentrale Abfrage der Plattformfähigkeiten einführen und alle nur mobil verfügbaren Funktionen
   darüber ausblenden (§ 4.2).
3. Neue App-Hülle für breite Fenster (§ 4.6).
4. `macos/` anlegen: Bundle-ID, Signierung, Sandbox und Berechtigungen, App-Icon aus den
   vorhandenen Markenassets (§ 4.1, § 4.4).
5. `MacOsOptions` in `appSecureStorage()` mit Test (§ 4.3).
6. Benachrichtigungen auf macOS prüfen und Schalter für Kategorien mit Hintergrundabruf
   ausblenden (§ 4.5).
7. Rechtliche Texte, README und `docs/product/mvp.md` prüfen und ergänzen (§ 4.9).
8. CI-Job für den macOS-Build (§ 4.10).
9. Manuelle Prüfung aller Funktionen auf einem Mac, dann TestFlight und Einreichung im
   Mac App Store (§ 4.7).
