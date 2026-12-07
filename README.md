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
- **Browse**: search, a calendar, and filters by person, place, photos and mood.

Everything is stored on the phone in the app's private storage (`diary/diary.json`, plus a
`photos/` folder). **Settings → Back up to Google Drive** opens the system file picker. Choose
Drive there, and AMN keeps that one zip file up to date: 30 seconds after a change, and when
you leave the app. **Restore from a backup** reads a zip like that back.

The diary text (not the photos) is also part of Android's own Google backup.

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
- Weather data and city search: [Open-Meteo](https://open-meteo.com), CC BY 4.0.
- Diary type: [Literata](https://github.com/googlefonts/literata) and [Inter](https://github.com/rsms/inter),
  SIL Open Font License 1.1 (see `third_party/literata/OFL.txt` and `third_party/inter/OFL.txt`).
- Numerals: [Barlow Condensed](https://github.com/jpt/barlow), SIL Open Font License 1.1
  (see `packages/amn_widgets/third_party/barlow-condensed/OFL.txt`).
