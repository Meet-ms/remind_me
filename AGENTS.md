# Instructions for AI agents

These rules apply to every request in this repository (features, fixes, refactors).
Read [CHANGELOG.md](./CHANGELOG.md) first to see what is already developed.

1. **Both platforms.** Every feature or fix must work on both Android and iOS. Implement and configure both sides (manifests, `Info.plist`, permissions, native code, build settings). If something can only work on one platform, say so and ask the user before proceeding.
2. **Best coding standards.** Follow Effective Dart and the lints in `analysis_options.yaml`. Keep changes focused, readable and consistent with the existing code. Run `dart format` and `flutter analyze` before finishing.
3. **Ask when in doubt.** If requirements, behaviour or design choices are ambiguous, ask the user for guidance and a decision instead of assuming.
4. **Durable, secure and tested.**
   - Durable: handle errors, edge cases, permission denials, offline use, and app or process restarts; avoid fragile or platform-specific shortcuts.
   - Secure: never commit secrets (use `--dart-define-from-file=dart_defines.json`, which is git-ignored); request the least permissions needed; validate external input and don't log sensitive data.
   - Tested: add meaningful unit tests (in `test/`) for new or changed behaviour, covering edge cases. Run `flutter test` and make sure it passes.
5. **Update the change log.** Add an entry to [CHANGELOG.md](./CHANGELOG.md) for every change, newest first, listing what was added, changed or fixed.
6. **Never modify system settings on actual devices.** Do not change system settings on physical Android or iOS devices. This covers the app's own code and anything run while developing or testing it (for example `adb shell settings`, `pm grant` or `dumpsys` overrides). The app may request a permission or open a settings screen, but only the user changes the setting. If a task seems to need a settings change on a real device, explain why and ask the user to make it. Changing settings on emulators and simulators is fine for testing; check which one a command targets before running it.
