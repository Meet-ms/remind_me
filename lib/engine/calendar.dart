import '../models/condition.dart';
import '../models/reminder.dart';
import '../models/trigger_record.dart';
import 'time_schedule.dart';

/// Something shown on a calendar day.
class CalendarEntry {
  const CalendarEntry({
    required this.title,
    required this.delivery,
    required this.at,
    this.delivered = false,
    this.conditional = false,
    this.reminder,
  });

  final String title;
  final Delivery delivery;
  final DateTime at;

  /// True for history, false for something still to come.
  final bool delivered;

  /// Other triggers must also match at [at] for it to go off.
  final bool conditional;

  /// The reminder behind an upcoming entry.
  final Reminder? reminder;
}

/// What happened and what is due on [day], in time order. Only time triggers
/// have known dates, so other upcoming triggers can't be listed.
List<CalendarEntry> entriesOn(
  DateTime day, {
  required Iterable<Reminder> reminders,
  required Iterable<TriggerRecord> history,
  required DateTime now,
}) {
  bool sameDay(DateTime t) =>
      t.year == day.year && t.month == day.month && t.day == day.day;

  return [
    for (final h in history)
      if (sameDay(h.at))
        CalendarEntry(
          title: h.title,
          delivery: h.delivery,
          at: h.at,
          delivered: true,
        ),
    for (final r in reminders)
      for (final t in upcomingOn(r, day, now))
        CalendarEntry(
          title: r.title,
          delivery: r.delivery,
          at: t,
          conditional: !r.isTimeOnly && r.combinator == Combinator.all,
          reminder: r,
        ),
  ]..sort((a, b) => a.at.compareTo(b.at));
}

/// The times after [now] on [day] at which the time triggers of [r] turn true.
/// A one-time reminder only has its next one.
List<DateTime> upcomingOn(Reminder r, DateTime day, DateTime now) {
  final times = r.conditions.whereType<TimeCondition>().toList();
  if (!r.enabled || times.isEmpty) return const [];
  final timePart = r.copyWith(conditions: times);
  final starts = {
    for (final c in times)
      DateTime(day.year, day.month, day.day, 0, c.startMinutes),
  }.where((t) => t.isAfter(now) && turnsTrueAt(timePart, t)).toList()..sort();
  if (r.repeat || starts.isEmpty) return starts;
  final next = upcomingStarts(timePart, now).firstOrNull;
  return [
    for (final t in starts)
      if (t == next) t,
  ];
}
