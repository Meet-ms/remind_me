import 'package:flutter/foundation.dart';

import '../engine/activity_prompts.dart';
import '../engine/evaluation_log.dart';
import '../engine/reminder_engine.dart';
import '../engine/reminder_order.dart';
import '../models/activity.dart';
import '../models/condition.dart';
import '../models/reminder.dart';
import '../models/tracked_session.dart';
import '../models/trigger_record.dart';
import 'alarm_service.dart';
import 'app_log.dart';
import 'geofence_service.dart';
import 'notification_service.dart';
import 'reminder_store.dart';
import 'sensor_service.dart';
import 'session_store.dart';
import 'time_scheduler.dart';
import 'tracking_prefs.dart';
import 'trigger_history_store.dart';

bool get _isIos => defaultTargetPlatform == TargetPlatform.iOS;

/// Whether the OS delivered [r] by itself (see [TimeScheduler]), so
/// delivering it here would show it twice. iOS is handed every time-only
/// reminder; on Android, [byOs] names those it delivered this time (see
/// [TimeScheduler.deliveredByOs]), as one Android refused is delivered here.
bool isDeliveredByOs(Reminder r, {Set<String> byOs = const {}}) =>
    r.isTimeOnly && (_isIos || byOs.contains(r.id));

/// iOS may not let an alarm ring with the app closed, so a notification is
/// shown there instead.
Future<void> deliver(Reminder r) => r.delivery == Delivery.alarm && !_isIos
    ? AlarmService.ring(r)
    : NotificationService.instance.show(r);

/// Stops anything still showing or pending for [r] (deleted/disabled), and
/// takes back what was handed to the OS ahead of time.
Future<void> dismissDelivery(Reminder r) async {
  await NotificationService.instance.cancelFor(r.id);
  await TimeScheduler.cancelFor(r.id);
  if (!_isIos) await AlarmService.stop(r.id);
}

Future<void> _lastPass = Future.value();

/// Reads the stored reminders, evaluates them against the current device
/// state and delivers those that triggered. Safe to call from the UI, the
/// background service or a geofence callback. Passes within one isolate run
/// one at a time so a reminder cannot be delivered twice. [reason] says what
/// prompted the pass and is written to the log.
Future<List<Reminder>> runEvaluationPass({String reason = 'unspecified'}) {
  final pass = _lastPass.then((_) => _evaluate(reason));
  _lastPass = pass.then<void>((_) {}, onError: (_) {});
  return pass;
}

Future<List<Reminder>> _evaluate(String reason) async {
  const tag = 'eval';
  final clock = Stopwatch()..start();
  final store = ReminderStore();
  final sensors = SensorService();
  final reminders = await store.load();
  // A one-time workout reminder still offers to track after it went off.
  final now = DateTime.now();
  if (!reminders.any((r) => r.enabled || watchesWorkoutPlace(r, now))) {
    AppLog.log(tag, 'pass ($reason): no enabled reminders');
    return reminders;
  }

  try {
    await GeofenceService.seedUnknown(reminders, sensors);
    final needed = {
      ...SensorService.neededTypes(reminders),
      // Arriving at a workout place is read from the geofence state.
      if (reminders.any((r) => watchesWorkoutPlace(r, now)))
        ConditionType.location,
    };
    final snapshot = await sensors.read(needed);
    final result = evaluateReminders(reminders, snapshot);

    // Re-load right before saving so edits, deletions and toggles made in the
    // UI while sensors were being read are not overwritten; only runtime state
    // is merged in, and only for reminders whose definition is unchanged.
    final before = {for (final r in reminders) r.id: r.definitionKey};
    final evaluated = {for (final r in result.reminders) r.id: r};
    final merged = await store.update(
      (current) => [
        for (final c in current)
          if (evaluated[c.id] case final e?
              when before[c.id] == c.definitionKey)
            c.copyWith(
              lastState: e.lastState,
              lastTriggeredAt: e.lastTriggeredAt,
              enabled: c.enabled && e.enabled,
            )
          else
            c,
      ],
    );
    _logPass(reason, reminders, result, snapshot, needed);

    final byOs = _isIos
        ? const <String>{}
        : await TimeScheduler.deliveredByOs(result.fired, snapshot.now);
    for (final r in result.fired) {
      if (isDeliveredByOs(r, byOs: byOs)) {
        if (!_isIos) {
          AppLog.log(tag, '"${r.title}" was delivered by Android itself');
        }
      } else {
        try {
          await deliver(r);
          AppLog.log(tag, 'delivered "${r.title}" via ${r.delivery.name}');
          await TriggerHistoryStore().add([
            TriggerRecord(
              id: r.id,
              title: r.title,
              delivery: r.delivery,
              at: DateTime.now(),
            ),
          ]);
        } catch (e, st) {
          AppLog.log(tag, 'delivery of "${r.title}" FAILED: $e\n$st');
          rethrow;
        }
      }
      // A notification has its own Track button; an alarm doesn't.
      if (r.activity case final plan?
          when plan.kind == ActivityKind.drive &&
              r.delivery == Delivery.alarm &&
              !_isIos) {
        await _offerTracking(r, plan);
      }
    }
    await _offerWorkoutTracking(merged, snapshot);
    // One-time reminders just disabled themselves; drop their geofences.
    if (result.fired.any((r) => !r.repeat)) {
      await GeofenceService.sync(merged);
    }
    // Tops up reminders planned one by one, and switches off one-time ones
    // the OS delivered.
    await TimeScheduler.sync(merged);
    AppLog.log(tag, 'pass ($reason) done in ${clock.elapsedMilliseconds} ms');
    return merged;
  } catch (e, st) {
    AppLog.log(tag, 'pass ($reason) FAILED: $e\n$st');
    rethrow;
  }
}

/// Offers to track the [plan] of [r]. Never throws: the reminder itself has
/// been delivered.
Future<void> _offerTracking(Reminder r, ActivityPlan plan) async {
  try {
    await NotificationService.instance.showTrackPrompt(
      TrackingRequest.forPlan(plan, reminderId: r.id, title: r.title),
    );
    AppLog.log(
      'eval',
      'offered to track the ${plan.kind.name} of "${r.title}"',
    );
  } catch (e, st) {
    AppLog.log('eval', 'offering to track "${r.title}" FAILED: $e\n$st');
  }
}

/// Offers to track the workout of each reminder whose place [snapshot] puts
/// the phone at, when it may (see [dueWorkoutPrompts]). Nothing is offered
/// while a session is being recorded.
Future<void> _offerWorkoutTracking(
  List<Reminder> reminders,
  SensorSnapshot snapshot,
) async {
  if (!reminders.any((r) => r.activity?.kind == ActivityKind.workout)) return;
  try {
    // So times the OS delivered with the app closed count as going off.
    await TimeScheduler.recordDeliveries();
    final store = ActivityPromptStore();
    final due = dueWorkoutPrompts(
      reminders,
      snapshot,
      wentOff: lastWentOff(reminders, await TriggerHistoryStore().load()),
      prompted: await store.load(),
    );
    if (due.isEmpty) return;
    if (await SessionStore().active() == null) {
      for (final r in due) {
        await _offerTracking(r, r.activity!);
      }
    }
    // Recorded while tracking too, so the offer doesn't come afterwards.
    await store.record(
      [for (final r in due) r.id],
      snapshot.now,
      existing: {for (final r in reminders) r.id},
    );
  } catch (e, st) {
    AppLog.log('eval', 'offering to track workouts FAILED: $e\n$st');
  }
}

/// Routine background ticks are summarised in one line unless something
/// happened, so the log is not flooded every minute.
void _logPass(
  String reason,
  List<Reminder> reminders,
  EvaluationResult result,
  SensorSnapshot snapshot,
  Set<ConditionType> needed,
) {
  const tag = 'eval';
  final enabled = reminders.where((r) => r.enabled).toList();
  final firedIds = {for (final r in result.fired) r.id};
  final after = {for (final r in result.reminders) r.id: r};
  final changed = enabled.any(
    (r) => firedIds.contains(r.id) || after[r.id]?.lastState != r.lastState,
  );

  if (reason == 'service-tick' && !changed) {
    AppLog.log(tag, 'pass ($reason): ${enabled.length} reminders, no change');
    return;
  }
  AppLog.log(
    tag,
    'pass ($reason): ${enabled.length} reminders; '
    '${describeSnapshot(snapshot, needed)}',
  );
  for (final r in enabled) {
    AppLog.log(
      tag,
      describeEvaluation(
        r,
        after[r.id] ?? r,
        snapshot,
        fired: firedIds.contains(r.id),
      ),
    );
  }
}
