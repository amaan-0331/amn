# AMN

A personal toolbox app. Flutter for the app and its tools; the home-screen
widgets are native Android (Jetpack Glance) in their own package.

```
lib/                      Flutter app shell and in-app tools
  diary/                  Diary: Today, Write, Browse, entries, settings and backup
    lines/                Lines: layout, animated painter, People and connection sheets
packages/amn_widgets/     Home-screen widgets (Flutter plugin)
  lib/                    Edit pages, live preview, amn/widgets bridge
  android/…/widgets/
    core/                 Pure Kotlin: conditions, summary rules, palettes, offsets
    data/                 Settings, storage, Open-Meteo client, refresh and clock scheduling
    glance/               Weather and clock widgets
    config/               Edit-page activity and preview platform view
```

Kotlin computes, Flutter displays: everything a widget needs runs natively, so
refreshes work while the app is closed. Flutter owns every screen.

## Run

```
flutter run
cd android && ./gradlew :amn_widgets:testDebugUnitTest   # widget logic tests
flutter test && (cd packages/amn_widgets && flutter test)
```

Android only for now (minSdk 34). For "Current location" weather, allow location
**all the time**: widget refreshes run in the background. On Samsung, also add AMN to
Settings → Battery → Background usage limits → Never sleeping apps, so refreshes aren't delayed.

Design spec: `docs/design/widgets-spec.html`.

## Diary

A private diary, opened from the **Diary** card on AMN's home screen. It has three tabs:

- **Diary**: write about today, or place an old memory as roughly as you remember it (a day,
  a month, a year or "around").
- **Lines**: your life and your people as animated lines. Partners twine together, children
  branch off their parents, and tagged memories light up on each person's line.
- **Browse**: search, a calendar, and filters by person, place, photos and feeling.

**Write in diary**: the pencil widget (1×1), or "Write in diary" when you hold AMN's icon, opens a
card over the home screen with the keyboard up: write, add photos, people, a feeling or a place,
and Save (or Back, or a tap outside) puts it in the diary without opening AMN.
`QuickNoteActivity` runs the Dart entry point `quickNote` (`lib/diary/quick_note.dart`) in its
own engine, so it never holds the diary in memory alongside the app. The note is written to
`diary/inbox/<id>.json`; if AMN has the diary open it takes the note in at once (`amn/diary`),
otherwise the card does, and asks for a backup. Anything left in the inbox is taken in the next
time the diary opens.

Everything is stored on the phone in the app's private storage (`diary/diary.json`, plus a
`photos/` folder). **Settings → Back up to Google Drive** works like WhatsApp's backup: pick a
Google account once, and AMN keeps a copy in that account's Drive, in the hidden app folder
only AMN can see (`drive.appdata` scope). `DriveBackup.kt` does the work through WorkManager,
so it runs with the app closed: after you write (the default), daily, weekly or monthly, on
Wi-Fi unless mobile data is allowed. Each photo is uploaded once; after that a backup sends the
new `diary.json`. Signing in on a new phone finds the backup and offers to restore it.

There's also a copy on the phone, on unless turned off (`LocalBackup.kt`): one zip in
`Documents/AMN`, saved a little after you write. AMN adds it through MediaStore, which needs no
permission, and files added that way stay when AMN is uninstalled. After a reinstall the file
belongs to no app, so **Restore from this phone** opens the file picker at `Documents/AMN`; the
file restored there is the one kept up to date from then on.

Google sign-in needs an Android OAuth client in Google Cloud for `dev.amaan.amn`, one for each
signing key's SHA-1 (the release key, and the debug key for local builds), with the Drive API
turned on.

The diary text (not the photos) is also part of Android's own Google backup.

## Prayer times

UAE prayer times from Awqaf's official timetable (41 timetable zones, 319 areas). Like
the widgets' data, Kotlin owns it so home-screen widgets can use it with the app closed:

- the bundled table is an Android asset of amn_widgets
  (`packages/amn_widgets/android/src/main/assets/prayer/uae.json`);
- `PrayerStore` (`data/PrayerData.kt`) keeps the chosen area and the zones from the last
  refresh, and `Awqaf` fetches them; `core/PrayerTimes.kt` works out a day's times and
  the next prayer;
- the app's prayer page reads and writes all of it through the amn/widgets channel
  (`PrayerBridge`), and does its own chart maths in `lib/prayer/`.

Awqaf's table is the same every year, so the bundle doesn't go stale; Refresh fetches it
again to pick up any revision. If Awqaf changes its access key or response format, Refresh
says so and the current table stays in use; update `tool/prayer/fetch.py` and `Awqaf` in
`data/PrayerData.kt`, then rebuild:

```
python3 tool/prayer/fetch.py
```

## Release

GitHub Actions builds and publishes releases (`.github/workflows/release.yml`):

1. Bump `version` in `pubspec.yaml` and write the notes in `docs/releases/<version>.md`.
2. Push a tag: `git tag v0.4.0 && git push origin v0.4.0`.

The workflow runs the analyzer and tests, builds the APK, and signs it with AMN's key from
the `AMN_KEYSTORE_BASE64` secret. It then publishes `amn-<version>.apk` with the notes. It stops if the APK
isn't signed with the key the phone already trusts, because Android would refuse to install it over AMN.
Run the workflow by hand (Actions → Release → Run workflow) for a test build attached to the run.

A plain `flutter build apk --release` signs with the machine's debug key instead, unless
`AMN_KEYSTORE` points to the release keystore.

## Updates

AMN updates itself, without the Play Store, with [self_updater](https://github.com/amaan-0331/self_updater)
(set up in `lib/update/updater.dart`; the update sheet is AMN's own).
When AMN starts, it checks GitHub Releases and Shorebird, and asks before updating:

- **New versions** (a newer `amn-<version>.apk` on GitHub Releases). AMN shows the notes of every
  version and patch since the installed one, and asks. **Update** downloads the APK with progress and installs it over AMN. The first time,
  Android asks to allow installs from AMN and to confirm. After that AMN is its own installer, so
  updates install without a prompt (`UPDATE_PACKAGES_WITHOUT_USER_ACTION`). The APK must be signed
  with AMN's key; the updater checks this before installing. Android stops AMN to replace it, and
  AMN opens again. If Android blocks that, an "AMN updated to <version> · Tap to open"
  notification appears instead.
- **Patches.** Dart-only changes ship as [Shorebird](https://shorebird.dev) patches: add a
  `## Patch <n>` section to `docs/releases/<version>-patches.md` (newest at the top), push it with
  the change to `main`, then run the **Patch** workflow (`.github/workflows/patch.yml`). AMN shows
  the notes of the patches it doesn't have yet, asks, downloads the patch, and restarts to use it. Shorebird's own background download is off
  (`auto_update: false` in `shorebird.yaml`). Patches can't change Kotlin, the manifest, plugins
  or assets: those need a new version.

Shorebird patches carry no notes, so they live on GitHub too: `tool/release_notes.sh` builds each
release's notes from `docs/releases/<version>.md` and `<version>-patches.md`, and both workflows
publish it. The Patch workflow stops before building if the next patch number has no notes, and
it says which number that is.

A new version wins over a patch. Both open the update sheet (`lib/update/update_flow.dart`).
**Later** closes it; while an update is waiting, a button across from the AMN title on Home opens
it again.

One-time setup for patches:

```
curl --proto '=https' --tlsv1.2 https://raw.githubusercontent.com/shorebirdtech/install/main/install.sh -sSf | bash
shorebird login
shorebird init            # adds shorebird.yaml; commit it
```

For CI, create a service account key: [Shorebird console](https://console.shorebird.dev) → your
organization's **Settings → Service accounts → Create service account** (keep the Developer role),
then **API keys → Create key** with a 1-year expiry. Save it as the `SHOREBIRD_TOKEN` secret, and make
a new key before it expires.

The workflows build with Flutter 3.50.2. A local `shorebird release` should pass
`--flutter-version=3.50.2` too, or Shorebird uses its own newest Flutter.

With `shorebird.yaml` committed, the release workflow builds Shorebird releases. Only APKs from
those releases accept patches, so install one Shorebird release first.

## Widget lab

AMN's home screen has a **Widget lab** button (debug and release builds). It renders every widget size through the
real preview (inflated like a launcher does), with overrides for condition, hour, dark mode,
units, 12/24h, seconds and clock city. Open it in any state from the command line:

```
adb shell am start -n dev.amaan.amn/.MainActivity --es route "'/widget/lab?cond=rain&hour=21&dark=1&kind=weather'"
```

Query keys: `grid` (`oneui` renders at the sizes One UI reports and shrinks them by 0.83, like a Galaxy home screen), `cond` (clear, partly, cloudy, rain, storm, snow, fog), `hour` (0–23), `dark` (0/1),
`f` (1 for °F), `h24` (0/1), `secs` (0/1), `city` (Asia/Tokyo, America/New_York, Europe/London,
Asia/Dubai), `kind` (weather, clock, both), `cw` (0 hides the clock's weather), `rf` (idle, busy, done, offline: the refresh button's state), `engine` (0 hides the summary panel). Grab the screen with `adb exec-out screencap -p > lab.png`.

## Credits

- Weather icons: [Fluent Emoji](https://github.com/microsoft/fluentui-emoji) © Microsoft, MIT License
  (see `packages/amn_widgets/third_party/fluent-emoji/LICENSE`). Night partly-cloudy and fog are
  composites of those images.
- Prayer times: [General Authority of Islamic Affairs, Endowments and Zakat](https://www.awqaf.gov.ae/prayer-times) (Awqaf), official UAE timetable.
- Weather data and city search: [Open-Meteo](https://open-meteo.com), CC BY 4.0.
- Diary type: [Literata](https://github.com/googlefonts/literata) and [Inter](https://github.com/rsms/inter),
  SIL Open Font License 1.1 (see `third_party/literata/OFL.txt` and `third_party/inter/OFL.txt`).
- Numerals: [Barlow Condensed](https://github.com/jpt/barlow), SIL Open Font License 1.1
  (see `packages/amn_widgets/third_party/barlow-condensed/OFL.txt`).
