# Legal notice

Last updated: 6 December 2026

## Provider of the mobile app

Erik Engler\
trading as “Leviora Studio”\
Gartenstraße 29C\
06406 Bernburg\
Germany

Email: erik@leviora.studio\
Phone: +49 151 10481071

## Development

Leviora Studio (Erik Engler)

Co-development: Jona Loreen Sommer\
Jona Loreen Sommer is not part of Leviora Studio.

## Operation of the Campus backend and publication of content

Student body of Hochschule Anhalt\
Public-law corporation\
represented by the spokespersons' council of the student council\
Bernburger Straße 55\
06366 Köthen\
Germany

Email: stura@hs-anhalt.de

## Person responsible for journalistic and editorial content under section 18(2) of the German State Media Treaty

Erik Engler\
Chair of the Köthen Student Council\
Bernburger Straße 55\
06366 Köthen\
Germany

## Copyright

Copyright © 2026 Erik Engler, trading as “Leviora Studio”, and Jona Loreen Sommer

## Independence notice

Campus Köthen is not an official Hochschule Anhalt app. The app is distributed through app stores by Erik Engler. The Campus backend and editorial content are operated by the legally independent student body of Hochschule Anhalt. Hochschule Anhalt itself neither develops nor operates the app.

---

# Privacy

Last updated: 2 October 2026

## Scope and controllers

This privacy policy describes the processing of personal data in the “Campus Köthen” mobile app. Erik Engler, trading as “Leviora Studio”, Gartenstraße 29C, 06406 Bernburg, Germany, email: erik@leviora.studio, is responsible for providing the app and for processing on the device. The student body of Hochschule Anhalt, a public-law corporation represented by the spokespersons' council of the student council, Bernburger Straße 55, 06366 Köthen, Germany, email: stura@hs-anhalt.de, is responsible for the Campus API, the content management system, editorial content, and the application and feedback system. Each entity is responsible for its respective area described here.

## Campus API and public content

When retrieving news, events, contacts, rooms, canteen menus, timetables and public calendar data, the app establishes an encrypted connection to the student body's Campus API. The technical data processed includes in particular the IP address, time and target of the request, transmitted query parameters such as date range, language or selected course group, and customary connection information. This is necessary to deliver the requested content, diagnose faults and protect the service against misuse and attacks. The legal basis is Article 6(1)(e) GDPR in conjunction with section 65(1) of the Higher Education Act of Saxony-Anhalt. The public Campus API has no user accounts, uses no advertising, analytics or tracking services, and creates no user profiles. The separate CMS administration area uses accounts and technically necessary sessions for authorised editorial staff; public app requests do not require a CMS login.

## Retention in the Campus backend

Technical connection data may be processed temporarily when a request is handled. The versioned configuration disables application and access logging for the Campus API, worker and Strapi, and nginx logging for the Campus service. The effective configuration on the running server has not yet been verified.

During security events, the IP address, time and technical characteristics of a connection or attack attempt may also appear in local system and security logs on the shared server. According to the operator, systemd-journald, the daily rotated rsyslog files and the Fail2ban log are normally retained locally for about 15 days. This is not a promise to delete every server log file by then. These data are used to diagnose faults and to detect, investigate and defend against attacks. For the student body, the legal basis is Article 6(1)(e) GDPR in conjunction with section 65(1) of the Higher Education Act of Saxony-Anhalt.

## Hosting by Hostinger

The Campus backend runs on an Ubuntu 24 VPS in Germany. The student body's hosting provider and processor is Hostinger International Ltd., 61 Lordou Vironos Street, 6023 Larnaca, Cyprus. The primary server location is therefore within the European Union. The student body and Hostinger have entered into a data processing agreement under Article 28 GDPR. Hostinger processes hosting data on the student body's instructions and may engage sub-processors for this purpose. Where data is transferred outside the European Economic Area to a country for which the European Commission has not adopted an adequacy decision, the data processing agreement provides for the Standard Contractual Clauses under Commission Implementing Decision (EU) 2021/914 as an appropriate safeguard. Information about the sub-processors used, possible transfers and the safeguards is available at https://www.hostinger.com/legal/dpa.

According to the operator, Hostinger creates an automatic server backup every week on servers within the EU. Two backups are retained; the oldest is deleted when a new backup is created. A security log entry held locally for about 15 days may therefore remain in a backup for up to about 29 days after its creation, if included in that backup. This calculation applies only to such log entries, not to the retention of other backed-up data. Retention of Hostinger's own logs and any different rules for other backups have not been established.

## Local data on your device

The app stores settings for language and appearance, selected channels, calendars and course group, canteen settings and favourites, saved events, tasks you create, and cached public content solely on your device. This storage is necessary to provide the app functions and offline use you request (section 25(2)(2) TDDDG). Where personal data is processed in this context, the legal basis is Article 6(1)(b) GDPR, as the processing is necessary to provide the app functions you expressly request. The app's own functions and the Campus backend do not use cookies. Technically necessary session cookies may be used when signing in directly to the exam portals. They are held temporarily in memory only and deleted after the request has been completed. There are no advertising identifiers or cross-device tracking. Settings and local content remain stored until you delete or reset them in the app. Credentials and personal caches have their own deletion controls in the respective features; use these before uninstalling because operating systems handle deletion of securely stored keys upon uninstall differently.

## NFC canteen-card balance check

When you tap “Canteen card balance” in the canteen and start the scan, the app reads the supported canteen card over NFC. It keeps only the last balance and the time of the reading, encrypted on the device. It does not collect the card identifier, keep the raw response or transmit the data.

## Central university access

You can save your university email address, username and password in this device’s secure credential store. The app saves the credentials after you confirm and sign in successfully to at least one service. Email uses the email address. Moodle and Grades use the username. Each service signs in directly to its university system. Nextcloud uses browser sign-in. The Campus backend, Strapi and worker receive no credentials. Complete deletion disconnects the services before removing the central credentials.

## Student email

When you use the student email feature, your device connects directly to the Hochschule Anhalt mail server (mail.hs-anhalt.de) over a TLS-protected connection. The app uses IMAP and SMTP and, solely for recipient suggestions, Exchange `ResolveNames`; your search term is sent directly to the university's Exchange directory. The Campus API, Strapi and worker are not involved and receive neither your credentials, email nor directory search terms. The service-specific email address and password are stored only in your device's secure keystore. For offline use, the app stores email headers, message contents, involved addresses and, if enabled, attachments in an encrypted cache on this device. Deleting an individual message moves or removes it on the university server. You may optionally enable Exchange appointments. The app then reads subject, start, end, all-day and cancellation status, and location from your default calendar directly from the same mail server and merges them with the other calendar sources only in memory; message bodies and attendee lists are not requested for this purpose. Exchange appointments never enter home-screen widgets or scheduled notifications. Only a calendar export you deliberately start may pass the currently loaded appointments to a destination you choose. After a successful “Delete email connection and local data”, the service-specific credentials, local cache and its encryption key are removed; an optional central university access is retained. Your email and appointments on the university server remain unchanged.

## Grades

When you use grades, the app connects directly and securely to the Hochschule Anhalt exam portal identified for your account: HIS-QIS at service.ssc.hs-anhalt.de or HISinOne at sscportal.ssc.hs-anhalt.de. There is no intermediary server: neither the Campus backend nor Hostinger receives your credentials or grades. The service-specific username, password and portal choice are stored only in your device's secure keystore; grades are cached locally and encrypted with a key held on the device. An automatic fetch occurs at most once every 24 hours, plus manually at your request. “Delete grades connection and local grades” removes the service-specific credentials, portal choice, grades and encryption key; an optional central university access is retained. Hochschule Anhalt is responsible for processing on the exam portals.

On HISinOne, the grade overview itself additionally offers up to three fixed certificate buttons (such as a transcript of passed modules and an overview of outstanding ones). Generating one sends the same overview page's own form directly to `sscportal.ssc.hs-anhalt.de` and fetches the result over a two-step, narrowly scoped path: first `/qisserver/rds?state=docdownload` on the portal itself, which then redirects to the separate address `untrust-sscportal.ssc.hs-anhalt.de` with the same path. The document stays in memory only and is opened in the app or handed to your operating system's share action, never archived permanently on the device.

## Moodle

When you connect Moodle, the app communicates directly and securely with moodle.hs-anhalt.de. The Moodle sign-in does not store your password in the Moodle account; after your explicit confirmation, the same password may optionally be stored separately in the central university access. The session token issued by Moodle, your Moodle user ID, courses, materials, assignments, announcements and deadlines are stored securely or encrypted on your device. The Campus backend and Hostinger do not receive this data. “Delete Moodle connection and local data” deletes the token, user ID, cache and associated local synchronisation data; an optional central university access is retained. Hochschule Anhalt is responsible for processing on Moodle.

## Nextcloud

When you connect Nextcloud, the app starts the official Login Flow v2 for `cloud.hs-anhalt.de` in the system browser. Your university password is entered only there and is not received by Campus Köthen. Nextcloud issues the app with a revocable app password; it, the login name and user ID remain exclusively in the device-bound secure keystore. The app reads folders and files you select directly over encrypted WebDAV below your own user root. After your deliberate action, it can upload a local file there without silently overwriting an existing file with the same name, or permanently delete a selected file or folder after confirmation; deleting a folder also deletes its contents. After a separate warning, the app can ask Nextcloud to create a public, read-only link. Anyone with that link can read the selected resource without signing in. The link remains active on the server until you revoke it in Nextcloud; the app neither stores nor logs it and passes it immediately to the operating system's share sheet. Folder listings, file metadata, downloaded files and share links are not cached permanently and are held only temporarily in memory. A downloaded file is passed to the operating system only after an explicit share/save action. When disconnecting, the app attempts to revoke the app password in Nextcloud and removes the local credential even if the server fails. The Campus backend, Strapi and Hostinger do not receive these data. Hochschule Anhalt is responsible for server-side processing in Nextcloud.

## Chats (Nextcloud Talk)

When you connect the chats to Nextcloud Talk, the app starts the official Login Flow v2 for `cloud.hs-anhalt.de` in the system browser. Your university password is entered only there and is not received by Campus Köthen. Nextcloud issues a separate, revocable app password for this, independent of the file access; it and the login name are stored only in the device-bound secure key store. The app loads conversations, messages, members and the group directory directly and securely from Nextcloud Talk and sends only what you trigger yourself: messages (silently, without notifying the others, if you choose), reactions, reminders about single messages, which Talk stores with your account and delivers at the chosen time, polls and votes in polls, joins, direct chats with people you choose in the person search, groups with their description, default permissions and group picture, and photos, videos, voice messages and files you select or record and send with the send arrow, which are stored in your Nextcloud folder “Talk” for this. You choose photos with the system photo picker, which gives the app only the photos and videos chosen, or take them with the camera. If a photo records where it was taken, the app removes the location on your device before sending, unless you choose “Send with location”; if it cannot be removed, the photo is not sent. Other metadata of the photo is sent along. The microphone is on only while you record a voice message. The recording stays in a temporary folder of the app until you send or discard it and is deleted afterwards. The app uses the camera and microphone only after you allow them in the operating system. The app recognises room codes in messages only on your device, to link them to the campus map. Conversation lists, recently loaded messages and your sections of the chat list are cached encrypted on your device. The sections are Nextcloud Talk tags: Talk stores their names and which chats are in them with your account on `cloud.hs-anhalt.de`, so you also see them in Talk in the browser. Sections that earlier versions kept only on the device are moved there once and then deleted from the device. You choose a group picture with the system photo picker; the app receives only the chosen photo, crops it and sends it to Talk without metadata such as the location it was taken. Loaded group and profile pictures, and voice messages in the chat, stay in memory only. Photos in the chat are also cached encrypted on your device so they are not loaded again each time; the app removes those not shown for the longest time automatically. If Nextcloud's status feature is enabled on `cloud.hs-anhalt.de`, you can set your own status in the app: your availability and a short message with an emoji that can disappear after a time you choose. Nextcloud stores it with your account; it applies to your whole Nextcloud account and is visible to other people there. In direct chats the app shows the other person's status. The app keeps statuses in memory only. Colour, spacing and background of the chats are stored only on your device; your own background picture stays in the app's storage on your device and is neither uploaded nor shared. Locations, categories, the group rules and the marking of recommended or hidden groups are loaded via the Campus API without sending personal data or Talk content. The Campus backend, Strapi and Hostinger receive no messages, memberships or credentials. You report a group deliberately through the feedback feature; the group name and join link are prefilled there and you can change the text before sending. The app does not offer calls or video conferences. When you disconnect, the app tries to revoke the app password at Nextcloud and deletes the local data of the Talk connection and the local authorisation even if the server cannot be reached. Hochschule Anhalt is responsible for server-side processing in Nextcloud Talk.

## Funding applications and feedback

When you submit a funding application or feedback, the app sends the information directly and securely to the student body's application portal at https://antrag.sturahsa.de. Funding applications include in particular the location, title, applicant's name, application document, a copy of the student ID and optional attachments; feedback includes the selected area, the text and—only if supplied—the name. The Campus API is not involved in this transfer and does not receive this data. Drafts, attachments, idempotency data and secret status and document links are encrypted on the device. Local draft attachments are removed after a successful submission; submitted cases remain locally until you delete them. The portal's privacy information governs the processing, server-side retention and deletion of submitted data. The student body is responsible for that processing.

## Contact cards

Your own cards, contacts you choose to save and saved picture copies are encrypted on your device. The camera reads QR codes on the device. The QR code contains the selected contact details directly. For the profile picture, it contains only the share link. Recipients can read and pass them on. An optionally shared Talk user ID is unverified contact information. The recipient sends it directly to the university’s Nextcloud only by choosing to open the chat. A selected profile picture initially stays on the device. After confirmation, the app uploads a reduced copy without camera metadata to your own Nextcloud Files account and creates a public read-only link with a server-side expiry date three calendar days later. Anyone with the link can download the picture until expiry or revocation. The app fetches it directly from cloud.hs-anhalt.de only when tapped. A saved picture copy stays available offline until the card is deleted. The app keeps the minimum information for revocation and cleanup encrypted and tied to the account, and attempts to remove expired or failed share copies when the app starts. The file may remain in the Nextcloud trash. Campus API, Strapi, telemetry and app logs receive no contact details, pictures or share links. Categories and save times for saved cards stay encrypted on your device. Tapping the email address prefills it in a local draft in the mail client. Webex links only open when you tap them.

## Notifications

Notifications are scheduled on your device. If enabled, local reminders may use events, your timetable, Moodle deadlines, canteen menus and your favourites. The “New email” category also allows direct IMAP checks in the background at times set by the operating system. The alert contains no sender, subject, message content or message identifier and opens the inbox. The “Group chats” category stays off even after notifications are enabled until you switch it on. The app then asks Nextcloud Talk directly in the background for new notifications; the operating system decides when, and no push service is used. The alert shows the subject and text of the Talk notification, or only a generic text for conversations marked as sensitive or unknown. You can turn off the category or all notifications under More → Settings → Notifications.

## Direct services and external links

For student email, grades, Moodle, Nextcloud and chats, the app only establishes the direct connection to Hochschule Anhalt systems; Hochschule Anhalt is responsible for server-side processing there. External websites, telephone links or email links are passed to the operating system only after you select them. The respective provider's information applies to its processing. The app contains no analytics, advertising or crash-reporting SDKs. Apple and Google may process data on their own responsibility when you download the app or use their app stores.

## Whether data is required

No registration is required for public content. Technical connection data is unavoidable for an online request. You provide credentials and other information for email, grades, Moodle, Nextcloud, chats, funding applications or feedback voluntarily; without it, the selected feature cannot be used or can be used only to a limited extent. There is no automated decision-making or profiling.

## Your rights

Where a controller processes personal data, you have, subject to the GDPR's conditions, rights including access, rectification, erasure, restriction of processing, data portability and objection. Send requests about the app to erik@leviora.studio and requests about the Campus backend, editorial content or application portal to stura@hs-anhalt.de. Under Article 77 GDPR, you may also lodge a complaint with a supervisory authority, in particular the Saxony-Anhalt Commissioner for Data Protection, Otto-von-Guericke-Straße 34a, 39104 Magdeburg, Germany, email: poststelle@lfd.sachsen-anhalt.de.

## Changes to this policy

This policy will be updated if features, recipients or legal requirements change. The version displayed in the app applies to the processing described there.

## Independence notice

Campus Köthen is not an official Hochschule Anhalt app. The app is distributed through app stores by Erik Engler. The Campus backend and editorial content are operated by the legally independent student body of Hochschule Anhalt. Hochschule Anhalt itself neither develops nor operates the app.
