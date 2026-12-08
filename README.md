# جرعتي | Dose

A complete, offline Android medication reminder and tracker. Flutter/Dart for the UI, Kotlin for
scheduling, notifications, widgets and storage. No accounts, ads or analytics. The only network use is the
self-updater, which reads this repository's GitHub releases.

> Dose tracks the schedule you enter. It gives no medical advice. Follow the instructions given by
> your doctor or pharmacist.

## Features

- **Profiles**: track medications for family members (you, a child, a partner) on one phone. Each
  medication belongs to a profile chosen when you add it. Meds shows everyone's medications together,
  each tagged with its owner, with an optional filter; History and Archive show **one profile at a
  time**, never combined. Notifications and widgets name the owner when there is more than one
  profile. Settings manages profiles (name, colour, delete). Everything stays on this device.
- **Meds**: an activity ring for today's doses, a hero card for the next dose (large live `HH:MM:SS`
  countdown, Taken button), the other running medications as a list you can **swipe to log**, and a
  plain **+** button.
- **Add / Edit / Details / History / Archive / Settings**, Arabic and English with full RTL,
  light/dark/system themes, Arabic-Indic digits in Arabic, text scaling, TalkBack labels.
- **Elapsed-interval schedule**: next due = latest actual dose + interval. See [Scheduling rules](#scheduling-rules).
- **Alarm** or **Schedule-only** reminders per medication, with a selectable **alarm tone**: an
  app-wide tone and an optional tone per profile, chosen in Android's own picker (with preview).
  Android fixes a channel's sound when it is created, so each custom tone gets its own notification
  channel and unused ones are removed; a change applies to the next reminder. exact alarms with permission handling;
  notification actions (Taken, Snooze); default snooze 10 minutes.
- **Home-screen widgets** (Material 3 Expressive, wallpaper colours on Android 12+): 2x2 next dose, 4x2 with a today-progress ring and Taken, 4x3 list with a Taken button per dose.
- **Self-update from GitHub Releases**: automatic check (at most every 6 hours, on start and resume),
  background download on unmetered networks, then a prompt to install. See [Updates](#updates).
- **Backup**: versioned JSON export/import through the system file picker; the whole file is
  validated first and the restore is one database transaction.

## Screenshots

Host renders of the real widget tree with the fallback colour scheme (no wallpaper colours), not
captures from a phone. Regenerate with `DOSE_SCREENSHOTS=1 flutter test test/screenshots_en_test.dart test/screenshots_ar_test.dart`.

| Meds | Dark | Details | Arabic |
| --- | --- | --- | --- |
| ![](docs/screenshots/en_medications_light.png) | ![](docs/screenshots/en_medications_dark.png) | ![](docs/screenshots/en_details_light.png) | ![](docs/screenshots/ar_medications_light.png) |

## Design

Built on Material 3 Expressive with `material_ui` from the start, inspired by Google Health:

- **Dynamic color** from the wallpaper (`dynamic_color`, Android 12+); a teal seed with the expressive
  scheme variant is the fallback.
- **Google Sans Flex** for Latin text and digits, **Noto Sans Arabic** for Arabic (both OFL, bundled).
- **Expressive shapes**: each medication gets a morphing `MaterialShapes` badge (cookie, soft burst,
  flower, pill, clover, sunny); the hero badge morphs when the dose is overdue.
- Apple-inspired touches (no blur or glass): activity ring, inset grouped lists with hairline
  separators and chevrons, swipe actions, an iOS-style tab bar (outlined icons, tinted selection, no pill),
  the add/edit form as a bottom sheet, an iOS page slide (`cupertino_ui` is used only for that transition),
  and a light haptic on Taken. Large numerals use the 400 weight because only static weights are bundled.
- Large collapsing app bars, filter chips, segmented buttons.
- No blur, glass or shaders: only the visible tab is built and the schedule preview is debounced.
  None of this has been profiled on a device.

## Updates

On start and when the app returns to the foreground (at most every 6 hours) Dose asks
`api.github.com/repos/AMWolfstein/Dose/releases/latest`. If the release is newer than the installed
version it downloads the APK for the device's ABI, in the background, unless the connection is
metered (then it only tells you). It then asks whether to install. Settings → App updates has the
switch, a manual check, and a shortcut to the "Install unknown apps" permission.

Safety checks before anything is installed: the download URL must be under this repository's
`releases/download/` path; the file must be a Dose APK with a higher version code; and it must be
signed with the same key as the installed app. Android itself always shows its own install
confirmation; apps cannot update silently.

### Publishing a release

1. Bump `version:` in `pubspec.yaml` (for example `1.2.0+3`), commit and push.
2. Push the tag: `git tag v1.2.0 && git push origin v1.2.0`.
3. `.github/workflows/release.yml` builds, tests and publishes the per-ABI APKs
   (`app-arm64-v8a-release.apk`, ...) as a GitHub Release. Asset names must contain the ABI name.

Every release **must be signed with the same release key** or devices will refuse the update. Keep the
keystore safe and add `KEYSTORE_BASE64` (`base64 -w0 dose-release.jks`) and `KEYSTORE_PASSWORD` as
repository secrets. For local builds put `storeFile`, `storePassword`, `keyAlias`, `keyPassword`
in `android/key.properties` (git-ignored).

## Scheduling rules

- Only actual doses move the schedule. A planned first dose is used until the first actual dose and
  never creates a taken record.
- A dose logged with an older timestamp than the latest dose does not move the due time backwards.
- Future "taken" timestamps are rejected. Duplicate taps within 60 seconds are ignored.
  Logging more than half an interval early asks for confirmation.
- An overdue dose is never advanced automatically; it stays overdue until you log it.
- Snooze changes only when the reminder is delivered, not the due time.
- Finite treatments store an explicit end timestamp; "completed" is derived from it.
- All timestamps are UTC milliseconds; local time is applied when rendering. The app reconciles alarms
  and widgets on start, resume, boot, app update, and time/time-zone changes.

## Architecture

```
lib/                       Flutter UI (Riverpod)
  core/    models, backend interface + MethodChannel client, validation, formatting, providers
  l10n/    en/ar string tables, plural rules
  ui/      theme, expressive shapes, shared widgets, dialogs
  app/     app root, tab shell
  features/{medications,history,archive,settings}
android/app/src/main/kotlin/com/dose/medication/
  domain/  Model, Schedule (pure rules), DoseService (transactions), BackupCodec, Json
  data/    SqliteDoseStore (single source of truth)
  runtime/ ReminderScheduler (AlarmManager), Notifier, DoseRuntime
  reminders/ receivers for alarm, notification actions, boot/update/clock changes
  widget/  AppWidgetProviders
  bridge/  NativeBridge (MethodChannel com.amwolfstein.dose/native)
```

The native `DoseService` over SQLite is the only place data changes. The UI sends commands and
renders the latest `Snapshot`; notification and widget actions call the same service, with
idempotency keys and expected-due-time checks so a stale tap cannot double-log. All native domain
work runs on one serialized thread; receivers use `goAsync`.

### Permissions

| Permission | Why | If denied |
| --- | --- | --- |
| `POST_NOTIFICATIONS` (13+) | Show reminders | Settings shows a prompt to enable it |
| `SCHEDULE_EXACT_ALARM` (12+) | On-time reminders | Falls back to inexact alarms; Settings explains and opens the system page |
| `INTERNET` | Check and download updates from this repository's GitHub releases | No update checks; reminders are unaffected |
| `REQUEST_INSTALL_PACKAGES` | Let the app hand its own update to the system installer | Settings shows "Allow installing updates" and opens the system page; downloads still work |
| `RECEIVE_BOOT_COMPLETED` | Re-arm alarms after restart | Reminders resume when the app is next opened |

### Known Android limitations

- After a reboot the device is locked and credential-encrypted storage is unavailable, so reminders
  resume after the first unlock.
- Aggressive vendor battery managers can delay or kill alarms; Settings → Reliability points to the
  relevant system settings.
- The alarm sound uses the notification channel (no foreground service), so it follows the channel's
  sound/Do-Not-Disturb configuration.

## Backup format

`dose-backup`, `schemaVersion` 2, UTF-8 JSON: `exportedAt`, `settings`, `profiles[]` (with an optional `tone`), `medications[]`
(each with a `profileId`), `doses[]` (full field list in `BackupCodec.kt`). Version 1 files (no profiles) are still read; their medications go to the default profile. Import
refuses wrong formats, newer versions,
invalid fields, duplicate ids, doses that reference missing medications, doses dated after the export,
and oversized files. Nothing is written unless the whole file is valid.

## Build

Requirements: Flutter 3.50 (Dart 3.14), JDK 17+, Android SDK 36 with build-tools.

```sh
flutter pub get
flutter analyze
flutter test                              # Dart unit + widget tests
(cd android && ./gradlew :app:testDebugUnitTest)   # Kotlin domain tests
flutter build apk --release
```

The release build is signed with the key from `android/key.properties` (or `DOSE_*` environment
variables in CI), falling back to the debug key when none is configured. Debug-key builds cannot be
updated by release builds.

SDK targets: `minSdk 26`, `targetSdk`/`compileSdk` from Flutter's defaults (see `android/app/build.gradle.kts`).

## Tests

- Profiles: Kotlin tests for creation, moving, deletion cascade and backup v1/v2; widget tests for
  owner tags, the Meds filter, per-profile History/Archive, choosing a profile in the form and adding
  one in Settings.
- `test/updater_test.dart`: version comparison and the update flow (throttle, metered, errors,
  permission) with a fake backend.
- Swipe-to-log, the tab bar and large-text layouts are covered in `test/app_test.dart`.
- `test/validation_test.dart`, `format_test.dart`, `strings_test.dart`: input rules, formatting and
  plurals, and that every string key exists in both languages.
- `test/app_test.dart`: widget tests with an in-memory backend: empty/overdue/planned states, live
  countdown, Taken and early-dose confirmation, tab navigation, dark
  theme, Arabic RTL, large text.
- `android/app/src/test/.../domain`: 59 JVM tests for the schedule rules (15), `DoseService`
  transactions and profiles (28) and the backup codec (16).
- `test/screenshots_*_test.dart`: opt-in screenshot generators (skipped unless `DOSE_SCREENSHOTS=1`).

## Not verified here

This project was built and tested in a headless Linux container. These were **not** exercised and
need a physical device or emulator: the update download/installer flow against a real release, alarm delivery timing, Doze/App Standby behaviour, reboot
restore, notification actions on a locked screen, widget rendering on launchers, the system file
picker flow, dynamic colour on a real wallpaper and scrolling smoothness. Treat them as open items before release.
