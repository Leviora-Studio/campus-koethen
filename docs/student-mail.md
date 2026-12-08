# Studentische E-Mail und Exchange-Kalender

Ein minimaler E-Mail-Client, der sich **direkt vom Gerät** mit dem Mailserver der
Hochschule Anhalt verbindet. Es gibt bewusst **keinen** serverseitigen Mail-Proxy.

## Architektur — nicht verhandelbar

- Die App verbindet sich **direkt** mit `mail.hs-anhalt.de`:
  - **IMAP** über `993` mit implizitem TLS (kein Fallback auf `143`/Klartext).
  - **SMTP-Submission** über `587` mit **verpflichtendem STARTTLS** (kein Fallback auf
    `25`/`465`/Klartext; Abbruch, wenn der Server STARTTLS nicht anbietet).
  - **Exchange Web Services** ausschließlich lesend über exakt
    `https://mail.hs-anhalt.de/EWS/Exchange.asmx`, ohne Redirects. Die Empfängersuche
    (`ResolveNames`) und der Kalenderabruf (`FindItem`) verwenden das EWS-Schema
    `Exchange2010_SP2`. Der Kalenderabruf erfordert ein ausdrückliches Opt-in. Angefordert
    werden nur ID, Betreff, Beginn, Ende, Ganztags-/Absagestatus und Ort aus dem eigenen
    Standardkalender.
  - Die gemeinsame EWS-Sitzung prüft die Adresse selbst, bevor sie den Basic-Header mit dem
    Hochschulpasswort bildet: Jede Abweichung von genau diesem Endpunkt (Schema, Host, Port,
    Pfad, Query, Fragment, Nutzerinfo) wird ohne Netzwerkzugriff abgelehnt. Die Prüfung hängt
    nicht vom überschreibbaren Mailprofil ab, gilt also auch für einen Aufrufer, der selbst
    nichts prüft.
  - Alle EWS-Anfragen der App laufen nacheinander. Das Hochschulkonto wird nach einigen
    Fehlversuchen gesperrt, und jede EWS-Anfrage mit einem veralteten Passwort zählt als einer.
    Lehnt Exchange ein Passwort ab (`401`), sendet die App genau dieses Passwort 15 Minuten
    lang nicht erneut. Ein geändertes Passwort wird sofort versucht. Dafür behält sie nur einen
    SHA-256-Fingerabdruck von Adresse und Passwort im Arbeitsspeicher.
  - Antworten werden schon während der Übertragung begrenzt: Kalender auf 4 MiB, Empfängersuche
    auf 1 MiB. Jede Anfrage hat zusätzlich eine Gesamtzeitgrenze (Kalender 60 s, Empfängersuche
    20 s), auch wenn die Antwort nur tröpfchenweise ankommt. Fehlerantworten liest die App nicht.
- Zertifikats- **und** Hostname-Prüfung sind aktiv. `allowBadCertificates` wird
  **nirgends** verwendet. Kein Certificate-Pinning.
- Verbindungsaufbau, Protokollkommandos und das Aufräumen der Sitzung sind zeitlich begrenzt.
  Die kombinierte IMAP-/SMTP-Prüfung endet spätestens an ihrer Gesamtgrenze mit einem typisierten
  Timeout; der Setup-Screen bleibt dadurch nie unbegrenzt im Ladezustand und gibt das Formular
  für einen erneuten Versuch wieder frei.
- Übertragungen mit Nachrichteninhalt sind größenabhängig begrenzt: Befehlstimeout plus die Zeit,
  die die Datenmenge bei mindestens 64 KiB/s braucht. Bestätigt der SMTP-Server die übergebene
  Nachricht nicht rechtzeitig, meldet die App „Ausgang unklar“ mit dem Hinweis, vor einem erneuten
  Senden den Ordner „Gesendet“ zu prüfen, schließt die Verbindung ohne weiteres Protokollkommando
  und sendet **nicht** automatisch erneut; der Entwurf bleibt erhalten.
- Die Campi-Anhalt-API, Strapi und der Worker sind **nie** an Mail beteiligt. Sie
  erhalten **weder Zugangsdaten noch E-Mails**.
- Genau **zwei** Eingaben: E-Mail-Adresse + Passwort. Die Adresse ist zugleich
  IMAP-Benutzername, SMTP-Benutzername und Absender. Es gibt **kein** separates Feld
  für Matrikelnummer, Benutzername, Login, Absender oder Domain.

## Sicherheit

- Passwort und Adresse liegen **ausschließlich** im geräteeigenen sicheren Speicher
  (`flutter_secure_storage`, iOS Keychain / Android Keystore). **Nie** in
  `SharedPreferences` oder Hive. Kein unsicherer Fallback: Ist der sichere Speicher nicht
  verfügbar, wird **nicht** gespeichert und ein klarer Fehler gezeigt.
- Exchange-Termine werden nicht dauerhaft gespeichert. Sie bleiben nur im Arbeitsspeicher und
  werden dort mit Stundenplan, öffentlichen Kalendern, Moodle-Fristen und lokalen Quellen
  zusammengeführt. Nur der skalare Opt-in-Schalter liegt in `SharedPreferences`.
- Das Passwort erscheint **nie** in Logs, Exceptions, Telemetrie, `toString()` oder
  Debug-Ausgaben. Das Protokoll-Debugging von `enough_mail` ist **aus**
  (`isLogEnabled: false`).
- **Offline-Cache (bewusste Entscheidung):** Für schnelles und offline-fähiges Öffnen
  werden INBOX-Kopfzeilen und -Inhalte, der daraus gebildete Adressindex und, wenn
  eingeschaltet, Anhangbytes in der **verschlüsselten** Hive-Box
  `campus_mail_cache_secure_v2` zwischengespeichert. Ihr gerätegebundener 256-Bit-Schlüssel
  `mail.cache.key.v2` liegt ausschließlich in iOS Keychain beziehungsweise Android Keystore.
  Adresse und Passwort bleiben getrennte Secure-Storage-Daten und liegen **nie** im Cache.
  Der Cache ist auf 500 Header, 200 vollständige Nachrichten und 100 MiB Nachrichtendaten begrenzt;
  Header älter als 365 Tage und Bodies älter als 180 Tage werden bei der Bereinigung entfernt.
  Ausgenommen davon sind die Header des aktuellen Serverfensters (die 50 höchsten IMAP-UIDs):
  Sie werden unabhängig von Alter und Header-Obergrenze behalten, damit die neuesten Mails
  sichtbar bleiben und beim nächsten Sync nicht erneut als neu gelten. Bodies, die die
  Altersgrenze sofort wieder entfernen würde, werden nicht vorgeladen.
  Einstellungen → Studentische E-Mail zeigt Belegung und Anzahl und kann die vollständigen
  Offline-Inhalte samt abgeleiteten Indizes löschen, ohne den Account oder die Headerliste zu
  entfernen.
- **Upgrade:** Der frühere unverschlüsselte Testcache `campus_mail_cache_v1` wird ungeöffnet und
  idempotent entfernt. Seine Inhalte werden weder gelesen noch in die neue Box migriert. Kann
  seine Abwesenheit nicht bestätigt werden oder ist der sichere Speicher nicht verfügbar, bleibt
  Mail für diese Sitzung ohne persistente Mailablage; es gibt keinen Klartext-Fallback.
- HTML-Mails werden lokal mit Flutter-Widgets und Bildern aus der Nachricht dargestellt. Links und
  extern gehostete HTTPS-Bilder lassen sich bewusst im Browser öffnen. Die App führt keinen
  Nachrichtencode aus und lädt keine externen Bildquellen; wie viele externe Bilder nicht geladen
  wurden, nennt ein Hinweis über dem Text. Tracking-Pixel (≤ 2 px) werden ganz ausgelassen.
- Den sichtbaren Text eines Links wählt der Absender; „moodle.hs-anhalt.de“ oder „Hier anmelden“
  kann überallhin führen. Bevor ein Link aus einer empfangenen Mail die App verlässt, nennt
  deshalb ein Dialog das tatsächliche Ziel: den Host hervorgehoben, darunter die vollständige
  Adresse. Beides wird aus der geparsten Adresse gelesen, so dass
  `https://moodle.hs-anhalt.de@angreifer.example/` als `angreifer.example` erscheint und ein
  ähnlich aussehender Buchstabe aus einer anderen Schrift prozentkodiert sichtbar wird. Das gilt
  für Textlinks, verlinkte Bilder und Links in reinen Textmails gleichermaßen; geöffnet wird erst
  nach „Öffnen“.
- Verbindungen werden je Aufruf geöffnet und geschlossen. „E-Mail-Verbindung und lokale Daten
  löschen“ sperrt zuerst die laufende Mailsitzung und entfernt dann logisch die dienstbezogene
  Adresse und Passwortkopie, alten und neuen Cache,
  Cache-Schlüssel sowie den zugehörigen In-Memory-/Riverpod-State. Erfolg wird erst nach
  bestätigter Abwesenheit der persistenten Artefakte gemeldet; ein Teilfehler bleibt gesperrt und
  wird per dauerhaftem Lösch-Intent beim Retry oder nächsten App-Start fortgesetzt. Die
  Servermails bleiben unverändert. Dateilöschung und verworfener Schlüssel sind keine Zusage eines
  forensischen Secure Erase für Flash-Zellen, Betriebssystem-Snapshots oder Backups.
  Ein optionaler zentraler Hochschulzugang bleibt dabei erhalten; nur dessen separate Aktion
  „Hochschulzugang vollständig löschen“ entfernt ihn nach den Dienst-Wipes.

## Darstellung

Eine geöffnete Nachricht und das Verfassen liegen über der Menüleiste der App; sie erscheint erst
wieder beim Zurückgehen zum Postfach, das dabei seinen Stand behält. Auch die Vorschau eines
Anhangs nutzt den ganzen Bildschirm.

- **Postfachliste:** Zeilen mit Initialen, Absender, kompakter Zeit (Uhrzeit heute, „Gestern“,
  Wochentag, sonst Datum), Betreff und — sobald der Inhalt im Offline-Cache liegt — einer bis zu
  zweizeiligen Vorschau, gruppiert in „Heute“, „Gestern“, „Diese Woche“ und danach je Monat.
  Die Vorschau (höchstens 160 Zeichen, ohne zitierten Verlauf und Signatur) wird beim Speichern
  einer Nachricht in deren Metadaten im verschlüsselten Cache abgelegt und mit dem Inhalt
  gelöscht; sie verlässt das Gerät nicht. Für vor dieser Änderung gespeicherte Inhalte wird sie
  beim Lesen nur im Arbeitsspeicher abgeleitet. Nur der Posteingang zeigt Vorschauen, weil nur er
  gecacht wird und IMAP-UIDs je Ordner verschieden sind. Ohne gecachten Inhalt darf der Betreff
  zwei Zeilen nutzen. Ungelesen ist dreifach markiert: Akzentbalken am Rand,
  fette Schrift und Zeit in Akzentfarbe — nie nur über Farbe.
- **Kompaktheit der Liste** (Einstellungen → E-Mail → „Vorschau in der Mail-Liste“):
  **Kompakt** zeigt nur Absender und einzeiligen Betreff mit engeren Abständen, **Standard** die
  bis zu zweizeilige Vorschau, **Großzügig** bis zu vier Zeilen und mehr Luft. Gespeichert wird
  nur der Wert (`mail.listDensity.v1`) als skalare Einstellung.
- **Nachrichtenkopf:** Betreff als Überschrift, Absender mit Initialen und Adresse, eine kompakte
  Empfängerzeile („An mich, … +2“); ein Tipp darauf zeigt Von, An, Cc, Antwort an und das
  vollständige Datum.
- **Anhänge** stehen über dem Text, mit Dateityp (PDF, DOCX …) statt MIME-Typ. Bilder, die der
  HTML-Text per `cid:` einbettet (Signaturlogos, Banner), erscheinen im Text und werden weder als
  Anhang gelistet noch mit der Büroklammer markiert. `enough_mail` 2.1.7 findet solche Teile mit
  `getPartWithContentId` nicht (Vergleich mit/ohne spitze Klammern); die App nutzt daher eine eigene
  Suche über Teilkopf und `BODYSTRUCTURE` (`mime_content_id.dart`). Vor dieser Korrektur
  gespeicherte Nachrichten mit `cid:`-Verweisen lädt die App beim Öffnen einmal neu.
- **Text:** Absätze, Überschriften, Listen, Zitate, Code, Ausrichtung, Fett/Kursiv/Unterstrichen,
  Schriftgrößen (begrenzt auf 0,8–1,6×) und Absenderfarben, letztere nur bei ausreichendem
  Kontrast zum Hintergrund (sonst Themenfarbe, wichtig im Dark Mode). Layout-Tabellen
  (Newsletter-Spalten, Logo neben dem Namen) werden als bildschirmbreite Zeilen gesetzt,
  Datentabellen mit Kopfzellen oder Rahmen als seitlich scrollbares Raster. Erkannte Signaturen
  (Outlook, Gmail, Thunderbird, `-- ` im Klartext) setzt ein kurzer Taktstrich ab. Kleine Bilder
  (≤ 64 px) laufen im Text mit, größere stehen allein und öffnen per Tipp vergrößert.
- **Verlauf:** Zitierte frühere Nachrichten einer Antwort (Outlook, Gmail, Apple Mail,
  Thunderbird; im Klartext „Am … schrieb …:“, „Ursprüngliche Nachricht“ oder ein `>`-Block am
  Ende) sind hinter „Verlauf anzeigen“ eingeklappt. Bleibt darüber nichts stehen, etwa bei einer
  reinen Weiterleitung, wird nichts eingeklappt.
- **Antworten**, — nur wenn es weitere Empfänger erreicht — **Allen antworten** und
  **Weiterleiten** liegen in einer festen Leiste am unteren Rand; Verschieben und Löschen in der
  Kopfzeile.
- **Beim Antworten** bleibt das Textfeld für die eigene Antwort leer. Darunter steht nach
  „Am … schrieb …:“ die beantwortete Nachricht, nicht bearbeitbar und so dargestellt wie in der
  Nachrichtenansicht, Bilder eingeschlossen. Erst beim Senden wird sie zitiert: als HTML-Zitat
  (`blockquote type="cite"`) mit den eingebetteten Bildern der Nachricht als Inline-Teile
  (`multipart/related`) und daneben als Klartext-Alternative mit `>`-Zeilen. Skripte,
  Formulare und eingebettete Frames der Nachricht werden nicht übernommen; ein Bild, dessen
  Inhalt die Nachricht nicht mitgebracht hat, entfällt. Dateianhänge der beantworteten
  Nachricht werden wie üblich nicht mitgesendet.
- **Beim Weiterleiten** bleiben die Empfänger leer, der Betreff erhält „WG:“ (außer er trägt
  schon „WG:“, „Fwd:“ oder „FW:“). Unter dem eigenen Text folgt ein Kopfblock
  („Weitergeleitete Nachricht“ mit Von, Datum, Betreff, An, Cc) und darunter die Nachricht
  unverändert, ohne `>`-Zitat und ohne `blockquote`; eingebettete Bilder reisen wie beim
  Antworten als Inline-Teile mit. Die **Dateianhänge** der Nachricht stehen bereits in der
  Anhangliste und lassen sich einzeln entfernen. Was das Gerät noch nicht hat, lädt der
  Verfassen-Screen erst beim Senden einmal direkt von `mail.hs-anhalt.de` nach. Es gelten
  dieselben Grenzen für Anzahl und Größe wie für ausgewählte Dateien.

## Offline & Synchronisierung

- Der Posteingang wird aus dem Cache angezeigt — sofort und offline. Ein
  Hintergrund-Sync (`MailSyncController`) hält ihn frisch, ohne die Bedienung zu
  blockieren.
- **Ausgelöst** wird der Sync beim **App-Start**, bei **Anmeldung**, **alle 10 Minuten**
  (`kMailSyncInterval`, geplant im App-Shell) und **manuell** (Sync-Button /
  Pull-to-Refresh).
- Der Sync holt die **50 neuesten** INBOX-Header und führt sie mit dem lokalen Bestand zusammen.
  Alters-, Anzahl- und Bytebudgets begrenzen diesen Bestand. Umfasst das Fenster laut
  IMAP-`EXISTS` das ganze Postfach, entfernt der Sync jede gecachte Nachricht, die dort fehlt
  (etwa im Webmail gelöscht); eine leere Serverantwort löscht nie. Der Cache merkt sich die
  `UIDVALIDITY` der INBOX: Meldet der Server einen anderen Wert, verwirft der Sync Header, Inhalte
  und Indizes und baut eine neue Basis auf, ohne die Mails als neu zu melden. Löschen und
  „gelesen“ laufen für die INBOX nur, wenn der Server noch dieselbe `UIDVALIDITY` meldet; sonst
  bricht die Aktion mit einem Hinweis zum Aktualisieren ab. Pro Lauf werden höchstens die
  **20 neuesten** noch fehlenden Inhalte vorgeladen; ältere Inhalte lädt das Öffnen der Nachricht
  bei Bedarf direkt vom IMAP-Server.
- Am Ende der Nachrichtenliste lädt „100 ältere E-Mails laden“ die jeweils nächsten
  bis zu 100 Header vor der ältesten bereits sichtbaren IMAP-UID. Weitere Seiten werden
  mit demselben Button geladen. Die UID dient als stabiler Cursor; neue oder gelöschte
  Nachrichten verschieben die Seite daher nicht. INBOX-Header werden verschlüsselt lokal
  ergänzt, der vollständige Inhalt einer älteren Nachricht erst beim Öffnen geladen. Header, die
  die Cache-Grenzen (365 Tage, 500 Header) nicht aufnehmen, bleiben für die laufende Sitzung nur
  im Arbeitsspeicher sichtbar; der Cursor setzt unter ihnen fort, statt dieselbe Seite erneut zu
  laden.
- **Anhänge herunterladen** ist optional und wird sowohl bei der Mail-Einrichtung als auch unter
  Einstellungen → Studentische E-Mail angeboten. Nur bei aktivierter Einstellung werden
  Nicht-Bild-Anhänge automatisch für die Offline-Nutzung geladen. Ist sie aus, lädt ein bewusster
  Tipp den fehlenden Anhang live vom Mailserver, legt ihn für die INBOX im verschlüsselten Cache
  ab und öffnet ihn anschließend. Bilder werden ohnehin inline aus dem Speicher angezeigt.
  Ist die Einstellung aus, lädt die App von einer mehrteiligen Mail nur die Textteile und Bilder
  (vorab per `BODYSTRUCTURE` ermittelt); Dateianhänge bleiben bis zum Tipp auf dem Server.
- **Große Mails:** Inhalte werden mit größenabhängigem Zeitlimit geladen (siehe oben). Ein
  Vorladelauf beginnt mit den kleinsten Nachrichten; eine vom Server verweigerte oder nicht
  lesbare Nachricht wird übersprungen und erst beim Öffnen geladen. Bricht die Verbindung bei
  einer großen Nachricht ab, bleiben die bereits geladenen Inhalte erhalten.
- **Empfängervorschläge:** Beim Verfassen durchsucht das An-/Cc-Feld nach 250 ms Debounce direkt
  das authentifizierte Exchange-Adressbuch per EWS `ResolveNames` und mischt die Treffer mit
  Adressen aus der verschlüsselt gecachten Mailhistorie (From/To/Cc). Schlägt EWS fehl oder ist
  das Gerät offline, bleiben lokale Vorschläge und direkte Adresseingabe nutzbar. Lehnt Exchange
  die Zugangsdaten ab (HTTP 401/403), stellt die App in dieser Mailsitzung keine weiteren
  EWS-Anfragen für Vorschläge mehr — jede wäre ein weiterer Fehl-Login am zentralen
  Hochschulkonto; erst eine erneute Anmeldung hebt die Sperre auf.
- **Neue-Mail-Hinweis:** Ein IDLE-Signal allein genügt nicht. Erst wenn der anschließende
  INBOX-Abgleich eine bisher unbekannte UID bestätigt, entsteht bei aktivem globalem Opt-in und
  aktiver Kategorie eine lokale Benachrichtigung. Titel und Text nennen weder Absender noch
  Betreff; der Payload enthält nur die IMAP-UID. Der erste Sync setzt ausschließlich die Basis und
  meldet vorhandene Nachrichten nicht nachträglich.
- **Live-Verbindung (IMAP IDLE):** Bricht sie ab, verbindet die App mit exponentiellem Backoff
  neu (15 s, 30 s, 1 min … höchstens 30 min); erst eine Verbindung, die mindestens zwei Minuten
  stabil war, setzt den Backoff zurück. Lehnt der Server das Passwort ab oder scheitert die
  gesicherte Verbindung, verbindet die App **nicht** automatisch neu — jeder weitere Versuch wäre
  ein Fehl-Login am zentralen Hochschulkonto. Der Posteingang zeigt dann „Live-Synchronisierung
  angehalten“ mit dem Grund. Nach einem abgelehnten Passwort bleibt die Live-Verbindung bis zur
  erneuten Anmeldung aus, auch über Pause/Resume hinweg.
- **Gemeinsame Sperre nach abgelehntem Passwort:** Live-Verbindung und periodischer
  10-Minuten-Sync teilen sich die Sperre. Wer sie zuerst auslöst, stoppt beide: automatische
  Syncs melden sich danach nicht mehr an, sondern zeigen den Anmeldefehler. Nur ein bewusstes
  Aktualisieren im Posteingang versucht es erneut; gelingt es, ist die Sperre aufgehoben. Eine
  erneute Anmeldung hebt sie ebenfalls auf.

Optional prüft ein gerätelokaler Job im Hintergrund auf neue IMAP-Nachrichten.
JobScheduler (Android) und BGAppRefreshTask (iOS) bestimmen den Ausführungszeitpunkt.
Der Hinweis führt direkt zum Posteingang und zeigt weder Namen noch Betreff, Inhalt
oder Nachrichtenkennung. IMAP IDLE bleibt die Live-Verbindung im Vordergrund.
Der Job läuft ohne die App und kennt deren Sperre nicht. Lehnt der Server ein Passwort ab,
merkt er sich deshalb im Keychain/Keystore einen SHA-256-Fingerabdruck von Adresse und Passwort
(nie das Passwort selbst) und meldet sich mit genau diesen Zugangsdaten nicht erneut an. Eine
erneute Anmeldung, eine Passwortänderung oder ein gelungener Sync in der App heben das auf; die App
fordert den Job nur nach einem Sync an, der sich anmelden konnte.
Details stehen in [notifications.md](notifications.md).

## Optionaler Exchange-Kalender

- Der Schalter ist standardmäßig aus und wird im Onboarding, in den Kalenderquellen sowie unter
  Einstellungen → Studentische E-Mail angeboten. Eine Mailanmeldung allein aktiviert ihn nicht.
- Das Opt-in gilt für das Postfach, für das es gegeben wurde. Abmelden, „Überall abmelden“ und
  der Wechsel auf eine andere Adresse schalten es aus, bevor Daten gelöscht werden; ein
  Passwortwechsel desselben Postfachs lässt es bestehen. Das nächste Konto wird erneut gefragt.
  Ein Opt-in, das vor der ersten Mailanmeldung gegeben wurde (etwa im Onboarding), gilt für das
  Postfach, das danach verbunden wird.
- Der Client liest den Standardkalender in begrenzten Zeitfenstern. Eine als unvollständig
  markierte EWS-Antwort wird als Fehler verworfen statt als vollständiger Kalender angezeigt.
- Die App lädt den aktuellen Monat beim Start, sobald der Mailzugang bereitsteht. Im
  Vordergrund aktualisiert sie die verwendeten Zeitfenster alle zehn Minuten, bei der Rückkehr
  in die App nur nach Ablauf des Intervalls.
- Abmelden oder vollständiges Löschen des Mailzugangs invalidiert laufende EWS-Anfragen über
  dieselbe Session-Generation wie IMAP. Eine verspätete Antwort kann danach keine Termine erneut
  sichtbar machen.
- Tages-, Wochen- und Listenansicht verwenden denselben lokalen Exchange-Opt-in. Der Kalender
  exportiert und teilt keine Termine. Homescreen-Widget und geplante
  Benachrichtigungen erhalten keine Exchange-Inhalte, weil deren Betriebssystem-Payloads
  persistiert werden.

## Suche

- **Lokal zuerst:** Das Abschicken der Suche durchsucht ausschließlich den verschlüsselten
  Gerätecache des aktiven Kontos — Absender, Empfänger (To/Cc), Betreff und den bereits als
  Text vorliegenden Nachrichtentext. Treffer erscheinen sofort und **ohne Netz**. Ein kompakter,
  normalisierter und ebenfalls verschlüsselter Suchindex hält nur diese Suchfelder plus einen
  kleinen Ergebnisheader. Dadurch muss eine Suche nicht jeden Body entschlüsseln und parsen;
  Anhangbytes werden weder indexiert noch durchsucht.
- **Robustheit:** Der Suchbegriff wird getrimmt und Unicode-korrekt kleingeschrieben, damit
  deutsche Groß-/Kleinschreibung (`Prüfung`/`PRÜFUNG`) und umgebende Leerzeichen keine Rolle
  spielen. `ß`/`ss` werden **nicht** aufeinander abgebildet — dafür bleibt die Serversuche.
- **Nur die INBOX ist gecacht.** In einem anderen Ordner sagt die Suche das ausdrücklich und
  zeigt keine lokalen Ergebnisse; dieser Ordner wird dadurch auch nicht zusätzlich gecacht.
- **Serversuche als zweiter, ausdrücklicher Schritt:** „Zusätzlich auf dem Server suchen“ führt
  **IMAP SEARCH** über denselben Begriff und denselben Ordner aus und findet damit auch
  Nachrichten, die nicht auf dem Gerät liegen.
- **Deduplizierung und Reihenfolge:** Serverergebnisse werden über die stabile Nachrichten-ID
  (IMAP-UID im selben Ordner) gegen die lokalen Treffer abgeglichen; dieselbe Nachricht
  erscheint genau einmal. Angezeigt werden erst die lokalen Treffer, dann die zusätzlichen
  Servertreffer — jeweils neueste zuerst, sodass sich die Liste beim Eintreffen der
  Serverantwort nicht umsortiert.
- **Fehler trennen die beiden Hälften:** Ein IMAP-Fehler (offline, Timeout, Server nicht
  erreichbar) erscheint als eigener Hinweis mit „Erneut versuchen“ und lässt die lokalen
  Treffer stehen. Umgekehrt heißt „keine lokalen Treffer“ ausdrücklich noch nicht „nichts
  gefunden“, solange der Server nicht gefragt wurde.
- Ein Servertreffer öffnet sich wie jede andere Nachricht: fehlende Inhalte werden geladen und
  anschließend (INBOX) gecacht.
- **Kontowechsel:** „E-Mail-Verbindung und lokale Daten löschen“ verwirft Cache und Suchzustand (Begriff, lokale und
  Servertreffer, Fehler) über dieselbe Session-Generation wie der übrige Mail-State.

## Schichten

```
features/mail/
  domain/         Reine Modelle + Ports: MailGateway, ExchangeCalendarGateway,
                  MailCredentialStore, MailCacheStore
                  (inkl. searchHeaders für die lokale Suche), MailCredentials,
                  MailMessage*, mail_search_match (Normalisierung + Feldabgleich),
                  MailFailure, HsaMailProfile
  data/           Adapter: EnoughMailGateway (kapselt enough_mail vollständig),
                  EwsExchangeCalendarGateway + strikter XML-Parser,
                  mail_mime_builder (MIME-Aufbau inkl. Anhänge, von Send und
                  Sent-Kopie geteilt), MailAttachmentPicker (kapselt file_selector),
                  SecureMailCredentialStore, EncryptedMailCache, MailCacheManager,
                  MailLocalDataCoordinator, html_to_text
  application/    Riverpod-Controller: Account, Inbox, Live-Sync, Compose,
                  Suche (lokal + Server), Empfängervorschläge,
                  Provider
  presentation/   Screens: Setup, Inbox, Message, Compose + Fehler-Mapping
```

Die UI und die Riverpod-Controller kennen **keine** `enough_mail`-Typen — die Bibliothek
liegt vollständig hinter `MailGateway`. Ebenso kennt die UI keinen Picker-/Dateisystemtyp:
`MailAttachmentPicker` liefert Anhänge als domänen­eigene Handles (`PickedMailFile`), nicht
als `XFile`. Tests nutzen ausschließlich In-Memory-Fakes (`FakeMailGateway`,
`InMemoryMailCredentialStore`, `FakeMailAttachmentPicker`) und verbinden sich **nie** mit dem
echten Server oder einem echten Dateidialog.

`EncryptedMailCache` serialisiert Maildaten über den Port `MailCacheStore` und den gemeinsamen
Kryptobaustein in die verschlüsselte Mailbox. `MailCacheManager` besitzt deren Lebenszyklus:
Aktivierung, Memory-only-Degradation, Altcache-Entfernung, Write-Fence und verifizierte
Artefaktlöschung.
`MailLocalDataCoordinator` koordiniert diesen Adapter mit Credentials und Lösch-Intent vor der
Kontowiederherstellung sowie beim Entfernen des Accounts.

Beim Verfassen gelten standardmäßig höchstens 10 Anhänge, 20 MiB je Datei und 20 MiB insgesamt.
Die Binärgrenze lässt Platz für die Base64-Vergrößerung einer üblichen 25-MiB-SMTP-Nachricht.
Deployments können die drei Werte mit `MAIL_ATTACHMENT_MAX_COUNT`,
`MAIL_ATTACHMENT_MAX_FILE_BYTES` und `MAIL_ATTACHMENT_MAX_TOTAL_BYTES` als `--dart-define`
an die verifizierte Serverkonfiguration anpassen. Die App prüft Metadaten vor dem Lesen, liest
dateibasiert nur bis zum verbleibenden Budget und validiert die tatsächlich gelesenen Bytes erneut.
`enough_mail` benötigt für den abschließenden MIME-Aufbau weiterhin die begrenzten Binärdaten im
Speicher; die Obergrenzen verhindern dabei unkontrollierte Mehrfachbelegung.

## Automatisierte Tests

```bash
flutter test test/features/mail/
```

- `mail_domain_test.dart` — Profil-Endpunkte, Credentials-Redaction, E-Mail-Validierung,
  `OutgoingMessage.attachments` (Default leer, mehrere Anhänge).
- `exchange_calendar_*_test.dart` — EWS-Requestvertrag und Host-/Redirect-Grenze, strikter
  XML-Parser, Zeitfenster und Schutz gegen verspätete Antworten nach dem Abmelden.
- `ews_session_test.dart` — serialisierte EWS-Anfragen, 15-Minuten-Sperre für ein abgelehntes
  Passwort, Größen- und Zeitgrenzen sowie die feste Endpunktbindung: Keine andere Adresse und
  kein abweichendes Mailprofil erhält den Basic-Header.
- `mail_link_confirmation_test.dart` — Links aus empfangenen Mails öffnen erst nach dem Dialog,
  der den echten Host nennt; `nutzer@host`-Täuschung, Homograph, verlinktes Bild und
  Textmail.
- `mail_mime_builder_test.dart` — MIME-Aufbau mit und ohne Anhänge: Dateiname, Media-Type und
  Bytes überleben byteidentisch den Roundtrip, mehrere Anhänge gleichzeitig, Text bleibt neben
  Anhängen erhalten, zweimaliger Aufbau aus derselben Nachricht liefert identischen Anhangsinhalt
  (Grundlage dafür, dass Sent-Kopie und SMTP-Versand exakt dieselben Bytes tragen).
- `mail_cache_test.dart` — verschlüsselter Roundtrip einschließlich Anhängen und Adressindex,
  Altcache-Verwerfung, Schlüssel-/Speicherfehler, Restart-Recovery, idempotenter Wipe und die
  lokale Suche über den kompakten verschlüsselten Index (Betreff/Text/Empfänger, Reihenfolge,
  keine Anhangbytes, Header-Rekonstruktion, keine Body-Entschlüsselung pro Suche), Retention nach
  Anzahl/Bytes sowie die getrennte Offline-Bereinigung.
- `mail_controller_test.dart` — Anmelden/Abmelden, unvollständigen Wipe erneut versuchen,
  Write-Fence bei laufendem Sync, Inbox-Laden, Löschen erst serverseitig, Live-Sync ohne
  Benachrichtigung beim ersten Basisabgleich, typisierte Fehler, Doppel-Send-Schutz (auch mit
  Anhängen), Sent-Kopie-Ergebnis, dass Anhänge unverändert bis zum Gateway durchgereicht werden,
  sowie die Suche: lokaler Treffer ohne IMAP-Aufruf, deutsche Groß-/Kleinschreibung und
  Leerzeichen, Nichttreffer, nicht gecachter Ordner, Deduplizierung Cache↔IMAP, IMAP-Fehler mit
  erhaltenen lokalen Treffern und Retry, verworfene verspätete Antwort, Kontoentfernung sowie das
  auf 20 Bodies begrenzte Hintergrund-Vorladen.
- `mail_ui_test.dart` — Gate (Setup ↔ Inbox), Anmeldeformular-Validierung, Account
  entfernen, Nachricht anzeigen (+ als gelesen markieren und nach Bestätigung löschen),
  Verfassen/Senden inkl. Anhänge:
  auswählen und mit Name/Größe anzeigen, vor dem Senden entfernen, abgebrochener Picker lässt
  den Entwurf unverändert, gesendete Nachricht enthält den Anhang, eine beim Senden nicht mehr
  lesbare oder zu große Datei zeigt einen verständlichen Fehler und lässt Screen/Entwurf
  unangetastet; Anzahl, Einzel- und Gesamtgröße werden vor SMTP begrenzt und die Gesamtsumme wird
  angezeigt; Senden
  deaktiviert Anhang-Auswahl und Entfernen-Buttons; Suche: gecachter Treffer ohne Serverkontakt,
  zusätzliche Servertreffer ohne Dubletten, IMAP-Fehler mit erhaltenen lokalen Treffern und
  Retry, klarer Leerzustand, Öffnen eines nur serverseitigen Treffers (wird dabei gecacht).
- `enough_mail_gateway_test.dart` — reale IMAP-Kommandos gegen einen lokalen Testserver,
  einschließlich UID-basiertem `MOVE` nach `\Trash` und erfolgreichem Eintritt in IMAP IDLE.
- `exchange_directory_gateway_test.dart` — fester EWS-Endpunkt, Basic Auth ausschließlich über
  TLS, XML-Escaping, Deduplizierung sowie geschlossene Fehlerabbildung.

## Manuelle Testcheckliste (echter Server, echtes Konto)

> Nie echte Zugangsdaten in Code, Tests, Fixtures oder Commits ablegen. Diese Liste wird
> mit einem **persönlichen** Hochschulkonto auf einem Gerät durchgeführt.

Einrichtung / Sicherheit

- [ ] Setup-Screen zeigt Unabhängigkeitshinweis, Erklärung der Direktverbindung, den
      Hinweis, dass Campus-Server keine Zugangsdaten/Mails erhalten, und den externen Link
      auf `https://mail.hs-anhalt.de/`.
- [ ] Anmeldung mit korrekten Daten führt in den Posteingang.
- [ ] „Exchange-Termine“ ist zunächst aus; Einschalten lädt reale Termine in Tag, Woche und Liste,
      Ausschalten entfernt sie aus allen Ansichten und dem Export. Homescreen-Widget und geplante
      Benachrichtigungen enthalten auch bei aktivem Opt-in keine Exchange-Inhalte.
- [ ] Ein Termin mit Ort, ein Ganztagstermin und ein abgesagter Termin werden korrekt dargestellt;
      E-Mail-Body und Teilnehmerdaten erscheinen nirgends.
- [ ] Nach Abmelden während eines laufenden EWS-Abrufs taucht kein verspäteter Termin auf.
- [ ] Falsches Passwort → verständliche Fehlermeldung, **keine** rohen Serverdaten,
      **kein** Speichern.
- [ ] Ungültige Adresse → lokale Validierung, Server wird **nicht** kontaktiert.
- [ ] Upgrade einer präparierten Testinstallation mit befülltem `campus_mail_cache_v1`: Start
      ohne Absturz, keine alten Nachrichten oder Empfängervorschläge, neuer Cache zunächst leer;
      nach erneutem App-Start bleibt der Altcache abwesend.
- [ ] Nach erfolgreichem „E-Mail-Verbindung und lokale Daten löschen“ ist wieder der Setup-Screen sichtbar; erneuter
      App-Start landet im Setup und zeigt weder alte Nachrichten/Details noch alte
      Empfängervorschläge.
- [ ] Ein simulierter Teilfehler beim Entfernen meldet keinen Erfolg, hält Mail gesperrt und lässt
      den logischen Wipe erneut versuchen; nach erfolgreichem Retry bleibt der Zustand auch nach
      Neustart leer.

Posteingang / Detail

- [ ] Es werden zunächst bis zu 50 aktuelle Nachrichten des gewählten Ordners (neueste zuerst)
      angezeigt.
- [ ] Am Listenende lädt „100 ältere E-Mails laden“ bis zu 100 weitere Header. Nach dem
      Nachladen erscheint der Button erneut, solange eine volle Seite geliefert wurde.
- [ ] Ungelesene sind nicht nur über Farbe erkennbar (Icon/Fettung).
- [ ] Öffnen einer Nachricht zeigt reinen Text; sie wird als gelesen markiert.
- [ ] Löschen fragt nach Bestätigung und verschiebt per UID in den serverseitigen Papierkorb;
      aus dem Papierkorb wird UID-spezifisch endgültig gelöscht. Ohne sichere UIDPLUS-/MOVE-
      Möglichkeit bricht die App ab, statt fremde als gelöscht markierte Nachrichten zu expungen.
- [ ] Während die App sichtbar ist, erscheint „Live-Synchronisierung aktiv“; eine neue Testmail
      taucht ohne manuelles Aktualisieren auf. Nach Pause/Resume wird die Verbindung neu aufgebaut.
- [ ] HTML-Mail zeigt eingebettete Bilder und Links. Externe Bildadressen öffnen auf Wunsch im Browser.
- [ ] Ein Link, dessen Text eine andere Adresse nennt, fragt vor dem Öffnen und zeigt den echten
      Host; „Abbrechen“ bleibt in der App.
- [ ] Mail mit Anhang zeigt die Anhänge; empfangene Bild-Anhänge (mit lokalen Bytes)
      erscheinen unabhängig vom Absender automatisch inline; fehlerhafte Bilddaten
      zeigen einen Platzhalter.
- [ ] Tippen auf einen Anhang öffnet ihn **in der App**: Bilder zoombar, PDFs im
      nativen Renderer (kein WebView), Textdateien als Text; andere Typen bieten
      „Teilen/Speichern“.
- [ ] Ist „Anhänge herunterladen“ aus und ein Nicht-Bild-Anhang noch nicht lokal vorhanden,
      zeigt der Tipp einen Ladezustand, lädt ihn live, speichert ihn verschlüsselt für die INBOX
      und öffnet ihn anschließend; Fehler lassen einen erneuten Versuch zu.
- [ ] Flugmodus → Aktualisieren zeigt einen Fehler mit „Erneut versuchen“, kein Absturz.

Suche

- [ ] Das Lupen-Symbol öffnet die Suche; ein Begriff aus einer bereits geladenen Mail
      (Absender, Empfänger, Betreff oder Text) liefert **sofort** einen Treffer.
- [ ] Groß-/Kleinschreibung und umgebende Leerzeichen ändern nichts am Ergebnis
      (zwei Leerzeichen vor und eines nach `prüfung` finden `Prüfungsanmeldung`).
- [ ] **Flugmodus:** Die lokalen Treffer erscheinen weiterhin; „Zusätzlich auf dem Server
      suchen“ endet mit einer verständlichen Meldung und „Erneut versuchen“, ohne die
      lokalen Treffer zu entfernen.
- [ ] „Zusätzlich auf dem Server suchen“ findet über **IMAP SEARCH** eine Mail, die noch
      **nicht** lokal vorliegt.
- [ ] Eine Mail, die Cache **und** Server liefern, erscheint genau **einmal**.
- [ ] Ein Treffer öffnet die Nachricht (wird bei Bedarf nachgeladen und gecacht).
- [ ] In einem anderen Ordner weist die Suche darauf hin, dass er nicht lokal vorliegt, und
      zeigt keine lokalen Treffer.
- [ ] Nach „E-Mail-Verbindung und lokale Daten löschen“ zeigt die Suche keine Ergebnisse des vorherigen Kontos.

Ordner

- [ ] Das Ordner-Symbol öffnet die Liste **aller** Server-Ordner (IMAP LIST); ein
      Sonderordner (Gesendet/Entwürfe/Papierkorb/Spam/Archiv) trägt Symbol und
      lokalisierten Namen.
- [ ] Auswahl eines Ordners lädt dessen Nachrichten; der Titel zeigt den Ordnernamen.
- [ ] Öffnen einer Nachricht in einem anderen Ordner liest aus **diesem** Ordner.

Verfassen / Senden

- [ ] „Von” ist die eigene Kontoadresse (nicht editierbar); ist beim Einrichten ein
      Anzeigename gesetzt, sehen Empfänger `”Name” <adresse>`.
- [ ] Senden an eine gültige Adresse: die App kehrt **sofort** nach dem SMTP-Versand
      zum Posteingang zurück (kein Verweilen im Sende-Screen); die Kopie im Ordner
      „Gesendet” wird im Hintergrund abgelegt, ein Hinweis erscheint nur, wenn das
      nicht klappt.
- [ ] Mehrere Empfänger in „An”/„Cc” mit Komma getrennt werden alle adressiert.
- [ ] Ab zwei Zeichen erscheinen Treffer aus Exchange-Kontakten/GAL und lokaler Mailhistorie;
      Flugmodus lässt lokale Vorschläge und direkte Eingabe weiter funktionieren.
- [ ] Schnelles Doppeltippen auf „Senden” verschickt **nur einmal**.
- [ ] Ungültiger Empfänger → Validierung, kein Sendeversuch.
- [ ] „Datei anhängen” öffnet den OS-Dateidialog **ohne** Typfilter; mehrere Dateien lassen
      sich auf einmal wählen; jede erscheint mit Dateiname und formatierter Größe und ist
      einzeln entfernbar; ein abgebrochener Dialog lässt den Entwurf unverändert.
- [ ] Anhang-Auswahl und „Entfernen” sind während des Sendens deaktiviert.
- [ ] **Mit echtem Testpostfach:** Nachricht mit mindestens einem Bild- und einem
      Dokumentanhang (z. B. PNG + PDF) an eine echte Adresse senden; im Zielpostfach prüfen,
      dass beide Anhänge mit korrektem Dateinamen, Media-Type und unveränderten Bytes
      ankommen; danach die Kopie im eigenen Ordner „Gesendet” öffnen und denselben Anhang
      dort ebenfalls unverändert vorfinden.
- [ ] Eine beim Senden nicht mehr lesbare, zuvor ausgewählte Datei (z. B. in der Zwischenzeit
      gelöscht) zeigt einen verständlichen Fehler; Empfänger, Betreff, Text und die übrige
      Anhangliste bleiben erhalten; es gibt **keinen** automatischen zweiten Sendeversuch.

Antworten

- [ ] „Antworten” öffnet den Verfassen-Screen mit dem Absender als Empfänger,
      „Re: …”-Betreff und zitiertem Originaltext. Trägt die Mail einen `Reply-To`-Header
      (z. B. Verteiler, Sekretariate), ist stattdessen diese Adresse der Empfänger.
- [ ] „Allen antworten” adressiert zusätzlich alle ursprünglichen Empfänger (Cc),
      **ohne** die eigene Adresse.
- [ ] „Weiterleiten” öffnet den Verfassen-Screen mit leeren Empfängern, „WG: …”-Betreff,
      Kopfblock und Originaltext; die Anhänge des Originals stehen in der Liste, lassen sich
      entfernen und kommen beim Empfänger vollständig an.

Barrierefreiheit / i18n

- [ ] Deutsch und Englisch: alle neuen Texte übersetzt, keine hartkodierten Strings.
- [ ] Ausreichende Kontraste in Light **und** Dark Theme.
- [ ] Touch-Ziele ≥ 48 dp; doppelte Schriftgröße ohne Überlauf.

## Bekannte Grenzen (bewusst)

Kein zuverlässiger Live-Sync bei pausierter oder vollständig geschlossener App, keine
Ordnerverwaltung (kein Anlegen/Umbenennen), keine mehrfachen Konten. IMAP IDLE läuft nur im
Vordergrund; Start und Resume gleichen verpasste Änderungen ab. Empfangene Anhänge
werden **angezeigt** und lassen sich **in der App öffnen** (Bilder, PDF, Text) sowie über das
OS-Menü teilen/speichern. Beim Verfassen lassen sich beliebige Dateien über den OS-Dateidialog
anhängen (kein Typfilter, kein Upload-Limit über die Gerätespeichergrenzen hinaus) — es gibt
weiterhin **keinen** eigenen Entwürfe-Ordner, **keine** automatische Kompression und **keinen**
Cloud-Speicher für Anhänge; sie leben nur im Arbeitsspeicher des Compose-Screens bis zum Senden.

**Screenshots und App-Switcher-Vorschauen sind in der gesamten App erlaubt**, auch auf dem
Mail-Anmeldebildschirm und in der Nachrichtenansicht. Die App setzt auf Android und iOS keinen
Capture-Schutz. Passwortfelder bleiben verdeckt und Zugangsdaten weiterhin im gerätegebundenen
Keychain/Keystore. Begründung und Gesamtumfang: [grades.md](grades.md), Abschnitt „Screenshots und
App-Switcher-Vorschau“.
