# جرعتي | Dose

A complete, offline Android medication reminder and tracker. Flutter/Dart for the UI, Kotlin for
scheduling, notifications, widgets and storage. No accounts, ads, analytics or network access.

> Dose tracks the schedule you enter. It gives no medical advice. Follow the instructions given by
> your doctor or pharmacist.

## Features

- **Meds**: summary of today's doses, a hero card for the next dose (live `HH:MM:SS` countdown, Taken
  button), the other running medications sorted by due time, and a plain **+** floating button.
- **Add / Edit / Details / History / Archive / Settings**, Arabic and English with full RTL,
  light/dark/system themes, Arabic-Indic digits in Arabic, text scaling, TalkBack labels.
- **Elapsed-interval schedule**: next due = latest actual dose + interval. See [Scheduling rules](#scheduling-rules).
- **Alarm** or **Schedule-only** reminders per medication; exact alarms with permission handling;
  notification actions (Taken, Snooze); default snooze 10 minutes.
- **Home-screen widgets**: 2x2, 3x2 (with Taken), 4x2 (list).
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
- Large collapsing app bars, grouped rounded tile lists, filter chips, segmented buttons, tonal icon buttons.
- No blur, glass or shaders: only the visible tab is built and the schedule preview is debounced.
  None of this has been profiled on a device.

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
  bridge/  NativeBridge (MethodChannel com.dose.medication/native)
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
| `RECEIVE_BOOT_COMPLETED` | Re-arm alarms after restart | Reminders resume when the app is next opened |

### Known Android limitations

- After a reboot the device is locked and credential-encrypted storage is unavailable, so reminders
  resume after the first unlock.
- Aggressive vendor battery managers can delay or kill alarms; Settings → Reliability points to the
  relevant system settings.
- The alarm sound uses the notification channel (no foreground service), so it follows the channel's
  sound/Do-Not-Disturb configuration.

## Backup format

`dose-backup`, `schemaVersion` 1, UTF-8 JSON: `exportedAt`, `settings`, `medications[]`,
`doses[]` (full field list in `BackupCodec.kt`). Import refuses wrong formats, newer versions,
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

The release build is signed with the debug key so it installs for testing. Add your own signing
config in `android/app/build.gradle.kts` before distributing.

SDK targets: `minSdk 26`, `targetSdk`/`compileSdk` from Flutter's defaults (see `android/app/build.gradle.kts`).

## Tests

- `test/validation_test.dart`, `format_test.dart`, `strings_test.dart`: input rules, formatting and
  plurals, and that every string key exists in both languages.
- `test/app_test.dart`: widget tests with an in-memory backend: empty/overdue/planned states, live
  countdown, Taken and early-dose confirmation, tab navigation, dark
  theme, Arabic RTL, large text.
- `android/app/src/test/.../domain`: 49 JVM tests for the schedule rules (15), `DoseService`
  transactions (21) and the backup codec (13).
- `test/screenshots_*_test.dart`: opt-in screenshot generators (skipped unless `DOSE_SCREENSHOTS=1`).

## Not verified here

This project was built and tested in a headless Linux container. These were **not** exercised and
need a physical device or emulator: alarm delivery timing, Doze/App Standby behaviour, reboot
restore, notification actions on a locked screen, widget rendering on launchers, the system file
picker flow, dynamic colour on a real wallpaper and scrolling smoothness. Treat them as open items before release.
