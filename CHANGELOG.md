# Change Log

Record of what has been developed so far. Newest first. Update this file with each change.

## [Unreleased] – 2026-12-27 · Time reminders that ring in Doze, and a 200 m minimum for places

Android, plus the location minimum on both platforms. iOS already handed time reminders to the system; that part is unchanged.

**Why:** a "5 pm" alarm didn't ring on a phone in Doze. With Battery Saver on, Android froze the background service's once-a-minute check from 16:48 to 17:09, so the 17:00–17:05 window passed unseen. Nothing had been handed to the system ahead of time.

### Changed
- **Android hands time-only reminders to the system ahead of time**, as iOS already did (`TimeScheduler`, `lib/services/time_scheduler.dart`), so they go off even if the app is frozen, swiped away or killed.
  - Alarms are set with the alarm plugin as system alarm clocks. Android leaves Doze for them, and won't enter deep Doze while one is less than about 30 minutes away.
  - Notifications are scheduled exactly (`exactAllowWhileIdle`). If exact alarms aren't allowed, they're scheduled inexactly instead of failing.
  - Repeating reminders are planned up to 8 days ahead, and each reminder's next time is always planned. At most 40 alarms are planned, because the alarm plugin re-sets every alarm each time the app starts.
  - The plan is refreshed after every check and whenever reminders change. Unchanged entries the system still holds aren't set again. Entries that are no longer wanted are taken back; an alarm whose time has already come is left to ring.
  - After the app starts, every notification is set again once. Force-stopping the app, by the user or a phone's battery saver, deletes them from Android, but the notification plugin still lists them. The alarm plugin re-arms its alarms itself when the app starts.
  - The app doesn't deliver again what Android already delivered. The trigger history records the planned time, and a one-time reminder switches itself off afterwards.
  - Deleting or turning off a reminder also takes back what was handed to the system.
- **Reminders that mix a time with another trigger** (for example "17:00–17:05 while on home Wi-Fi") wake the monitoring service when their time starts. The service sets one system wake-up for the next start (`setExactAndAllowWhileIdle`; inexact if exact alarms aren't allowed). `TimeWakeReceiver` then runs a check straight away. The wake-up is cancelled when the service stops.
  - New `MainApplication` (`android:name` in the manifest), which passes the service's wake-up requests to `TimeWake.kt`. `TimeWakeReceiver` is not exported. No new permissions: `SCHEDULE_EXACT_ALARM` was already declared.
- **Alarms missed while the phone was off ring when it starts again, however late** (`androidStaleAfter: null`).
- **Location triggers of reminders are at least 200 m** (`minTriggerRadius`). Smaller geofences often report arriving or leaving late, or not at all.
  - Saved triggers below 200 m are raised to 200 m when loaded. The map picker's radius slider starts at 200 m for triggers, and the default radius is 200 m.
  - Workout places and drive destinations keep the 10 m minimum (`MapPickerPage.minRadius`).
- Renamed `IosTimeScheduler` to `TimeScheduler` and `PlannedNotification` to `PlannedDelivery`. The saved plan's old keys are still read, so nothing is lost when updating.

### Fixed
- Two alarm reminders due in the same minute both ring. Before, the alarm plugin replaced the first with the second (`allowSameSecondScheduling`).
- A check asked for while another one was running in the monitoring service was dropped; it now runs straight after.

### Tests
- New: `test/time_scheduler_test.dart`, covering:
  - alarms and notifications handed over once, and again when changed or missing
  - the inexact fallback
  - taking back
  - two alarms in the same minute
  - not delivering twice, and one-time reminders switching off
- New: `test/location_radius_test.dart` (raising saved triggers to 200 m) and `test/time_wake_test.dart` (manifest entries; the Kotlin and Dart wake-up messages match).
- Extended: `test/time_schedule_test.dart` (alarm plan, wake-up times, last start) and `test/ios_triggers_test.dart` (Android deliveries; taking back notifications planned by older versions).
- `flutter test`: 362 passing. `flutter analyze`: no issues.
- Checked on the Android 11 emulator, screen off, app not exempt from battery optimisation:
  - An alarm reminder rang at 18:42:00 by itself. The app's next check, 58 s later, logged it as delivered by Android and didn't ring it again. The plan moved on to the 8th day, and the next 7 days' alarms stayed armed.
  - While that alarm was due, Android refused to enter deep Doze ("stopped at INACTIVE").
  - Forced into deep Doze with only a mixed reminder (a time while the battery is above 50%), the wake-up ran a check at 18:53:00. It delivered the reminder 54 s before the service's next regular check, and set the next wake-up for the following day.

### Limits
- **A mixed reminder whose other trigger turns true in the middle of its time window** (Wi-Fi, battery, place) is still noticed by the once-a-minute check. In Doze this can be late, or missed for a short window. Exempting the app from battery optimisation avoids that.
- **iOS can't wake the app at a set time**, so mixed reminders there still depend on the app running. Time-only reminders are unaffected.
- **Battery Saver can turn location off while the screen is off** (on some phones), which delays location triggers whatever the radius.
- Notifications missed while the phone was off are shown when it starts again.
- **Not run on iOS**: this machine runs Windows. The radius change and the renames touch shared code; the iOS scheduling itself is unchanged and its tests pass.
- Not yet checked on a phone.
- Found while checking, not changed here:
  - When the app's screen syncs at the moment a reminder turns true, the screen and the monitoring service can both deliver it, a few milliseconds apart. Both run a check and neither waits for the other. This was already the case before.
  - On the emulator the alarm stopped ringing after 54 s. Nothing in the app or the alarm plugin stops a ring by itself (looping is on), and the emulator reported its audio output as stuck. Worth watching on a phone.

## [Unreleased] – 2026-12-26 · Tracking workouts and drives from reminders

Android and iOS. Phone only: GPS and the phone's step counter, no smartwatch.

### Added
- **Reminders about a workout or a drive are recognised from their title** (`activityFor`, `lib/engine/activity_keywords.dart`).
  - Workouts: work out, gym, exercise, run, jog, walk, hike, cycling, bike ride, swim, yoga, pilates, cardio, spin class and the like.
  - Drives: drive, driving, road trip.
  - Phrases that only look like one are ignored, such as "Google Drive", "USB drive", "run errands", "run the dishwasher", "running late", "walk-in" and "washing cycle".
  - When both are named, the first one wins: "Drive to the gym" is a drive.
- **One extra screen when creating such a reminder**, right after the title: "Where are you going for your workout?" or "Where are you driving to?", with **Skip**. The place is picked on the map picker, without the arrive/leave choice. The place is not a trigger: the reminder still goes off by its own triggers.
- **The edit page shows the same place** ("Workout place" or "Destination", optional) while the title mentions a workout or a drive. Changing the title to something else drops the place when saving.
- **Workouts: offered on arriving.** Arriving at the workout place within 3 hours after the reminder went off shows "Track your workout?" with **Track** and **Not now**. A reminder without a time trigger offers on each arrival, at most once a day. Nothing is offered while something is already being tracked.
  - The place is watched by the system's geofencing (Android and iOS) while the reminder is on, and for 3 hours after a one-time reminder went off (`watchesWorkoutPlace`, `dueWorkoutPrompts` in `lib/engine/activity_prompts.dart`). It is not added to the app's own GPS watching, to save battery.
- **Drives: offered when the reminder goes off.** Drive reminders' notifications get a **Track drive** button, also when iOS delivers them itself and after Snooze. Android alarms, which ring full screen, get a separate "Track your drive?" notification.
- **Tracking page** (`TrackingPage`): elapsed time, distance, pace (workouts) or speed (drives), steps (workouts), the distance still to go to a drive's destination, and **Stop** (asks first). Tapping an offer opens it asking **Start**; the **Track** button starts straight away.
- **Tracking stops by itself** when a drive reaches its destination (only once it has been away from it, so starting there doesn't end it), and after 6 hours for a workout or 12 hours for a drive, in case it was forgotten.
- **Every session records the GPS route, time and distance; workouts also count steps.** Routes leave out coarse fixes (worse than 50 m), impossible jumps and wobble while standing still (`RouteBuilder`, `lib/engine/track_stats.dart`).
- **Android records in the background monitoring service**, so tracking carries on with the app closed or swiped away. Its notification shows the time, distance and distance to go, with **Stop**. When a drive arrives or a session hits its time limit, a "Drive tracked" / "Workout tracked" notification opens the result.
- **iOS records in the app**, carrying on in the background with location (the blue location indicator shows). iOS asks for Motion & Fitness the first time steps are counted.
- **The calendar lists tracked sessions on the day they started**, with distance, time and steps (`EntryKind.tracked` in `lib/engine/calendar.dart`). Tapping one opens its page (`SessionPage`): figures, how it ended, the route on a map, and **Delete**. Without a map (no API key, offline, or a map that can't start) the route is drawn on its own.
- **A banner on the home screen** shows what is being tracked and opens it.
- **Sessions cut off by a shutdown are kept**: when the app or the service starts and finds a session that nothing records any more, it saves it as cut off, up to its last fix.
- Sessions are kept only on the phone, in the app's private documents folder (`SessionStore`, `lib/services/session_store.dart`), written through a temporary file so a crash can't damage them. Logs name only the kind of session and its distance, never positions.

### Changed
- Android asks for **Physical activity** (`ACTIVITY_RECOGNITION`) when a workout starts being tracked, for the step count. Tracking goes on without it.
- iOS: `NSMotionUsageDescription` added; `NSLocationWhenInUseUsageDescription` mentions recording routes; `UIBackgroundModes` adds `location`. App Store review asks apps with background location to justify it: here, recording a workout or drive the user started.
- Saving a workout reminder asks for location, as its place needs it.
- The Android monitoring service also runs, with location, while something is tracked (`ServicePlan(tracking: true)`). While recording, the location triggers use the tracking fixes instead of a second position stream.
- New notification channel "Workout and drive tracking".
- New dependency: `pedometer` 4.2.0 (step counter on both platforms; supports Swift Package Manager).

### Fixed (found while building this)
- A session id equal to a store file's name (`index`, `active`) could have overwritten the list of sessions; session files now have their own prefix.
- A stale or wrong first position (for example the last known one) made every later fix look like a jump, so the distance stayed at 0. Two fixes in a row that agree now win over the route's end, and fixes from more than a minute before the start are left out.
- A measured speed of 0 while moving was believed, and speeds between fixes a second apart were uneven (a 72 km/h drive showed a top speed of 118 km/h). A measured speed now only counts if it roughly matches the move; otherwise speeds are taken over at least 10 seconds of route.
- The calendar didn't drop a session deleted from a page opened by a notification or the tracking page; the session store now announces changes.

### Tests
- New: `test/activity_keywords_test.dart`, `test/activity_prompts_test.dart`, `test/track_stats_test.dart`, `test/tracked_session_test.dart`, `test/session_store_test.dart`, `test/tracking_recorder_test.dart`, `test/tracking_prefs_test.dart`, `test/notification_tap_test.dart`, `test/geofence_regions_test.dart`, `test/activity_place_step_test.dart`.
- Extended: `test/calendar_test.dart` (sessions on their day) and `test/service_plan_test.dart` (tracking). `test/home_view_test.dart` only passes the new session callback.
- `flutter test`: 329 passing. `flutter analyze`: no issues.
- Checked on the Android 11 emulator with simulated positions: the place screen for a workout and a drive; a drive reminder's **Track drive** button; live figures and the tracking notification with the app in the background; the drive stopping by itself on arrival, with its notification opening the result; the workout offer, its **Start** page, the activity permission, live figures and **Stop**; a session cut off by reinstalling, saved as cut off; the calendar entries; deleting sessions.

### Limits
- **Not built or run on iOS**: this machine runs Windows. The iOS side (background location, Motion & Fitness, notification buttons) follows the same code paths but needs checking on an iPhone.
- **iOS stops tracking when the app is swiped away** from the app switcher. What was recorded is kept and saved as cut off.
- **Arriving at a workout place relies on the system's geofencing**, which can take a few minutes. On the emulator it never reported arriving, so the offer was checked by marking the place as reached in the app's own saved state.
- The emulator can't start the map (its graphics driver), so routes there show the plain drawing.
- One session at a time. Steps need a step counter; without one, workouts are tracked without steps.

## [Unreleased] – 2026-12-26 · New reminders one step at a time

Android and iOS.

### Changed
- **Creating a reminder or alarm takes one field per screen** (`NewReminderPage`, `lib/ui/new_reminder_page.dart`), in this order:
  1. **Remind me to…**: the title. Next stays off until something is typed, and the keyboard's next key moves on.
  2. **Add a note**: optional, with **Skip** at the top right. Skip leaves the note empty.
  3. **When should it remind you?** ("ring" for alarms): add as many triggers as needed on this screen, from a tile per kind in the trigger's colour. Added triggers are listed above, can be tapped to change or removed, and "All must match / Any can match" appears once there are two. Next stays off until there is one.
  4. **Should it repeat?**: "Every time" (preselected) or "Just once".
  5. **How should it remind you?**: "Notification" or "Alarm", preselected from the tab it was created from, with **Save** at the top right.
- A bar under the title shows how far along the steps are. Back (the button or the system's) goes to the previous screen, and leaves only from the first.
- While the keyboard is open, the screens use less space above and below the field, so the question stays in view on small phones.
- With "Remove animations" (Android) or "Reduce Motion" (iOS) on, the screens change without sliding.
- The Create bar's trigger shortcuts and the calendar's "add on this day" still open that trigger's editor first (with the day filled in from the calendar), then the steps start at the title with that trigger already added.
- **Editing a reminder keeps the single page** (`EditReminderPage`), which now only edits existing reminders. Its trigger list (`TriggerList`) and the repeat and delivery hints are shared with the new steps (`lib/ui/reminder_fields.dart`).

### Tests
- None added yet: on request, this change was first built to be looked at on the emulator. `flutter analyze` is clean; `flutter test` wasn't run.
- Checked by hand on the Android 11 emulator (320 × 640): each step, Skip, two triggers with "All / Any", Back stepping back, saving an alarm with a note, the Time shortcut opening its editor first, and editing opening the single page.

### Limits
- On iOS, the swipe from the edge to go back doesn't work after the first screen, because Back steps through the screens. The back button does.
- Not yet looked at on iOS.

## [Unreleased] – 2026-12-26 · "Any time" entries only under today

### Changed
- **The week calendar lists location, Wi-Fi and battery reminders under today only.** It no longer repeats them on every later day (`entriesOn` in `lib/engine/calendar.dart`).
  - This covers the "Any time" entries of reminders with no time trigger and of mixed ones set to "any" trigger.
  - Mixed reminders keep their times on later days.
  - Later days get no dots for these reminders in the week strip.
- Past days are unchanged: they list what went off and the times that didn't go off.

### Tests
- `test/calendar_test.dart` (today until midnight, not tomorrow or later, mixed reminders keeping their later times) and `test/home_view_test.dart` (one "Any time" entry in the whole week).

## [Unreleased] – 2026-12-26 · Raised Create bar with a running spark

Android and iOS.

### Changed
- **The Create bar is a tray a shade darker than the tab** (`AppPalette.tray`), instead of white.
- **The Create button and the trigger shortcuts stand raised on it**, with a soft shadow (`AppPalette.shadow`, `raisedElevation`). The Create button is white in light mode and dark grey in dark mode. The header's buttons stay flat (`CircleButton.shadow`).
- **A spark of light runs along the Create button's edge**, green in light mode and mint in dark mode (`SparkBorder`, `lib/ui/widgets/spark_border.dart`; colour `AppPalette.spark`). There is no outline: the spark alone traces the edge.
  - One lap takes 2.4 seconds, then the spark rests for 3 seconds, so the screen isn't redrawn all the time.
  - With "Remove animations" (Android) or "Reduce Motion" (iOS) on, the spark doesn't run.
- The spark sits inside the button, so it follows the visible 40 dp pill while the touch area stays 48 dp high.
- An outline in the text colour, tried earlier the same day, was dropped for this look. `SparkBorder` can still draw one (`color`).

### Tests
- `test/spark_border_test.dart`: the lap, the rest without redrawing, reduced motion (also switched on mid-lap), no timer left after removal, only the spark without an outline, and painting at every point of a lap and any size, including zero.
- `test/home_view_test.dart`: the tray colour, the raised buttons, flat header buttons, and the spark matching the visible pill (40 high) inside the 48 dp touch area.
- Checked on the Android 11 emulator in light and dark mode.

## [Unreleased] – 2026-12-26 · "needs location" in the monitoring notification

Android only: iOS has no monitoring notification.

### Changed
- **The monitoring notification says "needs location"** when location or Wi-Fi reminders can't work, for example "2 reminders active · needs location". That is when:
  - the phone's Location switch is off, or
  - Remind Me isn't allowed location, or
  - only "While using the app" is allowed and monitoring runs without location, as after a restart, or with only Wi-Fi reminders.
- **"using location" only appears while location can be used**, and only for location reminders. Wi-Fi reminders need location to read the network name but don't use your position, so they never say "using location". Reminders that don't need location never mention it.
- **The notification follows the Location switch straight away.** Before, it only updated at the next check, up to a minute later. Switching location also re-checks the triggers.
- README troubleshooting explains "needs location".

### Fixed
- **A "Not connected to …" Wi-Fi reminder could go off by mistake while location was off** on Android, because the hidden network name counted as "not connected". The name now counts as unknown, and Wi-Fi reminders wait until it can be read, as on iOS. This applies when:
  - the Location switch is off, or
  - location isn't allowed, or
  - Android reports its placeholder network ID (`02:00:00:00:00:00`), which it does in the background with only "While using the app".

### Tests
- `test/monitoring_status_test.dart` (each wording, Wi-Fi, reminders that are off, `monitoringCanUseLocation`) and `test/sensor_service_test.dart` (when a missing Wi-Fi name means "not connected").
- Checked on an Android 11 emulator, with location switched on the emulator only:
  - A location reminder showed "using location", changed to "needs location" within seconds of Location being switched off, and changed back when it was switched on.
  - A "Not connected to AndroidWifi" reminder showed no location mention with Location on, and "needs location" with it off. Its Wi-Fi read as unknown, so it waited and didn't go off.

### Limits
- With only "While using the app", Wi-Fi reminders say "needs location" even with Location on, since Android hides the network name from monitoring in the background. "All the time" fixes this.
- Taking location permission away restarts the app on Android, so the notification updates when monitoring starts again.
- Not yet checked on a real phone or on Android 14+.

## [Unreleased] – 2026-12-26 · Every active reminder in the week calendar, missed times, list order

### Added
- **"Any time" entries.** Today and every later day list each active reminder that a location, Wi-Fi or battery trigger can set off at any moment, with that trigger (for example "Battery at or below 20%"). They come first in each day, and the strip's dots count them.
  - This covers reminders with no time trigger, and mixed ones set to "any" trigger.
  - Mixed ones set to "all" triggers still show only at their times, marked "If other triggers match".
- **Missed times.** A time that came up on a past day (or earlier today) without the reminder going off is listed as "Didn't go off" once the time it allows is over. A time whose span is still open today (such as 09:00–17:00 at noon) stays listed as due.
  - A delivery up to 5 minutes after the span ends still counts, as does one just after midnight for a span that runs to midnight.
  - Missed times are only worked out for times after the reminder was created or last switched on, and after the start of complete history. So history from before this version, history removed by "Clear history", and records dropped after 6 months or past 500 entries never show as missed.
- **Reminders note when they became active** (`activeSince` in `lib/models/reminder.dart`). Creating a reminder and switching it on set it. So does saving the editor on a reminder that is off, since saving switches it on. Editing an active reminder doesn't. It isn't shown; it only decides from when times can be missed.
- **History notes since when it is complete** (`TriggerHistoryStore.startedAt`). This is the first run of this version, or the last "Clear history".

### Changed
- **Reminders and Alarms lists are sorted**: active ones first, then the others. Within each group, the one that went off most recently comes first. Those that never went off come last, in their saved order (newest first). "Went off" uses the app's history as well as the reminder, so it includes what iOS delivered with the app closed (`lib/engine/reminder_order.dart`).
- The note "Location, Wi-Fi and battery triggers have no date…" under the week is gone.
- On iOS, opening the home screen first records what iOS delivered with the app closed (`IosTimeScheduler.recordDeliveries`). Otherwise those times would briefly show as missed.
- Switching a reminder on or off uses `Reminder.switched`. It replaces the copy the home page built by hand.

### Tests
- `test/calendar_test.dart` (any-time entries, missed and open times, delivery lag, history and activation limits, time spans, `completeSince`), `test/reminder_order_test.dart`, `test/edit_reminder_test.dart`, and additions to `test/reminder_engine_test.dart`, `test/trigger_history_test.dart` and `test/home_view_test.dart`.

### Limits
- Missed times come from the reminder's current triggers. After an edit, past days show the new times, and deleted reminders show only what went off.
- Only the last switch-on is kept. Times before it never show as missed, even ones from an earlier period when the reminder was on.
- Reminders saved before this version start counting missed times from the first run of this version.
- On iOS, mixed reminders are checked only on region events, background refresh or opening the app. One can be listed as "Didn't go off" when iOS didn't check it in time.

## [Unreleased] – 2026-12-24 · Monitoring restarts after a reboot

Android only. iOS has no way to start an app at boot; it already relaunches the app for region events and background refresh.

### Fixed
- **The restart after a reboot or an app update could crash or start the wrong service.** The 2026-12-13 entry said OS geofences are the only trigger after a reboot. In fact `flutter_background_service` already restarted the service at boot, with three problems:
  - Every app launch saved the service settings without the location type, so after a reboot it usually came back without it. The app still thought it had the type and never restarted it to add it.
  - With only "While using the app" location, a location-type service started at boot is refused by Android 14+, and the app was then stopped.
  - It came back even when no reminder needed it, with its notification, until the app was opened.

### Added
- **Own boot receiver** (`android/app/src/main/kotlin/com/example/remind_me/MonitorBootReceiver.kt`). It replaces the plugin's receiver, which `AndroidManifest.xml` now removes.
  - It restarts the service after `BOOT_COMPLETED`, `MY_PACKAGE_REPLACED` and the quick-boot actions, but only while an enabled reminder needs it.
  - It drops the location type when "Allow all the time" isn't granted at that moment, and records this so opening the app adds the type back.
  - It isn't exported, so only the system can trigger it. The plugin's receiver was exported.
- **Geofence events start the service as a fallback.** If a location event arrives while the service isn't running (for example because the phone blocked the boot broadcast), the geofence callback starts it. Android allows this for a short while after the event. The service then evaluates the reminders itself, so the callback skips its own pass to avoid a double delivery. If Android refuses, this is logged and the event is evaluated as before.

### Changed
- **Service settings are saved only when they change** (`lib/engine/service_plan.dart`, `MonitorService` in `lib/services/background_service.dart`).
  - `MonitorService.init()` at app start keeps the saved type.
  - Auto start at boot is on only while an enabled reminder needs the service.
  - A start from the app still uses the location type with "While using". A start in the background (boot, geofence event) uses it only with "Allow all the time".
- **The service stops itself on start** if no enabled reminder needs it, and turns off its restart at boot.
- **README troubleshooting** covers monitoring that doesn't come back after a restart.

### Tests
- `test/service_plan_test.dart`, `test/monitor_service_test.dart` (with a fake plugin) and `test/boot_receiver_test.dart` (manifest and key names shared with the Kotlin receiver).

### Limits
- The boot broadcast arrives only after the phone is unlocked for the first time after it starts.
- A force-stopped app gets no boot broadcast until it is opened. Some phones force-stop apps that are swiped away.
- Xiaomi, Redmi, POCO, Oppo, Realme, Vivo, OnePlus, Huawei and some Samsung phones block boot broadcasts unless "Autostart" (or a similar setting) is on for the app. The geofence fallback covers location reminders there. Time, Wi-Fi and battery reminders wait until the app is opened.
- The geofence fallback only works while Android still allows a start after the event, and geofence callbacks run a little later through WorkManager. A refused start is logged.
- The Kotlin receiver has no unit tests. It is covered by the build, by `test/boot_receiver_test.dart`, and by reboots on an Android 11 emulator, which showed:
  - restart with `specialUse,location` with "Allow all the time"
  - restart with `specialUse` only with "While using", and the app adding location back when opened
  - no restart when no reminder needs the service, and a service started anyway stopping itself
- Still to be checked on a real phone: Android 14+ and phones that block boot broadcasts.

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
