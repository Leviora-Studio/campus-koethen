# Campi Anhalt

Campi Anhalt — an independent, unofficial campus app.

## Branding

The binding brand assets come from the Campi Anhalt developer kit
(`campi-anhalt-assets/`). They are copied unchanged:

| Kit file                                                    | Destination in `apps/mobile`                                   |
| ----------------------------------------------------------- | -------------------------------------------------------------- |
| `01-master/campi-anhalt-icon-1024-squircle.png`             | `assets/branding/campi-anhalt-icon.png` (`BrandMark`)          |
| `02-banners/zweizeilig/campi-anhalt-banner-2zeilig-hell-akzent.png` | `assets/branding/campi-anhalt-logo.png` (`BrandWordmark`) |
| `03-ios/AppIcon.appiconset/` (1024 px, Dark, Tinted)        | `ios/Runner/Assets.xcassets/AppIcon.appiconset/`               |
| `04-android/res/mipmap-*/`, `mipmap-anydpi-v26/`            | `android/app/src/main/res/` (same folders)                     |
| `04-android/res/drawable/ic_launcher_monochrome.xml`        | `android/app/src/main/res/drawable/` (Android 13 themed icon)  |
| `05-web-pwa/icon-192.png`, `icon-512.png`, `icon-512-maskable.png`, `apple-touch-icon.png` | `web/icons/` (`Icon-192.png`, `Icon-512.png`, `Icon-maskable-512.png`, `apple-touch-icon.png`) |

The kit's icon tile colour `#97114A` is `ic_launcher_background` in
`android/app/src/main/res/values*/brand_colors.xml`. `web/icons/Icon-maskable-192.png`
and `web/favicon.png` (64 px) are scaled from the kit files with `sips`. The
launch logos for iOS and for Android before 12 are rendered from
`assets/branding/campi-anhalt-icon.png` with:

```sh
swift tool/generate_brand_assets.swift
```

The kit's status-bar icon `ic_stat_campi.xml` is deliberately not used: its
overlapping shapes merge at 24 dp. Notifications keep the bell
`drawable/ic_notification.xml` (`docs/notifications.md`).

The visible product name is always `Campi Anhalt`; `campus_koethen` remains only
the internal Dart package name, and the store identifiers stay unchanged
(`AGENTS.md`).

## Campus API configuration

`API_BASE_URL` must be one exact origin: credentials, paths, query strings and fragments are
rejected. Every loopback origin, including local plaintext development, also needs an explicit
opt-in:

```sh
flutter run \
  --dart-define=API_BASE_URL=http://localhost:3000 \
  --dart-define=ALLOW_LOCAL_API=true
```

Without `API_BASE_URL`, debug builds show a visible configuration warning. Android and iOS
release/profile builds fail before compilation unless the value is an HTTPS origin. Use the real
deployment origin for every distributable build; `ALLOW_LOCAL_API` never weakens this release
gate.

## Android release signing

Android release artefacts are never signed with Flutter's public debug key. Inject all four
values through the local environment or the CI secret store before building a distributable
release:

- `CAMPUS_ANDROID_KEYSTORE_PATH`: path to the private keystore
- `CAMPUS_ANDROID_KEYSTORE_PASSWORD`: keystore password
- `CAMPUS_ANDROID_KEY_ALIAS`: release-key alias
- `CAMPUS_ANDROID_KEY_PASSWORD`: release-key password

Then build with:

```sh
flutter build appbundle --release \
  --dart-define=API_BASE_URL=https://<real-campus-api-origin>
```

A partial signing configuration fails during Gradle configuration. With none of the signing
variables set, Gradle leaves the release artefact unsigned; this is suitable for local compilation
checks only and cannot be published as the official app. Never commit the keystore or its
credentials.
