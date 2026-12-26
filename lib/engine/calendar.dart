import '../models/condition.dart';
import '../models/reminder.dart';
import '../models/tracked_session.dart';
import '../models/trigger_record.dart';
import 'time_schedule.dart';

/// How long after a time window ends a delivery still counts for it: the
/// delivery is recorded once it has been shown, a little after the check
/// that found the reminder due.
const deliveryLag = Duration(minutes: 5);

/// What a calendar entry stands for.
enum EntryKind {
  /// It went off at [CalendarEntry.at].
  wentOff,

  /// Its time trigger came up at [CalendarEntry.at] and the time it allowed
  /// is over, but it didn't go off.
  missed,

  /// Its time trigger comes up at [CalendarEntry.at], or came up and it can
  /// still go off.
  scheduled,

  /// Active with no set time: a location, Wi-Fi or battery trigger can set it
  /// off at any moment of the day.
  anyTime,

  /// A workout or drive was tracked from [CalendarEntry.at] (see
  /// [CalendarEntry.session]).
  tracked,
}

/// Something shown on a calendar day.
class CalendarEntry {
  const CalendarEntry({
    required this.title,
    required this.delivery,
    required this.kind,
    this.at,
    this.conditional = false,
    this.triggers = '',
    this.reminder,
    this.session,
  });

  final String title;
  final Delivery delivery;
  final EntryKind kind;

  /// Null for [EntryKind.anyTime].
  final DateTime? at;

  /// Other triggers must also match at [at] for it to go off.
  final bool conditional;

  /// What sets off an [EntryKind.anyTime] entry, such as "Charging".
  final String triggers;

  /// The reminder behind the entry; null for history.
  final Reminder? reminder;

  /// The session of an [EntryKind.tracked] entry.
  final SessionSummary? session;

  /// True for what happened, or didn't, on a day that is over or earlier
  /// today.
  bool get isPast =>
      kind == EntryKind.wentOff ||
      kind == EntryKind.missed ||
      kind == EntryKind.tracked;
}

/// A span in which the time triggers of a reminder hold: from [start], when
/// they turn true, until [end].
typedef TimeWindow = ({DateTime start, DateTime end});

/// What happened on [day] and what is due or can happen then: any-time
/// entries first, then the rest in time order.
///
/// - Today and later days list the times still to come of every enabled
///   reminder. A one-time reminder only has its next time.
/// - Today also lists an any-time entry for each enabled reminder that a
///   location, Wi-Fi or battery trigger can set off outside its times. Later
///   days don't, as nothing says on which day that will happen.
/// - Every day lists what went off, from [history].
/// - A time that came up with no delivery is listed as missed once the time
///   it allows is over, and as scheduled while it can still go off. Only
///   times from [recordedSince] (from when [history] is complete) and from
///   when the reminder was last switched on count, and none if
///   [recordedSince] is null. They are worked out from the reminder's current
///   triggers, so deleted reminders have none.
/// - Every day lists the workouts and drives tracked from it ([sessions]).
List<CalendarEntry> entriesOn(
  DateTime day, {
  required Iterable<Reminder> reminders,
  required Iterable<TriggerRecord> history,
  required DateTime now,
  DateTime? recordedSince,
  Iterable<SessionSummary> sessions = const [],
}) {
  final dayStart = DateTime(day.year, day.month, day.day);
  final dayEnd = DateTime(day.year, day.month, day.day + 1);
  bool onDay(DateTime t) => !t.isBefore(dayStart) && t.isBefore(dayEnd);

  final deliveries = <String, List<DateTime>>{};
  final entries = <CalendarEntry>[];
  for (final h in history) {
    // A delivery just after midnight may belong to the day before.
    if (!h.at.isBefore(dayStart) && h.at.isBefore(dayEnd.add(deliveryLag))) {
      (deliveries[h.id] ??= []).add(h.at);
    }
    if (onDay(h.at)) {
      entries.add(
        CalendarEntry(
          title: h.title,
          delivery: h.delivery,
          kind: EntryKind.wentOff,
          at: h.at,
        ),
      );
    }
  }

  for (final r in reminders.where((r) => r.enabled)) {
    CalendarEntry entry(EntryKind kind, {DateTime? at, String triggers = ''}) =>
        CalendarEntry(
          title: r.title,
          delivery: r.delivery,
          kind: kind,
          at: at,
          conditional: kind != EntryKind.anyTime && _needsOthers(r),
          triggers: triggers,
          reminder: r,
        );

    if (onDay(now) && goesOffAnyTime(r)) {
      entries.add(entry(EntryKind.anyTime, triggers: _otherTriggers(r)));
    }

    final windows = timeWindowsOn(r, day);
    if (windows.isEmpty) continue;
    final next = r.repeat ? null : _nextStart(r, now);
    final judgedFrom = _latest(recordedSince, r.activeSince);
    final delivered = deliveries[r.id] ?? const [];
    for (final w in windows) {
      if (w.start.isAfter(now)) {
        if (r.repeat || w.start == next) {
          entries.add(entry(EntryKind.scheduled, at: w.start));
        }
        continue;
      }
      if (judgedFrom == null || w.start.isBefore(judgedFrom)) continue;
      final wentOff = delivered.any(
        (t) => !t.isBefore(w.start) && t.isBefore(w.end.add(deliveryLag)),
      );
      if (wentOff) continue;
      final over = !w.end.isAfter(now);
      entries.add(
        entry(over ? EntryKind.missed : EntryKind.scheduled, at: w.start),
      );
    }
  }

  for (final s in sessions) {
    if (onDay(s.startedAt)) {
      entries.add(
        CalendarEntry(
          title: s.title,
          delivery: Delivery.notification,
          kind: EntryKind.tracked,
          at: s.startedAt,
          session: s,
        ),
      );
    }
  }

  return entries..sort(_byTime);
}

/// Any-time entries first, then by time; by title within either, so the
/// order stays put between rebuilds.
int _byTime(CalendarEntry a, CalendarEntry b) {
  final byTime = switch ((a.at, b.at)) {
    (null, null) => 0,
    (null, _) => -1,
    (_, null) => 1,
    (final x?, final y?) => x.compareTo(y),
  };
  return byTime != 0 ? byTime : a.title.compareTo(b.title);
}

/// True if a location, Wi-Fi or battery trigger can set [r] off without a
/// time trigger coming up.
bool goesOffAnyTime(Reminder r) =>
    r.conditions.any((c) => c is! TimeCondition) &&
    (r.combinator == Combinator.any ||
        !r.conditions.any((c) => c is TimeCondition));

/// Its times only count if other triggers also match.
bool _needsOthers(Reminder r) =>
    !r.isTimeOnly && r.combinator == Combinator.all;

String _otherTriggers(Reminder r) => r.conditions
    .where((c) => c is! TimeCondition)
    .map((c) => c.describe())
    .join(r.combinator == Combinator.all ? ' and ' : ' or ');

DateTime? _nextStart(Reminder r, DateTime now) {
  final times = r.conditions.whereType<TimeCondition>().toList();
  if (times.isEmpty) return null;
  return upcomingStarts(r.copyWith(conditions: times), now).firstOrNull;
}

DateTime? _latest(DateTime? a, DateTime? b) {
  if (a == null) return b;
  if (b == null) return a;
  return a.isAfter(b) ? a : b;
}

/// The spans of [day] in which the time triggers of [r] hold, in order,
/// whether or not [r] is enabled. Each ends when they stop holding, or at
/// midnight.
List<TimeWindow> timeWindowsOn(Reminder r, DateTime day) {
  final times = r.conditions.whereType<TimeCondition>().toList();
  if (times.isEmpty) return const [];
  final timePart = r.copyWith(conditions: times);
  final dayEnd = DateTime(day.year, day.month, day.day + 1);
  final starts = {
    for (final c in times)
      DateTime(day.year, day.month, day.day, 0, c.startMinutes),
  }.where((t) => turnsTrueAt(timePart, t)).toList()..sort();
  // The triggers only stop holding when one of their spans ends.
  final ends = {
    for (final c in times)
      if (c.endMinutes case final end?)
        DateTime(day.year, day.month, day.day, 0, end + 1),
  }.where((t) => t.isBefore(dayEnd)).toList()..sort();
  bool holds(DateTime t) => timePart.evaluate(SensorSnapshot(now: t));
  return [
    for (final s in starts)
      (
        start: s,
        end: ends.firstWhere(
          (t) => t.isAfter(s) && !holds(t),
          orElse: () => dayEnd,
        ),
      ),
  ];
}
