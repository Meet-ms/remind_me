# Remind Me

Reminders and alarms for Android and iOS, triggered by time, location, Wi-Fi or
battery, alone or combined. Reminders about a workout or a drive can also track
it with the phone's GPS and step counter, and the calendar lists what was
tracked.

- [What you need](#1-what-you-need)
- [First-time setup](#2-first-time-setup)
- [Set up VS Code](#3-set-up-vs-code)
- [Run on an Android phone](#4-run-on-an-android-phone)
- [Run on an Android emulator](#5-run-on-an-android-emulator)
- [Run on an iPhone](#6-run-on-an-iphone)
- [Run on the iOS Simulator](#7-run-on-the-ios-simulator)
- [While the app is running](#8-while-the-app-is-running)
- [Tests and builds](#9-tests-and-builds)
- [Troubleshooting](#10-troubleshooting)

## 1. What you need

| For | Install |
|---|---|
| Everything | [Git](https://git-scm.com), [VS Code](https://code.visualstudio.com), [Flutter](https://docs.flutter.dev/get-started/install) 3.50.1 or newer |
| Android | [Android Studio](https://developer.android.com/studio) (provides the Android SDK and Java) |
| iOS | A Mac with [Xcode](https://apps.apple.com/app/xcode/id497799835). iOS apps cannot be built on Windows or Linux. |

The app runs on Android 7.0 (API 24) or newer and iOS 15.0 or newer.

## 2. First-time setup

1. Open a terminal and check that Flutter is installed:

   ```bash
   flutter --version
   ```

2. Check the tools for your platform and fix anything marked `[X]` that you
   need. The Chrome and Visual Studio items are not needed for this app.

   ```bash
   flutter doctor
   ```

3. For Android, accept the SDK licences:

   ```bash
   flutter doctor --android-licenses
   ```

4. Clone the repository and go into its folder:

   ```bash
   git clone <repository-url> remind_me
   cd remind_me
   ```

5. Download the packages:

   ```bash
   flutter pub get
   ```

6. Get an API key from [Ola Maps](https://maps.olakrutrim.com). It is used for
   map tiles and place search.

7. Create a file named `dart_defines.json` in the project root (next to
   `pubspec.yaml`) with your key:

   ```json
   { "OLA_MAPS_API_KEY": "your-key" }
   ```

   This file is ignored by Git. Never commit it. Without a key the app still
   runs, but the map and place search do not work.

## 3. Set up VS Code

1. Open VS Code.
2. Choose **File > Open Folder** and select the `remind_me` folder.
3. Open the Extensions view (`Ctrl+Shift+X`, or `Cmd+Shift+X` on a Mac).
4. Search for **Flutter** and install it. The Dart extension is installed with
   it.
5. Create a folder named `.vscode` in the project root.
6. Inside it, create `launch.json` with this content, so that VS Code passes
   your API key to the app:

   ```json
   {
     "version": "0.2.0",
     "configurations": [
       {
         "name": "Remind Me (debug)",
         "type": "dart",
         "request": "launch",
         "program": "lib/main.dart",
         "toolArgs": ["--dart-define-from-file=dart_defines.json"]
       }
     ]
   }
   ```

7. Save the file.

## 4. Run on an Android phone

1. On the phone, open **Settings > About phone**.
2. Tap **Build number** seven times to unlock developer options.
3. Open **Settings > System > Developer options** (the path varies by phone).
4. Turn on **USB debugging**.
5. Connect the phone to the computer with a USB data cable.
6. On the phone, accept **Allow USB debugging**.
7. In VS Code, click the device name in the bottom-right status bar.
8. Select your phone.
9. Press `F5` (or choose **Run > Start Debugging**).
10. Wait for the first build. It can take several minutes.
11. In the app, allow the permissions it asks for. For location triggers and
    workout places, choose **Allow all the time**. Tracking a workout also asks
    for **Physical activity**, used for the step count.

From a terminal instead of VS Code:

```bash
flutter devices
flutter run -d <device-id> --dart-define-from-file=dart_defines.json
```

## 5. Run on an Android emulator

### Create the emulator (once)

1. Open Android Studio.
2. Choose **More Actions > Virtual Device Manager** (or **Tools > Device
   Manager** if a project is open).
3. Click **Create Device**.
4. Pick a phone, for example **Pixel 7**, and click **Next**.
5. Pick a system image with API 30 or newer, downloading it if needed. Choose
   one with **Google APIs** or **Google Play**, which location triggers need.
6. Click **Next**, then **Finish**.

### Run the app

1. In VS Code, open the Command Palette (`Ctrl+Shift+P` or `Cmd+Shift+P`).
2. Run **Flutter: Launch Emulator** and pick your emulator.
3. Wait until the emulator shows its home screen.
4. Check that its name appears in the bottom-right status bar.
5. Press `F5`.

From a terminal instead:

```bash
flutter emulators
flutter emulators --launch <emulator-id>
flutter run -d emulator-5554 --dart-define-from-file=dart_defines.json
```

Use `flutter devices` to see the emulator's actual ID.

To test location triggers, open the emulator's **... (Extended controls) >
Location** and set or play a position.

## 6. Run on an iPhone

These steps need a Mac. Do sections 2 and 3 on it first.

### Prepare the Mac and iPhone (once)

1. Install Xcode from the App Store and open it once.
2. In a terminal, run:

   ```bash
   sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
   sudo xcodebuild -runFirstLaunch
   ```

3. Connect the iPhone with a cable and tap **Trust** on the phone.
4. On the iPhone, open **Settings > Privacy & Security > Developer Mode**, turn
   it on and restart the phone.

### Set up signing (once)

1. In the project folder, run:

   ```bash
   flutter pub get
   open ios/Runner.xcworkspace
   ```

2. In Xcode, choose **Xcode > Settings > Accounts** and add your Apple ID.
3. Select **Runner** in the left sidebar, then the **Runner** target.
4. Open **Signing & Capabilities**.
5. Tick **Automatically manage signing**.
6. Choose your **Team**.

The project uses the **Access Wi-Fi Information** capability, which needs a
paid Apple Developer Program membership. With a free account, signing fails.
To try the app anyway, remove that capability locally (do not commit the
change); Wi-Fi triggers will then not work.

If Xcode says the bundle identifier `com.example.remindMe` is not available,
change it to your own, and use the same prefix for the background task ID in
both `ios/Runner/Info.plist` and `lib/services/ios_refresh_service.dart`.

### Run the app

1. In VS Code, click the device name in the bottom-right status bar.
2. Select your iPhone.
3. Press `F5`.
4. If the phone blocks the app as from an untrusted developer, open
   **Settings > General > VPN & Device Management**, trust your developer
   profile and press `F5` again.
5. Allow the permissions the app asks for. For location and Wi-Fi triggers and
   workout places, choose **Always** for location. Tracking a workout also asks
   for **Motion & Fitness**, used for the step count.

## 7. Run on the iOS Simulator

These steps need a Mac. No Apple account or signing is needed.

1. In a terminal, open the Simulator:

   ```bash
   open -a Simulator
   ```

2. To pick another model, choose **File > Open Simulator** in the Simulator.
3. In VS Code, select the simulator in the bottom-right status bar.
4. Press `F5`.

From a terminal instead:

```bash
flutter devices
flutter run -d <simulator-id> --dart-define-from-file=dart_defines.json
```

The Simulator cannot read a Wi-Fi network name or behave like a real phone in
the background, so test triggers on an iPhone before relying on them. You can
simulate a position with **Features > Location**.

## 8. While the app is running

| Action | In VS Code | In the terminal |
|---|---|---|
| Hot reload (apply code changes) | Save the file, or click the lightning button on the debug toolbar | `r` |
| Hot restart (start the app over) | `Ctrl+Shift+F5` / `Cmd+Shift+F5` | `R` |
| Stop | `Shift+F5` | `q` |

Changes to native code, `pubspec.yaml` or `dart_defines.json` need a full stop
and run.

## 9. Tests and builds

```bash
dart format lib test
flutter analyze
flutter test
```

Build an Android APK:

```bash
flutter build apk --debug --dart-define-from-file=dart_defines.json
```

The file is written to `build/app/outputs/flutter-apk/`.

Build for iOS (on a Mac):

```bash
flutter build ios --dart-define-from-file=dart_defines.json
```

## 10. Troubleshooting

| Problem | What to do |
|---|---|
| The device is not listed | Run `flutter devices`. Reconnect the cable, unlock the phone and accept the debugging or trust prompt. |
| The map says it is not configured | Check `dart_defines.json`, and that `launch.json` or your command passes it. Then stop and run again. |
| The build fails after pulling new code | Run `flutter clean`, then `flutter pub get`, and run again. |
| Android reminders arrive late | Allow the notification, alarm and location permissions the app asks for, and exempt the app from battery optimisation in the phone's settings. |
| The Android monitoring notification says "needs location" | Location or Wi-Fi reminders can't work. Turn on Location in quick settings, and allow Remind Me location "All the time". Android only shows the Wi-Fi network name to apps that can use location. |
| Not offered to track a workout on arriving | The offer only comes within 3 hours after the reminder goes off (or once a day for a reminder without a time trigger), and only if the reminder has a workout place. Allow location "All the time" (Android) or "Always" (iOS). The phone notices arriving through the system's geofencing, which can take a few minutes. |
| Tracking shows no steps | Allow "Physical activity" (Android) or "Motion & Fitness" (iOS) for Remind Me. Phones and emulators without a step counter track without steps. |
| iOS stopped tracking | iOS ends tracking when Remind Me is swiped away from the app switcher. What was recorded until then is kept. |
| Android monitoring doesn't come back after a restart | Unlock the phone once after it starts. On Xiaomi, Redmi, POCO, Oppo, Realme, Vivo, OnePlus, Huawei and some Samsung phones, also turn on "Autostart" (or "Allow background activity") for Remind Me in the phone's settings. A force-stopped app stays stopped until you open it. |

## More

- [CHANGELOG.md](CHANGELOG.md): what has been built so far.
- [AGENTS.md](AGENTS.md): rules for AI agents working on this repository.
