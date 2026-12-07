# Manual tests before the rollout to three locations

Date: 2026-12-07. Branch: `chore/rollout-roadmap`.

The automated gates cover what can run without real accounts and devices. The checks below
need a real university account, real devices or the production-like server, and were **not**
run. Use demo content and your own account only; never write real credentials into a ticket,
screenshot or log.

## 0. Server environment before deploying

- `UPLOAD_SIZE_LIMIT_BYTES` from `26214400` to `12582912` (12 MiB, what the media proxy
  serves).
- `POSTGRES_IMAGE` to the digest-pinned value from `infrastructure/vps/.env.example`.
- Optional: `PUBLIC_CALENDAR_REVOCATION_GRACE_HOURS` and `POST_ENGAGEMENT_CLEANUP_ENABLED` /
  `POST_ENGAGEMENT_CLEANUP_CRON`, if the defaults (24 h; nightly) do not fit.

## 1. Student mail on the real server

1. Sign in with IMAPS/SMTP. Open the inbox and switch quickly between three folders: the list
   that ends up on screen belongs to the folder selected last.
2. Send a message to yourself, including a recipient found through the Exchange name search.
3. Leave the inbox open and send yourself a message from another client: it arrives through
   IDLE without a manual refresh.
4. Change the password on the university side, keep the old one in the app, open the calendar
   and the composer: the account records **one** failed login, not several (the app waits
   15 minutes before trying a refused password again). Enter the new password: everything
   works at once.

## 2. Exchange calendar

1. Opt in to the Exchange calendar. Appointments appear in the calendar, **not** in the home
   widget and not in scheduled notifications.
2. Remove the mailbox: the opt-in ends and the appointments disappear.

## 3. Update install over the store version

1. Install the current store build. Sign in to mail, Moodle, grades, Nextcloud files and
   Talk; save an event; keep at least one submitted request with its status link.
2. Install the new build over it (TestFlight or `adb install -r`), without uninstalling.
3. Every login, the Talk chats, the saved event and the request with its status link are
   still there (flutter_secure_storage 11, hive_ce 2.24). Do this on iOS **and** Android.

## 4. Home widget and links from outside

1. Add the calendar widget on iOS and Android and tap an entry: the app opens that entry.
2. Open any other `campus-koethen` link or universal link from Notes or Safari: no screen of
   the app opens except through the widget's calendar link (Android has deep links disabled).
3. Sign out of Moodle: its deadlines leave the widget at once.

## 5. CMS upload

1. Upload an image of about 10 MiB: accepted and served through the media proxy.
2. Upload one of about 13 MiB: refused with a readable message.

## 6. Moodle audio on iOS

Play an audio file from a Moodle course, then go to the home screen and to the app switcher:
playback stops and does not resume on its own when you return.

## 7. Nextcloud files on the real server

1. Delete an unchanged file and an unchanged folder: both are deleted (the folder after the
   recursive warning).
2. List a folder, change its content in the Nextcloud web interface, then delete it in the
   app: the app refuses with "changed in Nextcloud in the meantime" and reloads the list.
   The same for a file changed in between.
3. Open a very large folder: the listing either loads or fails cleanly, the app stays
   responsive.

## 8. Nextcloud Talk

1. With notifications opted in, receive a message while the app is in the background.
2. Sign out of Talk: delivered notifications disappear and no new ones arrive.

## 9. Requests (feedback and status)

Delete the local requests data while a status refresh is running, then restart the app: no
case and no status link comes back.

## 10. Rate limit on campus

React and vote quickly from several phones on the same campus Wi-Fi (one NAT address). Check
whether anyone gets `429`; the engagement bucket allows 10 requests per second with a burst
of 100 per address.

## 11. Device UI and screen reader

On one iPhone and one Android phone: VoiceOver and TalkBack through home, news, events,
calendar, mail, Moodle, grades, files, chats, requests and settings; the largest system font
size; light and dark mode. Every control is announced, reachable (48 dp) and readable, and no
state is shown by colour alone.
