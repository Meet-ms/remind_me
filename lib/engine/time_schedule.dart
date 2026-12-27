import '../models/condition.dart';
import '../models/reminder.dart';

/// iOS keeps at most 64 pending notifications; a few are left for snoozes.
const maxPlannedNotifications = 60;

/// Android: at most this many alarms are planned at once, since the alarm
/// plugin re-arms every one of them each time the app starts.
const maxPlannedAlarms = 40;

/// Android: repeating alarms are planned this many days ahead, one alarm per
/// ring. The plan is topped up as they go off, so this only matters while
/// nothing runs to top it up.
const alarmPlanDays = 8;

const _maxPerReminder = 20;
const _horizonDays = 31;

/// How far ahead [nextTimeWake] looks; every weekday comes up in it.
const _wakeHorizonDays = 7;

enum PlanRepeat { none, daily, weekly }

/// A notification or alarm to hand to the OS ahead of time.
class PlannedDelivery {
  const PlannedDelivery(this.reminder, this.at, this.repeat);

  final Reminder reminder;

  /// Local time of the first delivery.
  final DateTime at;
  final PlanRepeat repeat;

  /// Stable across re-planning, so an unchanged notification keeps its id.
  String get key => switch (repeat) {
    PlanRepeat.none =>
      'time:${reminder.id}:${at.millisecondsSinceEpoch ~/ 60000}',
    PlanRepeat.daily => 'time:${reminder.id}:daily',
    PlanRepeat.weekly => 'time:${reminder.id}:weekly${at.weekday}',
  };
}

/// Plans the notifications for enabled time-only [reminders] after [now].
/// Repeating ones come first because they never run out, then one-shots by
/// time, up to [limit].
List<PlannedDelivery> planTimeNotifications(
  Iterable<Reminder> reminders,
  DateTime now, {
  int limit = maxPlannedNotifications,
}) {
  final repeating = <PlannedDelivery>[];
  final single = <PlannedDelivery>[];
  for (final r in reminders.where((r) => r.enabled && r.isTimeOnly)) {
    final only = r.conditions.length == 1
        ? r.conditions.single as TimeCondition
        : null;
    if (r.repeat && only != null && only.date == null) {
      repeating.addAll(_repeating(r, only, now));
    } else {
      single.addAll(
        upcomingStarts(r, now)
            .take(r.repeat ? _maxPerReminder : 1)
            .map((t) => PlannedDelivery(r, t, PlanRepeat.none)),
      );
    }
  }
  single.sort((a, b) => a.at.compareTo(b.at));
  return [...repeating, ...single].take(limit).toList();
}

/// Android: plans the alarms of enabled time-only [reminders] after [now],
/// one per ring, as the alarm plugin doesn't repeat them. Each reminder's next
/// ring is planned however far away it is; repeating ones add the rings of the
/// next [alarmPlanDays] days. Soonest first, up to [limit].
List<PlannedDelivery> planTimeAlarms(
  Iterable<Reminder> reminders,
  DateTime now, {
  int limit = maxPlannedAlarms,
}) {
  final until = now.add(const Duration(days: alarmPlanDays));
  final plan = [
    for (final r in reminders.where((r) => r.enabled && r.isTimeOnly))
      for (final (i, t) in upcomingStarts(
        r,
        now,
      ).take(r.repeat ? _maxPerReminder : 1).indexed)
        if (i == 0 || !t.isAfter(until)) PlannedDelivery(r, t, PlanRepeat.none),
  ]..sort((a, b) => a.at.compareTo(b.at));
  return plan.take(limit).toList();
}

/// Android: the next moment after [now] at which a time trigger of an enabled
/// reminder starts, among the reminders the OS does not deliver by itself:
/// those that combine time with other triggers, and time-only ones that could
/// not be [handedOver] to it. The monitoring service has the system wake it
/// then, as Android pauses it while the phone sleeps. Null if no time trigger
/// starts within a week, or on its date.
DateTime? nextTimeWake(
  Iterable<Reminder> reminders,
  DateTime now, {
  Set<String> handedOver = const {},
}) {
  DateTime? next;
  for (final r in reminders) {
    if (!r.enabled || (r.isTimeOnly && handedOver.contains(r.id))) continue;
    for (final c in r.conditions.whereType<TimeCondition>()) {
      final t = _nextStart(c, now);
      if (t != null && (next == null || t.isBefore(next))) next = t;
    }
  }
  return next;
}

/// The first moment after [now] at which [c] goes from false to true.
DateTime? _nextStart(TimeCondition c, DateTime now) {
  bool satisfied(DateTime t) => c.isSatisfied(SensorSnapshot(now: t));
  final date = c.date;
  final first = date ?? now;
  for (var d = 0; d <= (date == null ? _wakeHorizonDays : 0); d++) {
    final t = DateTime(
      first.year,
      first.month,
      first.day + d,
      0,
      c.startMinutes,
    );
    if (t.isAfter(now) &&
        satisfied(t) &&
        !satisfied(t.subtract(const Duration(minutes: 1)))) {
      return t;
    }
  }
  return null;
}

Iterable<PlannedDelivery> _repeating(
  Reminder r,
  TimeCondition c,
  DateTime now,
) sync* {
  final everyDay = c.weekdays.isEmpty || c.weekdays.length == 7;
  final pending = {...c.weekdays};
  for (var d = 0; d <= 7; d++) {
    final t = DateTime(now.year, now.month, now.day + d, 0, c.startMinutes);
    if (!t.isAfter(now)) continue;
    if (everyDay) {
      yield PlannedDelivery(r, t, PlanRepeat.daily);
      return;
    }
    if (pending.remove(t.weekday)) {
      yield PlannedDelivery(r, t, PlanRepeat.weekly);
    }
  }
}

/// The moments after [now] at which the time-only reminder [r] turns true, in
/// order. Covers about a month, plus any specific dates.
List<DateTime> upcomingStarts(Reminder r, DateTime now) {
  final candidates = <DateTime>{};
  for (final c in r.conditions.cast<TimeCondition>()) {
    final date = c.date;
    final first = date ?? now;
    for (var d = 0; d <= (date == null ? _horizonDays : 0); d++) {
      candidates.add(
        DateTime(first.year, first.month, first.day + d, 0, c.startMinutes),
      );
    }
  }
  return candidates.where((t) => t.isAfter(now) && turnsTrueAt(r, t)).toList()
    ..sort();
}

/// The latest moment up to [now] at which the time-only reminder [r] went
/// from false to true, within the last two days: the start of the time it is
/// due, while it is true.
DateTime? lastStart(Reminder r, DateTime now) {
  DateTime? last;
  for (final c in r.conditions.cast<TimeCondition>()) {
    final date = c.date;
    for (var d = -2; d <= 0; d++) {
      final day = date ?? now;
      final t = DateTime(day.year, day.month, day.day + d, 0, c.startMinutes);
      if (!t.isAfter(now) &&
          (last == null || t.isAfter(last)) &&
          turnsTrueAt(r, t)) {
        last = t;
      }
    }
  }
  return last;
}

/// Whether the time-only reminder [r] goes from false to true at [t].
bool turnsTrueAt(Reminder r, DateTime t) {
  bool satisfied(DateTime t) => r.evaluate(SensorSnapshot(now: t));
  return satisfied(t) && !satisfied(t.subtract(const Duration(minutes: 1)));
}

/// The moments up to [now] at which a notification first due at [first] has
/// been delivered.
Iterable<DateTime> deliveryTimes(
  DateTime first,
  PlanRepeat repeat,
  DateTime now,
) sync* {
  final step = switch (repeat) {
    PlanRepeat.none => 0,
    PlanRepeat.daily => 1,
    PlanRepeat.weekly => 7,
  };
  var t = first;
  while (!t.isAfter(now)) {
    yield t;
    if (step == 0) return;
    // Calendar days, so the time of day survives daylight saving.
    t = DateTime(t.year, t.month, t.day + step, t.hour, t.minute);
  }
}

/// When a one-time reminder's notification is due, and for which version of
/// the reminder it was planned.
typedef OneTimeDue = ({String definition, DateTime at});

/// Which enabled one-time [reminders] had their notification delivered by
/// [now], and when. Reminders edited since they were planned don't count.
Map<String, DateTime> deliveredOneTimes(
  Map<String, OneTimeDue> due,
  Iterable<Reminder> reminders,
  DateTime now,
) => {
  for (final r in reminders)
    if (r.enabled && !r.repeat && r.isTimeOnly)
      if (due[r.id] case final d?
          when d.definition == r.definitionKey && !d.at.isAfter(now))
        r.id: d.at,
};
