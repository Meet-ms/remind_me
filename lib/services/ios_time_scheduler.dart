import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../engine/time_schedule.dart';
import '../models/reminder.dart';
import '../models/trigger_record.dart';
import 'app_log.dart';
import 'notification_service.dart';
import 'reminder_store.dart';
import 'trigger_history_store.dart';

/// Hands the notifications of time-only reminders to iOS ahead of time, since
/// iOS does not run the app at a set time.
class IosTimeScheduler {
  static const _plannedKey = 'ios_planned_notifications';
  static const _oneTimeKey = 'ios_one_time_due';
  static const _historyKey = 'ios_history_plan';

  /// Brings the scheduled notifications in step with [reminders] and switches
  /// off one-time reminders whose notification has been delivered.
  static Future<void> sync(List<Reminder> reminders) async {
    try {
      await _sync(reminders);
    } catch (e, st) {
      AppLog.log('time', 'scheduling time reminders failed: $e\n$st');
    }
  }

  /// Adds to history what iOS has delivered since the last scheduling, so the
  /// calendar doesn't list it as missed. Safe to repeat.
  static Future<void> recordDeliveries() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      await _recordDeliveries(prefs, DateTime.now());
    } catch (e, st) {
      AppLog.log('time', 'recording iOS deliveries failed: $e\n$st');
    }
  }

  // iOS does not say what it delivered, so it is worked out from what was
  // scheduled last time.
  static Future<void> _recordDeliveries(
    SharedPreferences prefs,
    DateTime now,
  ) => TriggerHistoryStore().add(_delivered(prefs.getString(_historyKey), now));

  static Future<void> _sync(List<Reminder> reminders) async {
    final now = DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    await _recordDeliveries(prefs, now);
    final done = deliveredOneTimes(
      _decodeDue(prefs.getString(_oneTimeKey)),
      reminders,
      now,
    );
    var current = reminders;
    if (done.isNotEmpty) {
      current = await ReminderStore().update(
        (all) => [
          for (final r in all)
            if (done[r.id] case final at?)
              r.copyWith(enabled: false, lastTriggeredAt: at)
            else
              r,
        ],
      );
      AppLog.log('time', 'one-time reminders delivered: ${done.length}');
    }

    final plan = planTimeNotifications(current, now);
    final notifications = NotificationService.instance;
    final planned = {for (final p in plan) NotificationService.idFor(p.key)};
    final stale = {
      for (final id in prefs.getStringList(_plannedKey) ?? const <String>[])
        int.parse(id),
    }.difference(planned);
    // Saved first, so a failure below cannot leave a notification untracked.
    await prefs.setStringList(_plannedKey, [
      for (final id in {...planned, ...stale}) '$id',
    ]);
    await notifications.cancelPending(stale);
    for (final p in plan) {
      await notifications.schedulePlanned(p);
    }
    await prefs.setStringList(_plannedKey, [for (final id in planned) '$id']);
    await prefs.setString(
      _oneTimeKey,
      jsonEncode({
        for (final p in plan)
          if (!p.reminder.repeat)
            p.reminder.id: {
              'definition': p.reminder.definitionKey,
              'at': p.at.millisecondsSinceEpoch,
            },
      }),
    );
    await prefs.setString(
      _historyKey,
      jsonEncode([
        for (final p in plan)
          {
            ...TriggerRecord(
              id: p.reminder.id,
              title: p.reminder.title,
              delivery: p.reminder.delivery,
              at: p.at,
            ).toJson(),
            'repeat': p.repeat.name,
          },
      ]),
    );
    AppLog.log('time', 'scheduled ${plan.length} notification(s) with iOS');
  }

  static List<TriggerRecord> _delivered(String? raw, DateTime now) {
    if (raw == null) return const [];
    try {
      return [
        for (final e in jsonDecode(raw) as List)
          for (final at in deliveryTimes(
            TriggerRecord.fromJson(e as Map<String, dynamic>).at,
            PlanRepeat.values.byName(e['repeat'] as String),
            now,
          ))
            TriggerRecord.fromJson({...e, 'at': at.millisecondsSinceEpoch}),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Definitions stored by older versions include the reminder's sound.
  static String _withoutSound(String definition) => jsonEncode(
    (jsonDecode(definition) as Map<String, dynamic>)..remove('sound'),
  );

  static Map<String, OneTimeDue> _decodeDue(String? raw) {
    if (raw == null) return {};
    try {
      return (jsonDecode(raw) as Map<String, dynamic>).map(
        (id, v) => MapEntry(id, (
          definition: _withoutSound((v as Map)['definition'] as String),
          at: DateTime.fromMillisecondsSinceEpoch(v['at'] as int),
        )),
      );
    } catch (_) {
      return {};
    }
  }
}
