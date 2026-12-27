import 'dart:io';

import 'package:alarm/alarm.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/reminder.dart';
import '../models/reminder_sound.dart';
import '../utils/stable_hash.dart';
import 'notification_service.dart';
import 'sound_settings_store.dart';

/// Rings reminders as full-screen, looping alarms (via the `alarm` package).
class AlarmService {
  static Future<void>? _init;

  /// Safe to call from any isolate; initializes once per isolate.
  static Future<void> ensureInit() => _init ??= Alarm.init();

  static int idFor(String reminderId) => stableHash(reminderId);

  /// The alarm of [reminderId] at [at]: id [idFor] the reminder unless [id]
  /// is given, as for alarms planned ahead (see `TimeScheduler`).
  static AlarmSettings settingsFor({
    required String reminderId,
    required String title,
    required String note,
    required ReminderSound sound,
    required DateTime at,
    int? id,
  }) {
    final path = sound.path;
    final usable = !sound.isDefault && path != null && File(path).existsSync();
    return AlarmSettings(
      id: id ?? idFor(reminderId),
      dateTime: at,
      assetAudioPath: usable ? path : null,
      loopAudio: true,
      vibrate: true,
      warningNotificationOnKill: false,
      // Reminders due at the same time each keep their alarm.
      allowSameSecondScheduling: true,
      // An alarm due while the phone was off rings when it is back on,
      // however late.
      androidStaleAfter: null,
      androidFullScreenIntent: true,
      volumeSettings: VolumeSettings.fade(
        volume: 0.9,
        fadeDuration: const Duration(seconds: 3),
        volumeEnforced: false,
      ),
      notificationSettings: NotificationSettings(
        title: title,
        body: note.isEmpty ? 'Reminder triggered' : note,
        icon: notificationIcon,
        iconColor: notificationColor,
        stopButton: 'Done',
        androidSnoozeButton: 'Snooze ${snoozeDuration.inMinutes} min',
      ),
      androidSnoozeDuration: snoozeDuration,
      payload: reminderId,
    );
  }

  static Future<void> ring(Reminder r) async {
    await ensureInit();
    final sound = await SoundSettingsStore().load(Delivery.alarm);
    await Alarm.set(
      alarmSettings: settingsFor(
        reminderId: r.id,
        title: r.title,
        note: r.note,
        sound: sound,
        at: DateTime.now().add(const Duration(seconds: 2)),
      ),
    );
  }

  /// Stops every alarm of [reminderId]: ringing, snoozed or planned ahead.
  static Future<void> stop(String reminderId) async {
    await ensureInit();
    // Another isolate may have set some since the plugin last read them.
    await (await SharedPreferences.getInstance()).reload();
    final ids = {
      idFor(reminderId),
      for (final a in await Alarm.getAlarms())
        if (a.payload == reminderId) a.id,
    };
    for (final id in ids) {
      await Alarm.stop(id);
    }
  }

  /// Stops the alarm [settings] and re-arms it after the snooze duration.
  static Future<void> snooze(AlarmSettings settings) async {
    await ensureInit();
    await Alarm.stop(settings.id);
    await Alarm.set(
      alarmSettings: settings.copyWith(
        dateTime: DateTime.now().add(snoozeDuration),
      ),
    );
  }
}
