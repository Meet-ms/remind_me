import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/models/reminder_sound.dart';
import 'package:remind_me/services/alarm_service.dart';
import 'package:remind_me/services/notification_service.dart';

void main() {
  const res = 'android/app/src/main/res';

  // Android finds these by name at run time, so a typo would only show on a
  // device.
  test('the notification icon resources exist', () {
    for (final path in [
      'drawable/$notificationIcon.xml',
      'drawable-anydpi-v24/ic_bg_service_small.xml',
      'drawable-nodpi/ic_notification_logo.png',
    ]) {
      expect(File('$res/$path').existsSync(), isTrue, reason: path);
    }
  });

  test('alarms use the app icon', () {
    final settings = AlarmService.settingsFor(
      reminderId: '1',
      title: 't',
      note: '',
      sound: const ReminderSound(),
      at: DateTime(2026),
    );
    expect(settings.notificationSettings.icon, notificationIcon);
  });
}
