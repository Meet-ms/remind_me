import '../models/activity.dart';
import '../models/condition.dart';
import '../models/reminder.dart';

/// How long after a workout reminder goes off arriving at its place still
/// offers to track the workout.
const workoutPromptWindow = Duration(hours: 3);

bool _isWorkout(Reminder r) => r.activity?.kind == ActivityKind.workout;

bool _hasTime(Reminder r) => r.conditions.any((c) => c is TimeCondition);

/// Whether [at] was at most [workoutPromptWindow] before [now]. A time a
/// little ahead of [now] counts, in case the clock was set back.
bool _recent(DateTime? at, DateTime now) {
  if (at == null) return false;
  final ago = now.difference(at);
  return ago <= workoutPromptWindow && ago > const Duration(minutes: -5);
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Whether the OS should report arriving at the workout place of [r]: while
/// it is on, and for [workoutPromptWindow] after it last went off, since a
/// one-time reminder switches itself off then.
bool watchesWorkoutPlace(Reminder r, DateTime now) =>
    _isWorkout(r) && (r.enabled || _recent(r.lastTriggeredAt, now));

/// Whether being at the workout place of [r] at [now] offers to track the
/// workout:
/// - With a time trigger: within [workoutPromptWindow] after it went off
///   ([wentOffAt]), once each time it goes off.
/// - Without one: while it is on, at most once a day.
///
/// [lastPromptAt] is when it last offered.
bool workoutPromptArmed(
  Reminder r, {
  required DateTime now,
  DateTime? wentOffAt,
  DateTime? lastPromptAt,
}) {
  if (!_isWorkout(r)) return false;
  if (_hasTime(r)) {
    if (!_recent(wentOffAt, now)) return false;
    return lastPromptAt == null || lastPromptAt.isBefore(wentOffAt!);
  }
  return r.enabled && (lastPromptAt == null || !_sameDay(lastPromptAt, now));
}

/// Whether [snapshot] puts the phone at [place]. Unknown counts as no.
bool isAtPlace(LocationCondition place, SensorSnapshot snapshot) =>
    LocationCondition(
      latitude: place.latitude,
      longitude: place.longitude,
      radiusMeters: place.radiusMeters,
    ).isSatisfied(snapshot);

/// The workout reminders that should offer to track now: armed (see
/// [workoutPromptArmed]) and at their place according to [snapshot].
/// [wentOff] and [prompted] hold, by reminder id, when each last went off
/// and last offered.
List<Reminder> dueWorkoutPrompts(
  Iterable<Reminder> reminders,
  SensorSnapshot snapshot, {
  required Map<String, DateTime> wentOff,
  required Map<String, DateTime> prompted,
}) => [
  for (final r in reminders)
    if (workoutPromptArmed(
          r,
          now: snapshot.now,
          wentOffAt: wentOff[r.id],
          lastPromptAt: prompted[r.id],
        ) &&
        isAtPlace(r.activity!.place, snapshot))
      r,
];
