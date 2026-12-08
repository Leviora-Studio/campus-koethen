# Nextcloud-Dateiexplorer

Campi Anhalt App · `AGPL-3.0-only` · Copyright © 2026 Leviora Studio and Jona Loreen Sommer

---

## 1. Zweck und Systemgrenze

Das Modul zeigt die persönlichen Dateien des angemeldeten Kontos in der Nextcloud-Instanz der
Hochschule Anhalt. Die App verbindet sich **direkt vom Gerät** und ausschließlich mit der exakten
Origin `https://cloud.hs-anhalt.de`. Campus API, Strapi und Worker sind nicht beteiligt und erhalten
weder Zugangsdaten noch Dateinamen, Metadaten oder Dateiinhalte.

Der freigegebene Umfang umfasst:

- Anmeldung über den offiziellen Nextcloud Login Flow v2 im Systembrowser;
- Ordner auflisten und öffnen, nach Name, Änderungsdatum oder Größe sortiert, jeweils auf- oder
  absteigend (Ordner stehen immer vor Dateien; ein neu gewähltes Kriterium beginnt mit Namen A–Z
  beziehungsweise dem Neuesten und Größten zuerst);
- accountgebundene Favoritenpfade im sicheren Schlüsselspeicher verwalten;
- Dateien bis 25 MiB bewusst laden und im vorhandenen lokalen Dokumentbetrachter öffnen oder über
  dessen explizite Teilen-/Speichern-Aktion an das Betriebssystem übergeben;
- eine bewusst ausgewählte lokale Datei in den gerade sichtbaren Ordner hochladen, ohne eine
  vorhandene Datei gleichen Namens still zu überschreiben;
- eine Datei oder einen Ordner erst nach Bestätigung dauerhaft löschen; bei Ordnern weist der
  Dialog ausdrücklich darauf hin, dass der gesamte Inhalt rekursiv betroffen ist;
- Verbindung trennen und das ausgegebene App-Passwort widerrufen. Laufende Uploads und Downloads
  bricht das Trennen sofort ab, und das Veröffentlichen einer Kontaktkarte endet vor dem nächsten
  Schritt, nicht erst nach der Antwort des Servers auf den Widerruf.

Nicht enthalten sind Umbenennen, Verschieben, Freigaben jeder Art (insbesondere öffentliche
Links; das ist ausdrücklich so entschieden), Versionsverwaltung, Synchronisation im Hintergrund und
frei konfigurierbare Server. Freigaben erstellt die Person in Nextcloud selbst.

## 2. Anmeldung

Campi Anhalt verwendet [Nextcloud Login Flow v2](https://docs.nextcloud.com/server/stable/developer_manual/client_apis/LoginFlow/index.html):

1. Die App sendet einen anonymen `POST` an `/index.php/login/v2`. Ihr User-Agent
   `Campi Anhalt (Dateien)` wird zum Namen des App-Passworts unter „Geräte & Sitzungen“.
   Er besteht nur aus druckbarem ASCII, weil `dart:io` ein „ö“ als einzelnes Latin-1-Byte sendet
   und die Hochschul-Nextcloud darauf mit `500` antwortet.
2. Login- und Poll-URL werden vollständig validiert und müssen auf der exakten erlaubten Origin
   liegen. Die Login-URL wird im **Systembrowser** geöffnet.
3. Die App pollt den zurückgegebenen Endpunkt im vorgesehenen Ein-Sekunden-Abstand. `404` bedeutet
   „noch nicht abgeschlossen“; nur die einmalige `200`-Antwort wird akzeptiert. Nach 20 Minuten
   endet der Vorgang. Ein Poll, der den Server gar nicht erreicht (Verbindungsaufbau gesperrt
   oder fehlgeschlagen, DNS, Connect-Timeout), gilt ebenfalls als „noch nicht abgeschlossen“:
   Android 15+ sperrt das Netz der App, solange der Browser im Vordergrund ist. Ein abgelehnter
   TLS-Handshake bleibt sofort ein Fehler. Gilt identisch für den Talk-Login.
4. `server`, `loginName` und `appPassword` werden streng typisiert geprüft. `server` muss erneut
   exakt `https://cloud.hs-anhalt.de` sein.
5. Über `/ocs/v2.php/cloud/user?format=json` ermittelt die App die tatsächliche Nutzer-ID für den
   DAV-Pfad; `loginName` darf laut Nextcloud davon abweichen.

Das zentrale Hochschulpasswort wird Nextcloud **nicht** von der App übermittelt. SSO beziehungsweise
die Hochschul-Anmeldung findet nur innerhalb des von Nextcloud geöffneten Browserflows statt. Das
ausgestellte App-Passwort ist widerrufbar und wird zusammen mit `loginName`, Nutzer-ID und fester
Server-Origin ausschließlich im gerätegebundenen Keychain/Keystore gespeichert. Öffentlicher
Riverpod-State enthält nur `loginName` und Nutzer-ID, nie App-Passwort oder Poll-Token.
Scheitert die Nutzer-ID-Abfrage, die sichere Speicherung oder trifft ein Abbruch erst nach der
Ausstellung ein, versucht die App das gerade ausgestellte App-Passwort kompensierend zu widerrufen
und entfernt jeden teilweise geschriebenen lokalen Wert. Ein Abbruch, solange der Login-Flow
noch gestartet wird, öffnet den Browser-Login danach nicht mehr.

## 3. WebDAV-Vertrag

Verzeichnislisten laufen per `PROPFIND` mit `Depth: 1` ausschließlich unter
`/remote.php/dav/files/{eigene Nutzer-ID}/…`. Downloads verwenden `GET`, Uploads `PUT` und
Löschvorgänge `DELETE` unter derselben Wurzel. Uploads werden als Stream mit bekannter Länge
gesendet und tragen `If-None-Match: *`: Existiert das Ziel bereits, zeigt die App einen
klassifizierten Konflikt, statt die vorhandene Datei zu ersetzen. Die App kann die eigene
Nutzerwurzel selbst weder hochladen noch löschen.
Ein Löschvorgang ist an den Stand gebunden, den die Liste beim Bestätigen zeigte: Die Liste fragt
je Eintrag den starken `getetag` ab. Eine Datei wird mit `If-Match` gelöscht. Bei einem Ordner
fragt die App unmittelbar vor dem `DELETE` dessen aktuellen ETag mit `PROPFIND` (`Depth: 0`) ab,
denn WebDAV-Server werten `If-Match` nur für Dateien aus. Der ETag eines Ordners ändert sich mit
seinem Inhalt. Hat sich der Eintrag inzwischen geändert oder fehlt er, löscht die App nichts,
meldet das und lädt die Liste neu. Ein schwacher oder fehlerhafter ETag wird verworfen; der Eintrag
wird dann wie bisher ohne diese Bindung gelöscht.
Jeder vom Server gelieferte `href` wird vor Verwendung erneut gegen Schema, Host, Port,
Benutzerinformation und die eigene DAV-Wurzel geprüft. Pfadsegmente `.`/`..`, eingebettete
Separatoren, Steuerzeichen, fremde Nutzerwurzeln, unerwartete Nachfahren und Redirects werden
abgewiesen.

Multistatus-Antworten sind auf 4 MiB beziehungsweise 10.000 Einträge begrenzt. Die Größe wird
schon während der Übertragung gezählt: Eine längere Antwort wird abgebrochen, sobald sie die Grenze
überschreitet, statt zuerst vollständig geladen zu werden. Die App akzeptiert
nur XML mit DAV-Namensraum und erfolgreichem `propstat`, lehnt DTD/Entities sowie fehlerhafte
Metadaten ab und wertet ausschließlich erfolgreiche Eigenschaften aus. Dateidownloads prüfen eine
deklarierte Größe vorab und zählen zusätzlich die tatsächlich
empfangenen Bytes. Oberhalb von 25 MiB wird der In-Memory-Download beendet. Jede abgewiesene
Antwort — ein Fehlerstatus, ein falscher Medientyp, eine zu große Datei — bricht ihre Übertragung
sofort ab, statt im Hintergrund weiterzuladen. Netzwerkantworten,
Pfade und Tokens erscheinen nie in Exceptions oder UI-Fehlern; die Oberfläche erhält nur
klassifizierte Fehler.

Die Vorschau einer geöffneten Datei liegt wie ein geöffneter Chat über der Menüleiste der App; sie
erscheint erst beim Zurückgehen zur Dateiliste wieder.

## 4. Datenhaltung und Löschung

Verzeichnislisten, Metadaten und geladene Dateien bleiben nur im Arbeitsspeicher.
Es gibt keinen Hive- oder SharedPreferences-Cache und keine Hintergrundsynchronisation. Der
Dokumentbetrachter hält eine geladene Datei nur so lange, wie die Ansicht beziehungsweise der
zugehörige Navigationsvorgang lebt. Eine Weitergabe erfolgt ausschließlich nach der bewussten
Teilen-/Speichern-Aktion der nutzenden Person.

Der System-Dateipicker liefert für einen Upload nur Name, MIME-Typ, Größe und einen lesenden
Stream. Campi Anhalt kopiert die Datei nicht in einen eigenen persistenten Cache.

`−` und „Hochschulzugang vollständig löschen“ versuchen zuerst
`DELETE /ocs/v2.php/core/apppassword` mit dem aktuellen App-Passwort. Auch wenn Nextcloud offline
ist oder den Widerruf nicht bestätigt, wird die lokale Berechtigung verifiziert gelöscht. Ein
laufender Browserlogin wird vor der Gesamtlöschung abgebrochen; ein Generationsschutz verhindert,
dass eine verspätete Poll-Antwort das App-Passwort danach erneut schreibt.

## 5. Profilbilder für Kontaktkarten

Die Funktion „Kontaktkarten“ verwendet den bestehenden Nextcloud-Dateizugang. Das ausgewählte Profilbild
bleibt zunächst lokal und wird für die Karte als quadratisches PNG mit höchstens 512 × 512
Pixeln ohne Kamerametadaten neu kodiert. Vor dem Upload muss die Person bestätigen, dass jede
Person mit dem Link die Kopie abrufen kann. Die App legt bei Bedarf `/ZZ-Campi Anhalt` und darin
`Freigegebene Bilder` mit `MKCOL` an; „ZZ“ sortiert den Ordner der App hinter die eigenen Ordner. Nach
jedem `MKCOL` prüft ein `PROPFIND` (`Depth: 0`), dass der Ordner dem eigenen Konto gehört
(`oc:owner-id`) und weder eine erhaltene Freigabe noch ein Mount ist (`oc:permissions` ohne `S`
und `M`). Ein gleichnamiger Ordner, den ein anderes Konto teilt, würde sonst ebenfalls mit 405
antworten, und das Bild landete in dessen Speicher. Für jede Freigabe lädt die App eine eigene
`contact-card-<zufällige 128-Bit-ID>.png` per WebDAV mit `If-None-Match: *` hoch.

Die OCS-Share-API erhält `shareType=3`, `permissions=1` und `expireDate=YYYY-MM-DD`
(drei Kalendertage nach Erstellung). Die App zeigt das bestätigte Datum und nimmt nur den
öffentlichen Link in den QR-Code auf. Die OCS-Antwort muss das erwartete Datum, den exakten
Dateipfad, das eigene Konto als Dateieigentümer und eine öffentliche Nur-Lese-Freigabe für
eine Datei bestätigen. Bei eingeschalteter Föderation kann Nextcloud das Leserecht
zusammen mit dem Föderationsbit bestätigen (`17`). Schreib-, Erstell- und Löschrechte
führen zur Ablehnung. Hat der Server bei einer abgelehnten Antwort dennoch eine Freigabe mit
gültiger ID angelegt, widerruft die App sie sofort. Nextcloud 34 bestätigt öffentliche Links mit `23:59:59` am
gewählten Tag. Die App übernimmt die bestätigte Uhrzeit für die Bereinigung. Die Karte
kann ohne Bild freigegeben werden, wenn Nextcloud die Freigabe ablehnt.

Der öffentliche Abruf erfolgt erst nach „Profilbild laden“, ohne Dateizugang und nur von
`https://cloud.hs-anhalt.de`. Die App akzeptiert `/s/{Token}` und `/index.php/s/{Token}`
mit alphanumerischem Token, fügt `/download` an und folgt höchstens einer von Nextcloud
zurückgegebenen Weiterleitung auf `/public.php/dav/files/{derselbe Token}` derselben Origin.
Sie akzeptiert nur lesbare quadratische PNGs bis 512 Pixel und 2 MiB. Beim bewussten
Speichern liegen Karte, Link und die optionale Bildkopie verschlüsselt auf dem Gerät.
Die übrigen Felder und eine bereits gespeicherte Bildkopie sind auch nach Ablauf offline
verfügbar. Der Link und das Bild gelangen weder an Campus API, Strapi, Telemetrie noch an
App-Protokolle.

Die App hält vor dem Upload einen verschlüsselten Eintrag mit zugehöriger Nutzer-ID,
eindeutigem Dateinamen fest. Alle Kopien liegen in `/ZZ-Campi Anhalt/Freigegebene Bilder`;
frühere Ordner gibt es nicht, weil die Funktion vor der Umbenennung nicht veröffentlicht war. Wenn der Upload einen ETag liefert, wird er gespeichert. Bei
erfolgreicher Freigabe kommen Ablaufdatum und OCS-Freigabe-ID hinzu. Fehlgeschlagene oder unterbrochene Vorgänge bleiben zur Bereinigung vorgemerkt. Die App
entfernt beim nächsten Start fällige Kopien, wenn das zugehörige Konto verbunden ist. Ein
fehlender Zugang oder eine nicht erreichbare Cloud lässt den Eintrag für spätere Starts bestehen.
Eine bereits fehlende Datei gilt als bereinigt. Vor dem Löschen prüft die App Dateityp und
ETag mit `HEAD`. Ein bedingtes `DELETE` schützt vor Änderungen zwischen Prüfung und
Löschung. Bei frühzeitigem, bestätigtem Beenden widerruft die App die Freigabe und entfernt
die Datei. Die Kopie kann zunächst im Nextcloud-Papierkorb
liegen. Der Ordner selbst und sonstige Dateien sind von der Bereinigung ausgenommen.

Die Abnahme auf der Hochschulinstanz muss öffentliche Downloads ohne Anmeldung, erlaubte
Drei-Tages-Freigaben, den genauen Ablauf in der Kontozone, OCS-Antwort, Weiterleitung und
Papierkorbverhalten bestätigen.

## 6. Tests und manuelle Abnahme

Automatisiert geprüft werden mindestens:

- exakte Origin-Allowlist sowie abgewiesene Fremdhosts, Ports, Klartext und `userInfo`;
- strikte Login-/Poll-Antworten, OCS-Nutzer-ID und fehlende Auth-Header vor der Anmeldung;
- Secure-Storage-Readback, partieller Schreibfehler und verifizierter Wipe;
- Abbruch-/Lösch-Race ohne verspätetes Wiederherstellen;
- DAV-Wurzel, URL-Encoding, Traversal/Fremdnutzer, `Depth: 1` und XML-Parser;
- Größenlimit anhand Header und Stream;
- Uploadziel, Streaminhalt, No-overwrite-Header und Konfliktklassifikation;
- exakter DELETE-Pfad und Bestätigungsdialog mit rekursiver Ordnerwarnung;
- Bindung des Löschens an den gelisteten ETag (Datei per `If-Match`, Ordner per Abfrage davor);
- Abbruch einer übergroßen Ordnerliste während der Übertragung;
- OCS-Parameter der Read-only-Freigabe und Ablehnung fremder Link-Origins;
- Ordnernavigation, Dokumentbetrachter, Aktionsmenüs, 320 dp und 200 % Textskalierung.

Vor einem Store-Release bleiben reale Tests auf Android und iOS erforderlich: Browserwechsel und
Rückkehr zur App, erfolgreicher SSO-Login, Abbruch, Ablauf nach 20 Minuten, Ordner mit Umlauten und
langen Namen, Datei knapp unter/über 25 MiB, Offline-Widerruf und Prüfung des App-Passworts in den
persönlichen Nextcloud-Sicherheitseinstellungen. Zusätzlich zu prüfen sind Upload einer großen
Datei samt Abbruch, Konflikt mit bestehendem Namen, rekursives Löschen eines Testordners (auch
nachdem in einem zweiten Client eine Datei darin geändert wurde: dann darf nichts gelöscht werden) und das
Öffnen eines erzeugten Read-only-Links in einem abgemeldeten Browser.

## 7. Primärquellen

- [Nextcloud Login Flow v2](https://docs.nextcloud.com/server/stable/developer_manual/client_apis/LoginFlow/index.html)
- [Nextcloud WebDAV API](https://docs.nextcloud.com/server/stable/developer_manual/client_apis/WebDAV/basic.html)
- [Nextcloud OCS Share API](https://docs.nextcloud.com/server/stable/developer_manual/client_apis/OCS/ocs-share-api.html)
