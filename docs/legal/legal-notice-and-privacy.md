# Campi Anhalt – Legal notice and privacy policy

Legal notice last updated: 7 December 2026 · Privacy policy last updated: 10 December 2026

## Legal notice

### Provider of the mobile app

Erik Engler\
trading as “Leviora Studio”\
Gartenstraße 29C\
06406 Bernburg\
Germany

Email: [erik@leviora.studio](mailto:erik@leviora.studio)\
Phone: [+49 151 10481071](tel:+4915110481071)

### Development

Leviora Studio (Erik Engler)

Co-development: Jona Loreen Sommer\
Jona Loreen Sommer is not part of Leviora Studio.

### Operation of the Campus backend and publication of content

Student body of Hochschule Anhalt\
Public-law corporation\
represented by the spokespersons' council of the student council\
Bernburger Straße 55\
06366 Köthen\
Germany

Email: [stura@hs-anhalt.de](mailto:stura@hs-anhalt.de)

### Person responsible for journalistic and editorial content under section 18(2) of the German State Media Treaty

Erik Engler\
Chair of the Köthen Student Council\
Bernburger Straße 55\
06366 Köthen\
Germany

### Copyright

Copyright © 2026 Erik Engler, trading as “Leviora Studio”, and Jona Loreen Sommer

### Independence notice

Campi Anhalt is not an official Hochschule Anhalt app. The app is distributed through app stores by Erik Engler. The Campus backend and editorial content are operated by the legally independent student body of Hochschule Anhalt. Hochschule Anhalt itself neither develops nor operates the app.

---

## Privacy policy

### Scope and controllers

This privacy policy describes the processing of personal data in the “Campi Anhalt” mobile app. Erik Engler, trading as “Leviora Studio”, Gartenstraße 29C, 06406 Bernburg, Germany, email: [erik@leviora.studio](mailto:erik@leviora.studio), is responsible for providing the app and for processing on the device. The student body of Hochschule Anhalt, a public-law corporation represented by the spokespersons' council of the student council, Bernburger Straße 55, 06366 Köthen, Germany, email: [stura@hs-anhalt.de](mailto:stura@hs-anhalt.de), is responsible for the Campus API, the content management system, editorial content, and the application and feedback system. Each entity is responsible for its respective area described here.

### Data protection officer

The data protection officer of the student council is Florian Steglich. The data protection officer is responsible for processing by the student body and can be reached by email at [florian.steglich@student.hs-anhalt.de](mailto:florian.steglich@student.hs-anhalt.de) or in writing at the student body's address: Student body of Hochschule Anhalt, Attn: Data Protection Officer, Bernburger Straße 55, 06366 Köthen, Germany. You can contact the data protection officer with any question about how the student body processes your data and about exercising your rights.

### Campus API and public content

When retrieving news with its channels and tags, events, contacts, room, canteen, timetable and university sports data, public calendars, locations and group directory details, reaction and poll counts, and editorial images, the app connects securely to the student body's Campus API. In particular, the IP address, the time and target of the request, transmitted query parameters such as language, date range, selected channels, tags, calendars, canteen and course groups or search terms from the course group search, and usual connection information are processed technically; for posts, the installation identifier is sent as well (see “Reactions and polls”). This is necessary to deliver the requested content and to protect the service against overload and abuse by limiting requests per IP address. The legal basis is Article 6(1)(e) GDPR in conjunction with section 65(1) of the Higher Education Act of Saxony-Anhalt. The public Campus API has no user accounts, uses no advertising, analytics or tracking services, and creates no usage profiles. The separate CMS administration area, by contrast, uses accounts and technically necessary sessions for authorised editorial staff; public app requests require no CMS sign-in, and the app never connects to the CMS directly.

### Retention in the Campus backend

Technical connection data is processed when a request is handled. To limit requests, the web server also keeps IP addresses in a bounded memory area until newer entries replace them; it does not write them to disk for this purpose. The versioned configuration disables application and access logging for the Campus API, worker and Strapi, and nginx logging for the Campus service. The effective configuration on the running server has not yet been verified.

During security events, the IP address, time and technical characteristics of a connection or attack attempt may also appear in local system and security logs on the shared server. According to the operator, systemd-journald, the daily rotated rsyslog files and the Fail2ban log are normally retained locally for about 15 days. This is not a promise to delete every server log file by then. These data are used to diagnose faults and to detect, investigate and defend against attacks. For the student body, the legal basis is Article 6(1)(e) GDPR in conjunction with section 65(1) of the Higher Education Act of Saxony-Anhalt.

Data relating to a specific security incident may be retained until investigation and mitigation are complete and as required by law. Campus, editorial and synchronisation data held in the backend is kept separate from data on your device. How long reactions and votes are stored is described under “Reactions and polls”.

### Hosting by Hostinger

The Campus backend runs on an Ubuntu 24 VPS in Germany. The student body's hosting provider and processor is Hostinger International Ltd., 61 Lordou Vironos Street, 6023 Larnaca, Cyprus. The primary server location is therefore within the European Union. The student body and Hostinger have entered into a data processing agreement under Article 28 GDPR. Hostinger processes hosting data on the student body's instructions and may engage sub-processors for this purpose. Where data is transferred outside the European Economic Area to a country for which the European Commission has not adopted an adequacy decision, the data processing agreement provides for the Standard Contractual Clauses under Commission Implementing Decision (EU) 2021/914 as an appropriate safeguard. Information about the sub-processors used, possible transfers and the safeguards is available at [https://www.hostinger.com/legal/dpa](https://www.hostinger.com/legal/dpa).

According to the operator, Hostinger creates an automatic server backup every week on servers within the EU. Two backups are retained; the oldest is deleted when a new backup is created. A security log entry held locally for about 15 days may therefore remain in a backup for up to about 29 days after its creation, if included in that backup. This calculation applies only to such log entries, not to the retention of other backed-up data. Retention of Hostinger's own logs and any different rules for other backups have not been established.

### Local data on your device

The app stores settings for language and appearance, selected channels, tags, calendars and course groups, canteen settings and filters, favourites, saved events, tasks you create, detected timetable changes, and cached public content and images on your device. Saved events, tasks and timetable changes are encrypted; settings and public content are stored unencrypted in the app's private storage. On Android, the app's data is excluded from device backups. On iOS, settings and details of the image cache may become part of an iCloud or computer backup; the encrypted content is excluded, and entries in the secure keystore are tied to this device. This storage is necessary to provide the app functions and offline use you request (section 25(2)(2) TDDDG). Where personal data is processed in this context, the legal basis is Article 6(1)(b) GDPR, as the processing is necessary to provide the app functions you expressly request.

The app's own functions and the Campus backend do not use cookies. Technically necessary session cookies may be used when signing in directly to the exam portals. They are held temporarily in memory only and deleted after the request has been completed. There are no advertising identifiers or cross-device tracking; for the random installation identifier, see “Reactions and polls”.

If you share a document or file through the operating system's share sheet, the app creates an unencrypted temporary copy for it. Files from the photo or file picker, camera photos and voice recordings also stay in the app's temporary folder until they are sent. The app deletes such copies at the latest the next time it starts.

Settings and content you create remain stored until you change or delete them in the app. “Reset local app data” resets appearance and selected settings, but not all local data. The app replaces cached public content and images automatically. You remove all other local data by uninstalling the app or, on Android, clearing its storage in the system settings. Credentials and personal caches have their own deletion controls in the respective features; use these before uninstalling because entries in the secure keystore, such as credentials and the installation identifier, may survive uninstalling on iOS.

### Calendar widget

The optional home-screen widget receives only the calendar data already merged on your device, without Exchange appointments and cancelled events. It does not fetch data from the internet itself. By default, the app writes only the start, end, an all-day flag and an internal event identifier for each event to the widget storage provided by the operating system; the widget then shows only “Event”. The identifier can contain details such as the identifier of a post or the name of a favourite dish, but it is not displayed. Titles and locations are included only after you explicitly enable them and may then be visible on a visible or locked device. Android stores this data in private app storage and excludes it from backups; iOS stores it in the App Group container shared by the app and widget, which may become part of an iCloud or computer backup. When you disable the feature, the app overwrites the widget content with an empty, redacted state. The operating system controls update timing and home-screen presentation.

### Central university access

You can save your university email address, username and password in this device's secure keystore. The app saves the credentials after you confirm and sign in successfully to at least one service. Email uses the email address; Moodle and Grades use the username. Each service signs in directly to its university system; Email and Grades additionally keep their own copy of their credentials in the secure keystore, while Moodle stores only a token. Nextcloud uses browser sign-in and does not receive the central credentials. If you change the password, the app signs the connected services in again with it. If you switch accounts, the other services are disconnected and must be connected again explicitly. The Campus backend, Strapi and worker receive no credentials. “Delete university access completely” first disconnects all connected services, including Nextcloud and Chats, and deletes the central credentials only once all disconnections have succeeded; otherwise they stay stored so you can try again. Settings, channel subscriptions, canteen favourites and tasks are kept.

### Student email

When you use the student email feature, your device connects directly to the Hochschule Anhalt mail server (mail.hs-anhalt.de) over TLS-protected connections. The app uses IMAP and SMTP as well as the Exchange Web Services of the same server: ResolveNames for recipient suggestions and, only after you enable Exchange appointments, FindItem for your calendar. The app signs these Exchange requests in with your email address and password over HTTPS. From two characters on, after a short pause in typing, the app sends the text in the recipient field to the mail server, which searches your Exchange contacts and the university address book; the app does not store the results. A search in your mailbox is also carried out by the mail server. The Campus API, Strapi and worker are not involved and receive neither your credentials nor your email or search terms. The service-specific email address and password are stored only in your device's secure keystore.

For offline use, the app stores email headers, message contents including embedded images and image attachments, and involved addresses for the inbox in an encrypted cache on this device. Other attachments are added if “Download attachments” is enabled or when you open an attachment. The app removes message contents of email older than 180 days and headers of email older than 365 days from the cache; it keeps the headers of the 50 newest emails regardless of their age. On the university server, the app changes only what you trigger: it sends email and stores a copy in the folder for sent email, marks opened email as read, moves email to other folders, and moves deleted email to the trash or removes it there permanently.

You may optionally enable Exchange appointments. The app then reads subject, start, end, all-day and cancellation status, and location from your default calendar directly from the same mail server and merges them with the app calendar only in memory; message bodies and attendee lists are not requested. Exchange appointments never enter home-screen widgets or scheduled notifications. After a successful “Delete email connection and local data”, the service-specific credentials, local cache and its encryption key are removed and Exchange appointments and background checks are switched off; an optional central university access is retained. Your email on the university server remains unchanged; the same applies to your appointments.

### Grades

When you use grades, the app connects directly and securely to the Hochschule Anhalt exam portals: HISinOne at sscportal.ssc.hs-anhalt.de and HIS-QIS at service.ssc.hs-anhalt.de. During setup, the app first signs in to HISinOne and, if no grades are found there or sign-in fails, to HIS-QIS; afterwards it uses only the portal identified, which you can also switch yourself. There is no intermediary server: neither the Campus backend nor Hostinger receives your credentials or personal portal data. Credentials and portal choice remain only in the secure keystore; grades are cached locally in encrypted form. When you open the grades view, the app refreshes automatically at most once every 24 hours, otherwise when you ask it to; it does not fetch grades in the background.

On HISinOne, you can generate the certificates the portal offers as print buttons on the grade overview. To do so, the app signs in again, submits the form of the chosen button and follows only redirects to the path /qisserver/rds?state=docdownload, first on sscportal.ssc.hs-anhalt.de and then only on the separate address untrust-sscportal.ssc.hs-anhalt.de, and then signs out again. Generated documents are held in memory only; for sharing, see “Local data on your device”. “Delete grades connection and local grades” deletes the credentials, portal choice, cached grades and the associated key; an optional central university access is retained. Hochschule Anhalt is responsible for processing on the exam portals.

### Moodle

When you connect Moodle, the app communicates directly and securely with moodle.hs-anhalt.de. When connecting, it sends your username and password to Moodle once and receives a web service token in return; it does not store the password for Moodle. After your explicit confirmation, the same password may optionally be stored separately in the central university access. The token, your Moodle user ID and your username are stored in the secure keystore. Courses and course content, assignments with submission and grading status, announcements and forum posts with their authors' names, embedded images, forum attachments you open, and deadlines are stored encrypted on your device; other course files are held in memory only. While the app is open, it refreshes this data automatically at most once an hour, otherwise when you ask it to. The app only reads from Moodle. The one exception is a forum reply you deliberately send: the app then transmits its subject and text to Moodle without subscribing you to the discussion. The Campus backend and Hostinger do not receive this data. “Delete Moodle connection and local data” deletes the token, user ID, cache and associated local synchronisation data from the device; the token is not revoked at Moodle. An optional central university access is retained. Hochschule Anhalt is responsible for processing on Moodle.

### Nextcloud

When you connect Nextcloud, the app starts the official Login Flow v2 for cloud.hs-anhalt.de in the system browser. Your university password is entered only there and is not received by Campi Anhalt. Nextcloud issues the app with a revocable app password; it, the login name and user ID remain exclusively in the device-bound secure keystore. The app reads folders and files directly over encrypted WebDAV below your own user root. After your deliberate action, it can upload a local file without silently overwriting an existing file with the same name, or permanently delete a file or folder after confirmation; deleting a folder also deletes its contents. The file access creates no shares and no public links; the only exception is the optional profile picture of a contact card (see “Contact cards”). Folder listings, file metadata and downloaded files are held only in memory; for sharing, see “Local data on your device”. Favourites you mark contain only account-scoped file paths and are encrypted in the secure keystore. When disconnecting, the app attempts to revoke the app password in Nextcloud and removes the local credential and favourites even if the server fails. The Campus backend, Strapi and Hostinger do not receive these data. Hochschule Anhalt is responsible for server-side processing in Nextcloud.

### Chats (Nextcloud Talk)

When you connect the chats to Nextcloud Talk, the app starts the official Login Flow v2 for cloud.hs-anhalt.de in the system browser. Your university password is entered only there and is not received by Campi Anhalt. Nextcloud issues a separate, revocable app password for this, independent of the file access; it, the login name and the user ID are stored only in the device-bound secure keystore.

The app loads conversations, messages, members and the group directory directly and securely from Nextcloud Talk. It loads photos and voice messages as soon as the message is shown. It sends to Talk what you trigger: messages (text messages silently, without notifying the others, if you choose), editing and deleting your own messages, reactions, reminders about single messages, which Talk stores with your account and delivers at the chosen time, polls, votes and closing polls, joins, leaving or deleting chats and groups, direct chats with people you choose in the person search, groups with their description (including location and category), default permissions and group picture, adding a group to the group directory, where signed-in users of the university's Nextcloud can find it, adding a person as moderator, favourite, archive and notification level per chat, and photos, videos, voice messages and files you send with the send arrow, which are stored in your Nextcloud folder “Talk” for this. While you read, the app automatically sets your read marker in Talk; depending on the Talk settings, others can see how far you have read. For the person search and for @ mentions, the app sends the text you type to Nextcloud.

You choose photos and videos with the system photo picker, which gives the app only the photos and videos chosen, and files with the file picker. The app's camera takes photos only, not videos. If a photo records where it was taken, the app removes the location on your device before sending, unless you choose “Send with location”; if it cannot be removed, the photo is not sent. If the app cannot determine whether a photo contains a location, it sends the photo unchanged. Other metadata of the photo is usually kept; if the app has to save the photo again to remove the location, that metadata is dropped. The app sends videos and files unchanged, including any location stored in them. The microphone is on only while you record a voice message. The recording stays in a temporary folder of the app until you send or discard it and is deleted afterwards; the app removes leftovers at the latest the next time it starts. The app uses the camera and microphone only after you allow them in the operating system.

The app recognises room codes in messages only on your device, to link them to the campus map. Conversation lists, the message history of your chats (up to 5,000 messages per chat) and your sections of the chat list are stored encrypted on your device. Searching messages happens only on your device; these search terms are not sent to Talk. The sections are Nextcloud Talk tags: Talk stores their names and which chats are in them with your account on cloud.hs-anhalt.de, so you also see them in Talk in the browser. Sections that earlier versions kept only on the device are moved there once and then deleted from the device. You choose a group picture with the system photo picker; the app receives only the chosen photo, crops it and sends it to Talk without metadata such as the location it was taken. Loaded group and profile pictures, and voice messages in the chat, stay in memory only. Photos in the chat are also cached encrypted on your device so they are not loaded again each time; the app removes those not shown for the longest time automatically.

If Nextcloud's status feature is enabled on cloud.hs-anhalt.de, you can set your own status in the app: your availability and a short message with an emoji that can disappear after a time you choose. Nextcloud stores it with your account; it applies to your whole Nextcloud account and is visible to other people there. In direct chats the app shows the other person's status. The app keeps statuses in memory only. Colour, spacing and background of the chats are stored only on your device; your own background picture stays in the app's storage on your device and is neither uploaded nor shared. Locations, categories, the group rules and the marking of recommended or hidden groups are loaded via the Campus API without sending Talk content, memberships or identifiers; only the connection data described under “Campus API and public content” arises. The Campus backend, Strapi and Hostinger receive no messages, memberships or credentials. You report a group deliberately through the feedback feature; the group name and join link are prefilled there and you can change the text before sending. The app does not offer calls or video conferences. When you disconnect, the app tries to revoke the app password at Nextcloud and deletes the local data of the Talk connection and the local authorisation even if the server cannot be reached. Hochschule Anhalt is responsible for server-side processing in Nextcloud Talk.

### Contact cards

Your own cards, contacts you choose to save and saved picture copies are encrypted on your device, as are the categories and save times of saved cards. A card can contain name, degree programme, email address, phone number and Webex link, and optionally a link to your profile picture and your Talk user ID. The QR code contains the selected details directly; for the profile picture, it contains only the share link. Recipients can read and pass them on. The camera reads QR codes on the device. An optionally shared Talk user ID is unverified contact information. The recipient sends it directly to the university's Nextcloud only by choosing to open the chat; Talk then creates the direct chat for both people.

A profile picture requires a connected Nextcloud file access. A selected picture initially stays on the device. After confirmation, the app uploads a reduced copy without camera metadata to the folder “/ZZ-Campi Anhalt/Freigegebene Bilder” in your Nextcloud Files account and creates a public read-only link with a server-side expiry date three calendar days later. Anyone with the link can download the picture until expiry or revocation. On the recipient's device, the app fetches the picture directly from cloud.hs-anhalt.de only when tapped. A saved picture copy stays available offline until the card is deleted. The app keeps the minimum information for revocation and cleanup encrypted and tied to the account, and attempts to remove expired or failed share copies when the app starts, provided the same Nextcloud file access is connected. If you disconnect it first, the copy stays in your Nextcloud folder; the link still expires on the server. The file may remain in the Nextcloud trash. Campus API, Strapi, telemetry and app logs receive no contact details, pictures or share links. Tapping the email address opens the compose screen of the app's mail client with that address as recipient; nothing is sent until you tap send. Webex links open in an external app only when you tap them.

### Funding applications and feedback

Submit funding applications on the student body's portal at [https://antrag.sturahsa.de](https://antrag.sturahsa.de). The app opens it in your browser. For feedback, the app loads the list of areas from the portal. When you send feedback, it sends the selected area, text and optional name directly to the portal over an encrypted connection, together with a random key that prevents duplicate submissions. To show the status, the app sends the secret status link to the portal when you open a case and while it is displayed; it loads receipts and documents into memory only. “Open submission” passes the status link to your browser. The Campus API does not receive these details. Feedback drafts, submissions including the text sent, and their secret links are stored encrypted on your device until you delete them, either individually with “Remove case from this device” or all at once with “Delete local submission data and documents”. Applications submitted with earlier app versions, and application drafts created there together with their encrypted files, also remain on your device until deleted. The portal's own privacy notice applies.

### Reactions and polls

While the app shows posts with reactions, it asks the Campus backend for the current counts about every five seconds and sends a randomly generated installation identifier stored in your device's secure keystore. The backend derives a hash from it to show you your own choice; merely viewing stores nothing. When you react or vote, the backend stores your choice together with this hash, without a time stamp or IP address. This allows one reaction per post and one vote per poll for each installation. Your reactions and votes are linked to each other through the same hash but are not analysed. Other users see only aggregate counts. You can remove a reaction and change a vote, but not withdraw it. The backend deletes the entries in its next regular clean-up after the post is no longer published; server backups may contain them until those backups are deleted as scheduled. The installation identifier remains stored until you uninstall the app or, on Android, clear its storage; on iOS it may survive uninstalling. The app does not require an account for this.

### Canteen card balance

The app reads the balance via NFC when you start a scan. It stores only the latest balance and the time of the reading, encrypted on the device; “Delete saved balance” removes both. It does not collect the card identifier, keep the raw response or transmit this data.

### Notifications

Notifications are scheduled on your device and held by the operating system until delivery. If enabled, local alerts may use saved and public events, your timetable, Moodle deadlines, newly entered grades, canteen menus and your favourites. Reminders for events and favourite dishes and the daily summary may name the title, location or dish and appear on the lock screen; alerts for Moodle deadlines and new grades are worded neutrally. The “New emails” category is on after notifications are enabled as soon as email is connected. It allows direct, read-only IMAP checks in the background at times set by the operating system; for this, the app remembers only the position of the last message checked, in the secure keystore. The alert shows no sender, subject, message content or message identifier and opens the inbox. The Campus API, worker and Strapi are not involved. The “Chats” category stays off even after notifications are enabled until you switch it on. The app then asks Nextcloud Talk directly in the background for new notifications from all chats, including direct chats and reminders; the operating system decides when, and no push service is used. The alert shows the subject and text of the Talk notification, or only a generic text for conversations marked as sensitive or unknown. You can turn off individual categories or all notifications under More → Settings → Notifications.

### Direct services and external links

The app connects directly to Hochschule Anhalt systems for email, grades, Moodle, Nextcloud, chats (Nextcloud Talk) and contact card profile pictures, and directly to the student body's application portal for feedback. Hochschule Anhalt is responsible for processing on its systems. External websites and telephone, email and Webex links are passed to the operating system only after you select them and open in an external app. The respective provider's information applies to its processing. The app contains no analytics, advertising or crash-reporting SDKs and does not load fonts or map data from the internet. Apple and Google may process data on their own responsibility when you download the app or use their app stores.

### Whether data is required

No registration is required for public content. Technical connection data is unavoidable for an online request. You provide credentials and other information for email, grades, Moodle, Nextcloud, chats, contact cards or feedback voluntarily; without it, the selected feature cannot be used or can be used only to a limited extent. There is no automated decision-making or profiling.

### Your rights

Where a controller processes personal data, you have, subject to the GDPR's conditions, rights including access, rectification, erasure, restriction of processing, data portability and objection. Send requests about the app to [erik@leviora.studio](mailto:erik@leviora.studio) and requests about the Campus backend, editorial content or application portal to [stura@hs-anhalt.de](mailto:stura@hs-anhalt.de). Under Article 77 GDPR, you may also lodge a complaint with a supervisory authority, in particular the Saxony-Anhalt Commissioner for Data Protection, Otto-von-Guericke-Straße 34a, 39104 Magdeburg, Germany, email: [poststelle@lfd.sachsen-anhalt.de](mailto:poststelle@lfd.sachsen-anhalt.de).

### Changes to this policy

This policy will be updated if features, recipients or legal requirements change. The version displayed in the app applies to the processing described there.

### Independence notice

Campi Anhalt is not an official Hochschule Anhalt app. The app is distributed through app stores by Erik Engler. The Campus backend and editorial content are operated by the legally independent student body of Hochschule Anhalt. Hochschule Anhalt itself neither develops nor operates the app.
