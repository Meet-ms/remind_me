import '../models/condition.dart';
import '../models/reminder.dart';

/// iOS keeps at most 64 pending notifications; a few are left for snoozes.
const maxPlannedNotifications = 60;
const _maxPerReminder = 20;
const _horizonDays = 31;

enum PlanRepeat { none, daily, weekly }

/// A notification to hand to iOS ahead of time.
class PlannedNotification {
  const PlannedNotification(this.reminder, this.at, this.repeat);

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
List<PlannedNotification> planTimeNotifications(
  Iterable<Reminder> reminders,
  DateTime now, {
  int limit = maxPlannedNotifications,
}) {
  final repeating = <PlannedNotification>[];
  final single = <PlannedNotification>[];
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
            .map((t) => PlannedNotification(r, t, PlanRepeat.none)),
      );
    }
  }
  single.sort((a, b) => a.at.compareTo(b.at));
  return [...repeating, ...single].take(limit).toList();
}

Iterable<PlannedNotification> _repeating(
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
      yield PlannedNotification(r, t, PlanRepeat.daily);
      return;
    }
    if (pending.remove(t.weekday)) {
      yield PlannedNotification(r, t, PlanRepeat.weekly);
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
