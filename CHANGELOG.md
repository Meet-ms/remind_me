# Change Log

Record of what has been developed so far. Newest first. Update this file with each change.

## [Unreleased] – 2026-12-19 · App name "Remind Me"

### Changed
- The app is named "Remind Me" instead of "remind_me" under its icon, in notification headers and in system settings, on Android and iOS.

## [Unreleased] – 2026-12-19 · Run instructions in the README

### Changed
- `README.md` now has step-by-step instructions for running the app from VS Code on an Android phone, an Android emulator, an iPhone and the iOS Simulator.

## [Unreleased] – 2026-12-19 · Smaller monitoring notification

### Changed
- Android's background monitoring notification is now one silent line, such as "2 reminders active · using location", instead of "Watching your reminder triggers". It never shows reminder titles.

### Limits
- Android requires a notification while monitoring runs, so it can't be removed altogether.

## [Unreleased] – 2026-12-19 · App logo on notifications

### Fixed
- Android notifications showed a blank shape instead of the app logo. Reminders, alarms and the background monitoring notice now use the logo's bell; reminders also show the colour logo.

### Limits
- On Android 11 and older, the brief notice shown while a location event is processed comes from a plugin and can't be given the new icon.
- iOS already shows the app icon on every notification.

## [Unreleased] – 2026-12-19 · New look, Reminders and Alarms tabs, week calendar

### Added
- **Theme** in light and dark (`lib/ui/theme/app_theme.dart`): gradient background, round buttons, pastel folder cards coloured by first trigger, and the bundled Urbanist font (SIL Open Font License).
- **Reminders and Alarms tabs** with active counts, and a "Create" bar with a shortcut for each trigger type.
- **Week calendar** behind the tabs. The week strip is always visible; pull the tabs down (or tap a day) to list the week by day, opening at today. Swipe or use the arrows to change week.
- **History** of what went off, kept on the device for up to 6 months (500 entries), with "Clear history" in Settings.

### Changed
- All screens use the new style. The floating "New reminder" button is replaced by the Create bar.

### Limits
- Only time triggers can be listed ahead. Location, Wi-Fi and battery ones show only after they go off.
- History starts with this version.
- On iOS, time-only deliveries are worked out from what was scheduled, the next time the app runs. They are listed even if notifications were blocked.

## [Unreleased] – 2026-12-19 · One notification sound and one alarm sound, in Settings

### Added
- **Settings page** (`lib/ui/settings_page.dart`), opened from the gear icon on the home screen, with "Notification sound" and "Alarm sound" (`lib/services/sound_settings_store.dart`).
- **Choosing a sound on iOS.** Your own WAV, AIFF or CAF file, under 30 seconds. Alarm reminders, shown as notifications on iOS, use the alarm sound.

### Changed
- Sounds are no longer set per reminder. The picker is gone from the reminder editor and the sound name from reminder cards.
- A new sound applies to all reminders from the next delivery. Alarms already snoozed keep their sound.
- **Existing custom sounds:** the first one found among notification reminders becomes the notification sound, and likewise for alarms. Other per-reminder sounds are dropped.

### Limits
- iOS has no access to system ringtones.
- The iOS file check is Swift code in `AppDelegate.swift`, which has not been built or run (needs a Mac).

## [Unreleased] – 2026-12-19 · Agent rule: no system settings changes

### Changed
- `AGENTS.md` has a new rule: system settings on actual Android and iOS devices must never be modified, by the app or during development and testing. Emulators and simulators are exempt.

## [Unreleased] – 2026-12-19 · Working iOS triggers

iOS only. Android behaviour is unchanged.

| Trigger | iOS, app closed |
|---|---|
| Location | Region events (needs "Always" location) |
| Time only | Notification scheduled with iOS in advance |
| Wi-Fi, battery | Background refresh when iOS allows it, possibly hours apart |
| Mixed | Re-checked on region events, background refresh or opening the app |

### Fixed
- **Reminders could not be saved on iOS.** The notification plugin was set up for Android only and threw an error on iOS.
- **False "not connected to Wi-Fi" triggers on iOS.** A network name hidden by iOS counted as disconnected. It now counts as unknown, and reminders using it wait until it can be read.

### Added
- **Time reminders with the app closed** (`lib/services/ios_time_scheduler.dart`, `lib/engine/time_schedule.dart`). At most 60 notifications are pending at once (iOS allows 64). Reminders with several time triggers are topped up whenever the app runs.
- **Background refresh** (`lib/services/ios_refresh_service.dart`), requested only while a Wi-Fi, battery or mixed reminder is on. The Wi-Fi and battery editors say that checks can be late.
- Opening the app re-checks all triggers.
- The location access banner also appears for Wi-Fi reminders.
- **Project setup:** `fetch` background mode and task identifier in `Info.plist`, `Runner.entitlements` for reading the Wi-Fi name, and plugin set-up in `AppDelegate.swift`.
- Dependencies: `workmanager` and `flutter_timezone`. They are also bundled into the Android app, which does not use them.

### Limits
- Covered by unit tests only. Not yet built or run on iOS, which needs a Mac.
- Signing needs the "Access Wi-Fi Information" capability enabled for the app ID in the Apple developer account.
- Alarm-style reminders are shown as normal notifications, and only the default sound is available.

## [Unreleased] – 2026-12-13 · Known networks in the Wi-Fi trigger

### Added
- **Known networks list** in the Wi-Fi trigger editor. Tap a network to fill in the name; typing an SSID by hand still works, and leaving it empty still means any network. The list shows:
  - the network you are connected to now (marked "connected")
  - networks the app has seen you connected to (most recent first)
  - networks already used by your other Wi-Fi reminders
- **Forget a network:** the × on a remembered network removes it from the list. Names that belong to existing reminders can't be removed this way.
- **Remembered networks** (`lib/services/wifi_history_store.dart`, `lib/engine/wifi_networks.dart`). The app records the connected network when it opens or resumes, and whenever Wi-Fi is read. It keeps up to 30 and stores them only on the device.

### Limits
- Android 10+ and iOS do not let apps read the phone's saved-networks list, and iOS cannot list nearby networks, so the list can only contain networks the app has seen you connected to. A network appears after you have been connected to it with the app open or running a Wi-Fi reminder. Reading the network name still needs location permission on Android.
- Showing nearby networks from a Wi-Fi scan (Android only, would need the `wifi_scan` package) was considered and not added; you chose the remembered-networks option.

## [Unreleased] – 2026-12-13 · Delete from the home screen

### Added
- **Delete button** (trash icon) on every reminder and alarm card on the home screen. Until now, deleting only worked by swiping a card left, which was easy to miss.
- **Confirmation dialog** before deleting ("Delete reminder?" or "Delete alarm?", naming the item). It applies to both the button and the swipe, so an accidental swipe no longer deletes immediately (`confirmDeleteReminder` in `lib/ui/home_page.dart`).
- Deleting also stops any notification or ringing alarm for that reminder (as before) and is now written to the diagnostic log.

## [Unreleased] – 2026-12-13 · Diagnostic log

Every evaluation of reminders is now written to an on-device log file, so problems that can't be reproduced on a device straight away (like a missed location trigger) can be traced afterwards.

### Added
- **Log file** (`lib/services/app_log.dart`): `remind_me.log` in `<app documents>/logs/`.
  - It is shared by the UI, the background service and the geofence callback; each line carries a timestamp with UTC offset and its source (`ui`, `service` or `geofence`).
  - When the file passes 1 MB it replaces `remind_me.1.log`, so at most about 2 MB is kept.
  - Logging never throws.
- **Evaluation trace** (`lib/engine/evaluation_log.dart`, `lib/services/evaluation_service.dart`).
  - Every pass is logged with what prompted it (`geofence-enter`, `geofence-exit`, `location-tracker`, `service-tick`, `service-start`, `service-evaluate-request`, `ui-sync`).
  - It logs a sensor summary, then for each reminder:
    - each condition's result (T/F)
    - the combined result
    - the state change
    - the outcome (`FIRED`, baseline, conditions not met, still true, re-armed, or waiting for data)
  - Deliveries and failures are logged too. Routine 60 s ticks with no change are collapsed to one line.
- **Location trace** (`lib/services/location_monitor.dart`): stream start and stop, tracking profile changes, fixes (accuracy and distance to each region, at most every 10 s), `ENTERED` / `LEFT` events including crossings between two fixes, and errors.
- **Geofence and service trace:** OS geofence events, region registration and removal, sync results and failures, seeding from a single fix, and background service start, stop and restart.
- **Log viewer** (`lib/ui/log_page.dart`): the bug icon on the home screen opens it, with refresh, copy and clear.
- **Privacy:** Wi-Fi names are never logged. Place labels or coordinates appear in the log, and nothing leaves the device unless you copy it. Use Clear to delete it.
- **Reading logs from a device:** use the in-app viewer, or for a debug build run `adb shell run-as com.example.remind_me cat app_flutter/logs/remind_me.log`.

## [Unreleased] – 2026-12-13 · Fix missed location triggers

Location reminders did not fire (arrive or leave) on fast journeys such as an express train. They relied only on Android's batched geofence events, which can miss a small region crossed at speed. iOS geofencing was never enabled.

### Fixed
- **Active position tracking (Android).** The foreground service now tracks the device position whenever an enabled reminder has a location condition (`lib/services/location_monitor.dart`).
  - Sampling adapts to the distance to the nearest region (`far`, `near`, `close`) to limit battery use.
  - Geofence events still run alongside it as a backup.
- **Regions crossed between two fixes are detected** (`lib/engine/geofence_tracker.dart`). A fast pass through a region records both the arrival and the departure, so "arrive" and "leave" reminders both fire. Details:
  - Fixes too imprecise for the region radius are ignored.
  - Exit has a small margin to stop flapping at the edge.
- **Faster native geofences.** `notificationResponsiveness` is now zero (the Android default can delay events by up to 5 minutes). Geofences registered by older versions are re-created once (`geofence_config_version`).
- **iOS geofencing enabled.**
  - `GeofenceService.sync` no longer skips iOS.
  - Added `NSLocation*UsageDescription` strings to `Info.plist`.
  - `AppDelegate.swift` registers the `native_geofence` plugin callback.
  - iOS location permission goes through `geolocator`, so no Podfile permission macros are needed.

### Changed
- The background service now also runs for location-only reminders (`Reminder.needsPolling` is true for any condition). It declares the `location` foreground service type (`AndroidManifest.xml`), and that type is only requested when location permission is granted.
- If the service was started without the location type, it is restarted once when location is needed.
- `MonitorService.sync` does nothing on iOS, which has no background service.
- Evaluation passes within an isolate now run one at a time, so a reminder cannot be delivered twice by overlapping passes.

### Known limits
- iOS relies on OS region monitoring only (no continuous tracking), and works best with a radius of 100 m or more. The iOS changes could not be built or tested on this Windows machine.
- Android restricts starting a location foreground service from the background (for example after reboot). After a reboot, OS geofences are the only trigger until the app is opened.
- Aggressive OEM battery optimisation can still stop the service. Exempt the app from battery optimisation on such devices.

## [Unreleased] – 2026-11-28 · `5d8b92f` Updated app icon and theme

### Added
- Custom app icon. Sources are in `assets/icon/`: `icon.png`, `icon_background.png`, `icon_foreground.png`, plus editable `icon.svg` and `icon_foreground.svg`.
- Launcher icons generated with `flutter_launcher_icons` (dev dependency; configured in `pubspec.yaml`).
  - Android: adaptive icon (`mipmap-anydpi-v26/ic_launcher.xml` plus background/foreground drawables at all densities).
  - iOS: regenerated `AppIcon.appiconset`, with extra sizes (50, 57 and 72 px).
  - Regenerate with `dart run flutter_launcher_icons`.
- Automatic place naming in the map picker.
  - `PlaceSearch.reverse()` calls Ola's reverse-geocode API to name the dropped pin.
  - The lookup is debounced by 3 seconds, so it only fires once the pin stops moving.
  - A spinner shows in the "Place name" field while the lookup runs.
  - Names typed by the user or picked from search are never overwritten, and stale lookup results are ignored.

### Changed
- Theme seed colour changed from `Colors.indigo` to purple `#9B5CF6`, for both light and dark themes (`lib/main.dart`).
- `lib/ui/map_picker_page.dart` routes all pin changes (tap, search, "my location") through a single `_setPoint` method.

## 2026-11-28 · `378b7b9` Updated maps and location

### Added
- Ola Maps integration (`lib/services/ola_maps.dart`).
  - The API key comes from `--dart-define-from-file=dart_defines.json`; `dart_defines.json` is git-ignored.
  - The map style JSON is fetched, cached and rewritten so tile, glyph and sprite URLs carry the key.
  - README documents the setup.
- `circleRing()` geo helper (`lib/utils/geo.dart`) draws the geofence radius as a closed polygon. Unit test in `test/geo_test.dart`.
- `SensorService.locationProblem()` reports why a location fix is unavailable (location off, or permission denied).
- ProGuard rule (`android/app/proguard-rules.pro`) keeps `WorkDatabase_Impl` so WorkManager works in release builds. Wired into the release build type in `android/app/build.gradle.kts`.

### Changed
- Map rendering: `flutter_map` and `latlong2` replaced by `maplibre` 0.4.0; the map picker was rewritten around it.
- Place search now goes through the Ola Maps API (`lib/services/place_search.dart`).
- `SensorService.currentPosition()` tries high accuracy, then low accuracy, then the last known position, with a 15-second timeout per attempt (it was a single 20-second high-accuracy attempt).
- Geofence radius: the minimum dropped from 100 m to 10 m (`minGeofenceRadius`). A new `reliableGeofenceRadius` of 100 m marks the radius below which Android geofences may fire late or miss.
- `.gitignore` simplified and updated.

## 2026-11-21 · `614317d` Initial Commit

- Flutter app scaffold for Android and iOS.
- Reminder engine, conditions, reminders and the evaluation service.
- Condition types: location geofences (`native_geofence`) plus other sensor-based conditions.
- Alarm and notification services with sound picking, and a ring page.
- Background service and persistent reminder and geofence state stores.
- UI: home, edit-reminder, condition-editor and map-picker pages, with Material 3 theming.
- Unit tests for the reminder engine (`test/reminder_engine_test.dart`).
