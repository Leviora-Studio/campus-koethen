# Campus Köthen – Datenschutzerklärung und Impressum

Stand der Datenschutzerklärung: 6. Dezember 2026 · Stand des Impressums: 24. September 2026

## Datenschutzerklärung

### Geltungsbereich und Verantwortliche

Diese Datenschutzerklärung beschreibt die Verarbeitung personenbezogener Daten in der mobilen App „Campus Köthen“. Für die Bereitstellung der App und die Verarbeitung auf dem Gerät ist Erik Engler, handelnd unter „Leviora Studio“, Gartenstraße 29C, 06406 Bernburg, E-Mail: [erik@leviora.studio](mailto:erik@leviora.studio), verantwortlich. Für die Campus-API, das Content-Management-System, die redaktionellen Inhalte sowie das Antrags- und Feedbacksystem ist die Studierendenschaft der Hochschule Anhalt, Körperschaft des öffentlichen Rechts, vertreten durch den Sprecherrat des Studierendenrates, Bernburger Straße 55, 06366 Köthen, E-Mail: [stura@hs-anhalt.de](mailto:stura@hs-anhalt.de), verantwortlich. Beide Stellen verantworten jeweils ihren beschriebenen Bereich.

### Campus-API und öffentliche Inhalte

Beim Abruf von News, Veranstaltungen, Kontakten, Raum-, Mensa-, Stundenplan- und öffentlichen Kalenderdaten verbindet sich die App verschlüsselt mit der Campus-API der Studierendenschaft. Technisch verarbeitet werden dabei insbesondere die IP-Adresse, Zeitpunkt und Ziel des Abrufs, übermittelte Abfrageparameter wie Zeitraum, Sprache oder ausgewählte Kursgruppe sowie übliche Verbindungsinformationen. Dies ist erforderlich, um die angeforderten Inhalte auszuliefern, Fehler zu erkennen und den Dienst gegen Missbrauch und Angriffe zu schützen. Rechtsgrundlage ist Art. 6 Abs. 1 Buchst. e DSGVO in Verbindung mit § 65 Abs. 1 HSG LSA. Die öffentliche Campus-API führt keine Nutzerkonten, verwendet keine Werbe-, Analyse- oder Trackingdienste und erstellt keine Nutzungsprofile. Der getrennte CMS-Administrationsbereich nutzt dagegen Konten und technisch notwendige Sitzungen für berechtigte Redaktionsmitglieder; öffentliche App-Abrufe erfordern keine CMS-Anmeldung.

### Speicherdauer im Campus-Backend

Technische Verbindungsdaten können während eines Abrufs vorübergehend verarbeitet werden. Die versionierte Konfiguration deaktiviert Anwendungs- und Zugriffsprotokolle der Campus API, des Workers und von Strapi sowie die nginx-Protokollierung für den Campus-Dienst. Die wirksame Konfiguration auf dem laufenden Server wurde noch nicht verifiziert.

Bei Sicherheitsereignissen können außerdem IP-Adresse, Zeitpunkt und technische Merkmale eines Verbindungs- oder Angriffsversuchs in lokalen System- und Sicherheitsprotokollen des gemeinsam genutzten Servers erscheinen. Nach Betreiberangabe werden systemd-journald, die täglich rotierten rsyslog-Dateien und das Fail2ban-Protokoll im regulären lokalen Betrieb etwa 15 Tage vorgehalten. Das ist kein Löschversprechen für jede Server-Protokolldatei. Diese Daten dienen der Störungsanalyse sowie der Erkennung, Untersuchung und Abwehr von Angriffen. Rechtsgrundlage für die Studierendenschaft ist Art. 6 Abs. 1 Buchst. e DSGVO in Verbindung mit § 65 Abs. 1 HSG LSA.

### Hosting durch Hostinger

Das Campus-Backend wird auf einem VPS mit Ubuntu 24 in Deutschland betrieben. Hosting-Dienstleister und Auftragsverarbeiter der Studierendenschaft ist Hostinger International Ltd., 61 Lordou Vironos Street, 6023 Larnaca, Zypern. Der primäre Serverstandort liegt damit innerhalb der Europäischen Union. Zwischen der Studierendenschaft und Hostinger besteht ein Auftragsverarbeitungsvertrag gemäß Art. 28 DSGVO. Hostinger verarbeitet die beim Hosting anfallenden Daten nach Weisung der Studierendenschaft und kann hierfür Unterauftragsverarbeiter einsetzen. Soweit dabei Daten außerhalb des Europäischen Wirtschaftsraums in ein Land ohne Angemessenheitsbeschluss der Europäischen Kommission übermittelt werden, sieht der Auftragsverarbeitungsvertrag die Standardvertragsklauseln gemäß Durchführungsbeschluss (EU) 2021/914 als geeignete Garantie vor. Informationen zu den eingesetzten Unterauftragsverarbeitern, möglichen Übermittlungen und den Garantien sind unter [https://www.hostinger.com/legal/dpa](https://www.hostinger.com/legal/dpa) abrufbar.

Nach Betreiberangabe erstellt Hostinger wöchentlich ein automatisches Server-Backup auf Servern innerhalb der EU. Zwei Backups werden vorgehalten; mit einem neuen Backup wird das älteste gelöscht. Ein lokal etwa 15 Tage vorhandener Sicherheitslogeintrag kann, sofern er in einem Backup enthalten ist, dadurch planmäßig noch bis zu etwa 29 Tage nach seiner Entstehung in einer Sicherung enthalten sein. Diese Rechnung beschreibt nur solche Logeinträge, nicht die Speicherdauer anderer gesicherter Daten. Die Aufbewahrung eigener Hostinger-Protokolle sowie mögliche abweichende Regeln für andere Sicherungen sind nicht belegt.

### Lokale Daten auf deinem Gerät

Die App speichert Einstellungen, Sprache und Darstellung, ausgewählte Kanäle, Kalender und Kursgruppe, Mensaeinstellungen und Favoriten, gemerkte Veranstaltungen, selbst erstellte Aufgaben sowie zwischengespeicherte öffentliche Inhalte ausschließlich auf deinem Gerät. Diese Speicherung ist erforderlich, um die von dir gewählten App-Funktionen und die Offline-Nutzung bereitzustellen (§ 25 Abs. 2 Nr. 2 TDDDG). Soweit dabei personenbezogene Daten verarbeitet werden, erfolgt dies zur Bereitstellung der von dir ausdrücklich gewünschten App-Funktionen auf Grundlage von Art. 6 Abs. 1 Buchst. b DSGVO. Die eigenen App- und Campus-Backend-Funktionen setzen keine Cookies ein. Bei der direkten Anmeldung an den Prüfungsportalen können technisch notwendige Sitzungscookies verwendet werden. Diese werden ausschließlich vorübergehend im Arbeitsspeicher gehalten und nach Abschluss des Abrufs gelöscht. Es gibt keine Werbe-ID und kein geräteübergreifendes Tracking. Einstellungen und lokale Inhalte bleiben gespeichert, bis du sie in der App löschst oder zurücksetzt. Für Zugangsdaten und persönliche Caches stehen in den jeweiligen Bereichen eigene Löschfunktionen bereit; verwende diese vor einer Deinstallation, weil das Betriebssystem die Löschung sicher gespeicherter Schlüssel bei einer Deinstallation unterschiedlich handhaben kann.

### NFC-Guthabenprüfung der Mensakarte

Wenn du in der Mensa „Mensakarten-Guthaben“ antippst und den Scan startest, liest die App die NFC-Mensakarte. Sie speichert nur den letzten Saldo und den Zeitpunkt verschlüsselt auf dem Gerät. Die App erfasst keine Kartenkennung, behält keine Rohantwort und überträgt diese Daten nicht.

### Zentraler Hochschulzugang

Du kannst deine Hochschul-E-Mail-Adresse, deinen Benutzernamen und dein Passwort im gerätegebundenen Schlüsselspeicher hinterlegen. Die App speichert die Angaben nach deiner Bestätigung und erfolgreicher Anmeldung bei mindestens einem Dienst. E-Mail verwendet die E-Mail-Adresse, Moodle und Noten den Benutzernamen. Jeder Dienst meldet sich direkt bei seinem Hochschulsystem an. Nextcloud verwendet die Anmeldung im Browser. Campus-Backend, Strapi und Worker erhalten keine Zugangsdaten. Die vollständige Löschung trennt zuerst die Dienste und löscht anschließend den zentralen Zugang.

Nextcloud erhält diese zentrale Identität nie und verwendet stattdessen den Browser-basierten Login Flow v2.

### Studentische E-Mail

Wenn du die studentische E-Mail nutzt, verbindet sich dein Gerät über eine TLS-geschützte Verbindung direkt mit dem Mailserver der Hochschule Anhalt (`mail.hs-anhalt.de`). Die App verwendet IMAP und SMTP sowie ausschließlich für Empfängervorschläge die Exchange-Funktion `ResolveNames`; Suchbegriffe werden dabei direkt an das Exchange-Adressbuch der Hochschule übertragen. Campus-API, Strapi und Worker sind nicht beteiligt und erhalten weder deine Zugangsdaten noch deine E-Mails oder Suchbegriffe. Die dienstbezogene E-Mail-Adresse und das Passwort werden ausschließlich im sicheren Schlüsselspeicher deines Geräts abgelegt. Für die Offline-Nutzung speichert die App E-Mail-Kopfzeilen, Nachrichteninhalte, beteiligte Adressen und – falls aktiviert – Anhänge in einem verschlüsselten Cache auf diesem Gerät. Das Löschen einer einzelnen E-Mail verschiebt oder entfernt sie auch auf dem Hochschulserver. Optional kannst du Exchange-Termine aktivieren. Dann liest die App Betreff, Beginn, Ende, Ganztags- und Absagestatus sowie Ort deines Standardkalenders direkt vom selben Mailserver und führt sie ausschließlich im Arbeitsspeicher mit den anderen Kalenderquellen zusammen; Nachrichtentexte und Teilnehmerlisten werden dafür nicht angefordert. Exchange-Termine gelangen nicht in Homescreen-Widgets oder geplante Benachrichtigungen. Nur ein von dir bewusst gestarteter Kalenderexport darf die aktuell geladenen Termine an ein von dir gewähltes Ziel übergeben. Nach erfolgreichem „E-Mail-Verbindung und lokale Daten löschen“ sind die dienstbezogenen Zugangsdaten, der lokale Cache und dessen Verschlüsselungsschlüssel entfernt; ein optional hinterlegter zentraler Hochschulzugang bleibt erhalten. Deine E-Mails und Termine auf dem Hochschulserver bleiben unverändert.

### Noten

Wenn du die Noten nutzt, verbindet sich die App direkt und verschlüsselt mit dem für dein Konto ermittelten Prüfungsportal der Hochschule Anhalt: HIS-QIS unter `service.ssc.hs-anhalt.de` oder HISinOne unter `sscportal.ssc.hs-anhalt.de`. Es gibt keinen Zwischenserver: Weder Campus-Backend noch Hostinger erhalten deine Zugangsdaten oder Noten. Dienstbezogener Benutzername, Passwort und Portalwahl werden ausschließlich im sicheren Schlüsselspeicher deines Geräts abgelegt; die Noten werden mit einem geräteeigenen Schlüssel verschlüsselt lokal zwischengespeichert. Ein automatischer Abruf erfolgt höchstens einmal in 24 Stunden, zusätzlich manuell auf deinen Wunsch. Über „Noten-Verbindung und lokale Noten löschen“ werden dienstbezogene Zugangsdaten, Portalwahl, Noten und Verschlüsselungsschlüssel gelöscht; ein optional hinterlegter zentraler Hochschulzugang bleibt erhalten. Für die Verarbeitung auf den Prüfungsportalen ist die Hochschule Anhalt verantwortlich.

Auf HISinOne bietet dir die Notenübersicht zusätzlich bis zu drei feste Bescheinigungs-Buttons (z. B. Leistungsübersicht bestandener und Übersicht fehlender Leistungen) an. Erstellst du eine davon, sendet die App dieselbe Formularseite direkt an `sscportal.ssc.hs-anhalt.de` und ruft das Ergebnis über einen zweistufigen, eng begrenzten Pfad ab: zuerst `/qisserver/rds?state=docdownload` auf dem Portal selbst, danach ein Weiterleiten auf die separate Adresse `untrust-sscportal.ssc.hs-anhalt.de` mit demselben Pfad. Das Dokument bleibt nur im Arbeitsspeicher und wird in der App geöffnet beziehungsweise über die Teilen-Funktion deines Betriebssystems weitergegeben, nie dauerhaft auf dem Gerät archiviert.

### Moodle

Wenn du Moodle verbindest, kommuniziert die App direkt und verschlüsselt mit `moodle.hs-anhalt.de`. Der Moodle-Anmeldevorgang speichert dein Passwort nicht im Moodle-Konto; optional kann dasselbe Passwort nach deiner ausdrücklichen Bestätigung getrennt im zentralen Hochschulzugang liegen. Das von Moodle ausgestellte Sitzungstoken, deine Moodle-Nutzerkennung sowie Kurse, Materialien, Aufgaben, Ankündigungen und Fristen werden sicher beziehungsweise verschlüsselt auf deinem Gerät gespeichert. Campus-Backend und Hostinger erhalten diese Daten nicht. Mit „Moodle-Verbindung und lokale Daten löschen“ werden Token, Nutzerkennung, Cache und zugehörige lokale Synchronisationsdaten gelöscht; ein optional hinterlegter zentraler Hochschulzugang bleibt erhalten. Für die Verarbeitung auf Moodle ist die Hochschule Anhalt verantwortlich.

### Nextcloud

Wenn du Nextcloud verbindest, startet die App den offiziellen Login Flow v2 von `cloud.hs-anhalt.de` im Systembrowser. Dein Hochschulpasswort wird nur dort eingegeben und gelangt nicht an Campus Köthen. Nextcloud stellt der App ein widerrufbares App-Passwort aus; dieses sowie Loginname und Nutzer-ID liegen ausschließlich im gerätegebundenen sicheren Schlüsselspeicher. Die App liest Ordner und von dir ausgewählte Dateien direkt und verschlüsselt per WebDAV unter deiner eigenen Nutzerwurzel. Nach deiner bewussten Aktion kann sie eine lokale Datei dorthin hochladen, ohne eine gleichnamige Datei still zu überschreiben, oder eine ausgewählte Datei beziehungsweise einen Ordner nach Bestätigung dauerhaft löschen; das Löschen eines Ordners umfasst auch dessen Inhalt. Nach einer gesonderten Warnung kann die App über Nextcloud einen öffentlichen, nur lesbaren Link erzeugen. Jede Person mit diesem Link kann die ausgewählte Ressource ohne Anmeldung lesen. Der Link bleibt serverseitig aktiv, bis du ihn in Nextcloud widerrufst; die App speichert oder protokolliert ihn nicht, sondern übergibt ihn unmittelbar an das Teilen-Menü des Betriebssystems. Verzeichnislisten, Dateimetadaten, geladene Dateien und Freigabelinks werden nicht dauerhaft zwischengespeichert, sondern nur vorübergehend im Arbeitsspeicher gehalten. Erst eine bewusste Teilen-/Speichern-Aktion übergibt eine geladene Datei an das Betriebssystem. Beim Trennen versucht die App, das App-Passwort bei Nextcloud zu widerrufen, und löscht die lokale Berechtigung auch bei einem Serverfehler. Campus-Backend, Strapi und Hostinger erhalten diese Daten nicht. Für die serverseitige Verarbeitung in Nextcloud ist die Hochschule Anhalt verantwortlich.

### Chats (Nextcloud Talk)

Wenn du die Chats mit Nextcloud Talk verbindest, startet die App den offiziellen Login Flow v2 von `cloud.hs-anhalt.de` im Systembrowser. Dein Hochschulpasswort wird nur dort eingegeben und gelangt nicht an Campus Köthen. Nextcloud stellt dafür ein eigenes, vom Dateizugang getrenntes und widerrufbares App-Passwort aus; dieses und der Loginname liegen ausschließlich im gerätegebundenen sicheren Schlüsselspeicher. Die App ruft Unterhaltungen, Nachrichten, Mitglieder und das Gruppenverzeichnis direkt und verschlüsselt bei Nextcloud Talk ab und sendet dorthin nur, was du bewusst auslöst: Nachrichten (auf Wunsch lautlos, also ohne Benachrichtigung der anderen), Reaktionen, Erinnerungen an einzelne Nachrichten, die Talk zu deinem Konto speichert und zur gewählten Zeit meldet, Umfragen und Stimmen in Umfragen, Beitritte, Direktchats mit Personen, die du über die Personensuche auswählst, Gruppen mit ihrer Beschreibung, ihren Standardrechten und ihrem Gruppenbild sowie Fotos, Videos, Sprachnachrichten und Dateien, die du auswählst oder aufnimmst und mit dem Sendepfeil abschickst; sie werden dafür in deinem Nextcloud-Ordner „Talk“ abgelegt. Fotos wählst du über die Fotoauswahl des Systems, die der App nur die gewählten Fotos und Videos gibt, oder du nimmst sie mit der Kamera auf. Enthält ein Foto den Aufnahmeort, entfernt die App ihn vor dem Senden auf deinem Gerät, außer du wählst „Mit Standort senden“; lässt er sich nicht entfernen, wird das Foto nicht gesendet. Andere Metadaten des Fotos gehen mit. Das Mikrofon ist nur eingeschaltet, solange du eine Sprachnachricht aufnimmst. Die Aufnahme liegt bis zum Senden oder Verwerfen in einem temporären Ordner der App und wird danach gelöscht. Kamera und Mikrofon nutzt die App erst, nachdem du sie im Betriebssystem erlaubt hast. Raumcodes in Nachrichten erkennt die App nur auf deinem Gerät, um sie mit dem Lageplan zu verknüpfen. Unterhaltungslisten, zuletzt geladene Nachrichten und deine Abschnitte der Chatliste werden verschlüsselt auf deinem Gerät zwischengespeichert. Die Abschnitte sind Schlagworte von Nextcloud Talk: Ihre Namen und welche Chats darin stehen, speichert Talk zu deinem Konto auf `cloud.hs-anhalt.de`, sodass du sie auch in Talk im Browser siehst. Abschnitte, die frühere Versionen nur auf dem Gerät gespeichert haben, überträgt die App einmalig dorthin und löscht sie danach vom Gerät. Ein Gruppenbild wählst du über die Fotoauswahl des Systems; die App erhält nur das gewählte Foto, schneidet es zu und sendet es ohne Metadaten wie den Aufnahmeort an Talk. Geladene Gruppen- und Profilbilder sowie Sprachnachrichten im Chat bleiben nur im Arbeitsspeicher. Fotos im Chat werden zusätzlich verschlüsselt auf deinem Gerät zwischengespeichert, damit sie nicht bei jedem Öffnen neu geladen werden; die am längsten nicht gezeigten entfernt die App automatisch. Ist auf `cloud.hs-anhalt.de` die Statusfunktion von Nextcloud aktiv, kannst du in der App deinen eigenen Status setzen: deine Erreichbarkeit und eine kurze Nachricht mit Emoji, die auf Wunsch nach einer gewählten Zeit verschwindet. Nextcloud speichert ihn zu deinem Konto; er gilt für dein ganzes Nextcloud-Konto und ist für andere Personen dort sichtbar. In Direktchats zeigt die App den Status der anderen Person an. Status hält die App nur im Arbeitsspeicher. Farbe, Abstände und Hintergrund der Chats speichert die App nur auf deinem Gerät; ein eigenes Hintergrundbild bleibt im App-Speicher deines Geräts und wird weder hochgeladen noch geteilt. Standorte, Kategorien, die Gruppenregeln und die Kennzeichnung empfohlener oder ausgeblendeter Gruppen lädt die App über die Campus-API, ohne dabei personenbezogene Daten oder Talk-Inhalte zu übermitteln. Campus-Backend, Strapi und Hostinger erhalten keine Nachrichten, Mitgliedschaften und Zugangsdaten. Eine Gruppe meldest du bewusst über die Feedback-Funktion; Gruppenname und Beitrittslink sind dort vorausgefüllt und du kannst den Text vor dem Senden ändern. Anrufe und Videokonferenzen bietet die App nicht an. Beim Trennen versucht die App, das App-Passwort bei Nextcloud zu widerrufen, und löscht die lokalen Daten der Talk-Verbindung und die lokale Berechtigung auch bei einem Serverfehler. Für die serverseitige Verarbeitung in Nextcloud Talk ist die Hochschule Anhalt verantwortlich.

### Kontaktkarten

Eigene und bewusst gespeicherte Kontaktkarten sowie gespeicherte Bildkopien liegen verschlüsselt auf dem Gerät. Die Kamera liest QR-Codes auf dem Gerät. Der QR-Code enthält die ausgewählten Kontaktdaten direkt. Für das Profilbild enthält er nur den Freigabelink. Empfänger können sie lesen und weitergeben. Die freiwillig geteilte Talk-Nutzer-ID ist eine unbestätigte Kontaktangabe. Erst wenn die empfangende Person den Chat bewusst öffnet, wird sie direkt an die Hochschul-Nextcloud gesendet. Ein ausgewähltes Profilbild bleibt zunächst lokal. Erst nach Bestätigung lädt die App eine verkleinerte Kopie ohne Kamerametadaten in das eigene Nextcloud-Dateikonto und erstellt einen öffentlichen Nur-Lese-Link mit serverseitigem Ablaufdatum drei Kalendertage später. Jede Person mit dem Link kann das Bild bis zum Ablauf oder Widerruf laden. Die App ruft das Bild erst nach einem Tipp direkt von cloud.hs-anhalt.de ab. Eine gespeicherte Bildkopie bleibt offline verfügbar, bis die Karte gelöscht wird. Die App hält die für Widerruf und Bereinigung nötigen Angaben verschlüsselt und kontogebunden und versucht, abgelaufene oder fehlgeschlagene Freigabekopien beim App-Start zu entfernen. Die Datei kann im Nextcloud-Papierkorb verbleiben. Campus API, Strapi, Telemetrie und App-Protokolle erhalten keine Kontaktdaten, Bilder oder Freigabelinks. Kategorien und Speicherzeitpunkte gespeicherter Karten bleiben verschlüsselt auf dem Gerät. Ein Tipp auf die E-Mail-Adresse trägt sie in einen lokalen Entwurf im Mailclient ein. Webex-Links werden erst auf deinen Tipp geöffnet.

### Finanzanträge und Feedback

Finanzanträge stellst du im Antragsportal der Studierendenschaft. Die App öffnet dafür den Browser. Wenn du Feedback absendest, übermittelt die App den gewählten Bereich, den Text und, falls angegeben, deinen Namen direkt und verschlüsselt an das Portal. Feedback-Entwürfe, Vorgänge und ihre geheimen Links werden verschlüsselt auf deinem Gerät gespeichert, bis du sie löschst. Bereits mit einer früheren App-Version eingereichte Anträge können weiterhin lokal angezeigt werden. Für das Portal gelten dessen Datenschutzhinweise.

### Reaktionen und Umfragen

Wenn du reagierst oder abstimmst, verarbeitet das Campus-Backend deine Auswahl und den Hash einer zufälligen Installationskennung. Pro Installation zählt eine Reaktion pro Beitrag und eine Stimme pro Umfrage. Andere Nutzer sehen die zusammengefassten Anzahlen.

### Mensakarten-Guthaben

Die App liest das Guthaben per NFC. Der zuletzt ausgelesene Betrag und der Zeitpunkt bleiben verschlüsselt auf deinem Gerät. Die App liest keine Kartennummer aus und überträgt die Daten nicht.

### Benachrichtigungen

Benachrichtigungen werden auf deinem Gerät geplant. Wenn du sie aktivierst, können Termine, Stundenplan, Moodle-Fristen, Speiseplan und deine Favoriten für lokale Erinnerungen verwendet werden. Die Kategorie „Neue E-Mails“ erlaubt einen direkten IMAP-Abruf im Hintergrund, dessen Zeitpunkt das Betriebssystem bestimmt. Der Hinweis enthält weder Absender noch Betreff, Inhalt oder Nachrichtenkennung und führt zum Posteingang. Die Kategorie „Gruppen-Chats“ bleibt auch nach der allgemeinen Aktivierung aus, bis du sie einschaltest. Dann fragt die App Nextcloud Talk direkt im Hintergrund nach neuen Benachrichtigungen; den Zeitpunkt bestimmt das Betriebssystem, ein Push-Dienst wird nicht verwendet. Der Hinweis zeigt den Betreff und Text der Talk-Benachrichtigung, bei als sensibel markierten oder unbekannten Unterhaltungen nur einen allgemeinen Text. Unter Mehr → Einstellungen → Benachrichtigungen kannst du die Kategorie oder alle Benachrichtigungen deaktivieren.

### Direkte Dienste und externe Links

Bei studentischer E-Mail, Noten, Moodle, Nextcloud und Chats stellt die App lediglich die direkte Verbindung zu den Systemen der Hochschule Anhalt her; für die dortige serverseitige Verarbeitung ist die Hochschule Anhalt verantwortlich. Externe Webseiten, Telefon- oder E-Mail-Links werden erst nach deiner Auswahl an das Betriebssystem übergeben. Für deren Verarbeitung gelten die Hinweise des jeweiligen Anbieters. Die App enthält keine Analyse-, Werbe- oder Crash-Reporting-SDKs. Apple und Google können beim Download und bei Nutzung ihrer App Stores Daten in eigener Verantwortung verarbeiten.

### Erforderlichkeit der Angaben

Für öffentliche Inhalte ist keine Registrierung erforderlich. Die technisch anfallenden Verbindungsdaten sind für einen Online-Abruf unvermeidbar. Zugangsdaten und sonstige Angaben für E-Mail, Noten, Moodle, Nextcloud, Chats oder Feedback stellst du freiwillig bereit; ohne sie kann die jeweils gewählte Funktion nicht oder nur eingeschränkt genutzt werden. Es findet keine automatisierte Entscheidungsfindung und kein Profiling statt.

### Deine Rechte

Soweit personenbezogene Daten durch einen der Verantwortlichen verarbeitet werden, hast du nach Maßgabe der DSGVO insbesondere Rechte auf Auskunft, Berichtigung, Löschung, Einschränkung der Verarbeitung, Datenübertragbarkeit und Widerspruch. Richte Anfragen zur App an [erik@leviora.studio](mailto:erik@leviora.studio) und Anfragen zum Campus-Backend, zu redaktionellen Inhalten oder zum Antragsportal an [stura@hs-anhalt.de](mailto:stura@hs-anhalt.de). Du kannst dich außerdem gemäß Art. 77 DSGVO bei einer Datenschutzaufsichtsbehörde beschweren, insbesondere bei der Landesbeauftragten für den Datenschutz Sachsen-Anhalt, Otto-von-Guericke-Straße 34a, 39104 Magdeburg, E-Mail: [poststelle@lfd.sachsen-anhalt.de](mailto:poststelle@lfd.sachsen-anhalt.de).

### Änderungen dieser Erklärung

Diese Erklärung wird angepasst, wenn sich Funktionen, Empfänger oder rechtliche Anforderungen ändern. Die jeweils in der App angezeigte Fassung gilt für die dort beschriebenen Verarbeitungen.

### Unabhängigkeitshinweis

Campus Köthen ist keine offizielle App der Hochschule Anhalt. Die App wird von Erik Engler über die App Stores bereitgestellt. Das Campus-Backend und die redaktionellen Inhalte werden von der rechtlich selbstständigen Studierendenschaft der Hochschule Anhalt betrieben. Die Hochschule Anhalt selbst ist weder Entwicklerin noch Betreiberin der App.

---

## Impressum

### Anbieter der mobilen App

Erik Engler<br>
handelnd unter „Leviora Studio“<br>
Gartenstraße 29C<br>
06406 Bernburg<br>
Deutschland

E-Mail: [erik@leviora.studio](mailto:erik@leviora.studio)<br>
Telefon: [+49 151 10481071](tel:+4915110481071)

### Entwicklung

Leviora Studio (Erik Engler)

Mitentwicklung: Jona Loreen Sommer<br>
Jona Loreen Sommer ist nicht Teil von Leviora Studio.

### Betrieb des Campus-Backends und Herausgabe der Inhalte

Studierendenschaft der Hochschule Anhalt<br>
Körperschaft des öffentlichen Rechts<br>
vertreten durch den Sprecherrat des Studierendenrates<br>
Bernburger Straße 55<br>
06366 Köthen<br>
Deutschland

E-Mail: [stura@hs-anhalt.de](mailto:stura@hs-anhalt.de)

### Verantwortlich für journalistisch-redaktionelle Inhalte gemäß § 18 Abs. 2 MStV

Erik Engler<br>
Vorsitzender des Studierendenrates Köthen<br>
Bernburger Straße 55<br>
06366 Köthen<br>
Deutschland

### Urheberrecht

Copyright © 2026 Erik Engler, handelnd unter „Leviora Studio“, und Jona Loreen Sommer

### Unabhängigkeitshinweis

Campus Köthen ist keine offizielle App der Hochschule Anhalt. Die App wird von Erik Engler über die App Stores bereitgestellt. Das Campus-Backend und die redaktionellen Inhalte werden von der rechtlich selbstständigen Studierendenschaft der Hochschule Anhalt betrieben. Die Hochschule Anhalt selbst ist weder Entwicklerin noch Betreiberin der App.
