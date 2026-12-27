import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/services/background_service.dart';

void main() {
  final manifest = File('android/app/src/main/AndroidManifest.xml')
      .readAsStringSync();

  test('the app listens for wake-up requests in every process', () {
    expect(manifest, contains('android:name=".MainApplication"'));
  });

  test('only the system can send the wake-up', () {
    expect(
      manifest,
      matches(
        RegExp(
          r'<receiver\s+android:name="\.TimeWakeReceiver"\s+android:exported="false"\s*/>',
        ),
      ),
    );
  });

  test('Kotlin and the service use the same messages', () {
    final kotlin = File(
      'android/app/src/main/kotlin/com/example/remind_me/TimeWake.kt',
    ).readAsStringSync();
    expect(kotlin, contains('"$scheduleTimeWakeMethod"'));
    expect(kotlin, contains('"$timeWakeMethod"'));
    // The time is sent as "at", ms since the epoch.
    expect(kotlin, contains('"at"'));
  });
}
