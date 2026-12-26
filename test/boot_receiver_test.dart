import 'dart:io';

import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/services/background_service.dart';

void main() {
  test('Android restarts monitoring through the app\'s own receiver', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();

    // The plugin's receiver restarts with types Android may refuse at boot.
    expect(
      manifest,
      matches(
        RegExp(
          r'<receiver\s+android:name="id\.flutter\.flutter_background_service\.BootReceiver"\s+tools:node="remove"\s*/>',
        ),
      ),
    );
    final receiver = RegExp(
      r'<receiver\s+android:name="\.MonitorBootReceiver"[\s\S]*?</receiver>',
    ).firstMatch(manifest)?.group(0);
    expect(receiver, isNotNull);
    // Only the system may send it the boot broadcast.
    expect(receiver, contains('android:exported="false"'));
    for (final action in [
      'android.intent.action.BOOT_COMPLETED',
      'android.intent.action.MY_PACKAGE_REPLACED',
    ]) {
      expect(receiver, contains('<action android:name="$action"/>'));
    }
  });

  test('the receiver uses the names the Dart side saves', () {
    final kotlin = File(
      'android/app/src/main/kotlin/com/example/remind_me/MonitorBootReceiver.kt',
    ).readAsStringSync();

    // shared_preferences prefixes the app's keys with "flutter.".
    expect(kotlin, contains('"flutter.${MonitorService.locationTypeKey}"'));
    // The plugin saves the types by these names.
    expect(kotlin, contains('"${AndroidForegroundType.location.name}"'));
    expect(kotlin, contains('"${AndroidForegroundType.specialUse.name}"'));
  });
}
