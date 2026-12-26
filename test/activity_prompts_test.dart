import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/engine/activity_prompts.dart';
import 'package:remind_me/models/activity.dart';
import 'package:remind_me/models/condition.dart';
import 'package:remind_me/models/reminder.dart';

const _gym = LocationCondition(latitude: 18.52, longitude: 73.85, label: 'Gym');
const _sevenAm = TimeCondition(startMinutes: 7 * 60);
const _battery = BatteryCondition();
final _now = DateTime(2026, 12, 26, 8);

Reminder _r({
  String id = '1',
  List<Condition> conditions = const [_sevenAm],
  ActivityKind? kind = ActivityKind.workout,
  bool enabled = true,
  DateTime? lastTriggeredAt,
}) => Reminder(
  id: id,
  title: 'Gym',
  conditions: conditions,
  enabled: enabled,
  lastTriggeredAt: lastTriggeredAt,
  activity: kind == null ? null : ActivityPlan(kind: kind, place: _gym),
);

SensorSnapshot _at(double lat, double lon, {DateTime? now}) =>
    SensorSnapshot(now: now ?? _now, latitude: lat, longitude: lon);

void main() {
  group('watchesWorkoutPlace', () {
    test('while a workout reminder is on', () {
      expect(watchesWorkoutPlace(_r(), _now), isTrue);
    });

    test('not for drives or reminders without an activity', () {
      expect(watchesWorkoutPlace(_r(kind: ActivityKind.drive), _now), isFalse);
      expect(watchesWorkoutPlace(_r(kind: null), _now), isFalse);
    });

    test('for the window after a one-time reminder switched itself off', () {
      final off = _r(
        enabled: false,
        lastTriggeredAt: _now.subtract(const Duration(hours: 1)),
      );
      expect(watchesWorkoutPlace(off, _now), isTrue);
      expect(watchesWorkoutPlace(off, _now.add(workoutPromptWindow)), isFalse);
      expect(watchesWorkoutPlace(_r(enabled: false), _now), isFalse);
    });
  });

  group('workoutPromptArmed with a time trigger', () {
    final wentOff = _now.subtract(const Duration(hours: 1));

    test('arms after it went off, within the window', () {
      expect(workoutPromptArmed(_r(), now: _now, wentOffAt: wentOff), isTrue);
      expect(
        workoutPromptArmed(
          _r(),
          now: wentOff.add(workoutPromptWindow),
          wentOffAt: wentOff,
        ),
        isTrue,
      );
    });

    test('not before it went off, nor once the window is over', () {
      expect(workoutPromptArmed(_r(), now: _now), isFalse);
      expect(
        workoutPromptArmed(
          _r(),
          now: wentOff.add(workoutPromptWindow + const Duration(minutes: 1)),
          wentOffAt: wentOff,
        ),
        isFalse,
      );
    });

    test('offers once each time it goes off', () {
      expect(
        workoutPromptArmed(
          _r(),
          now: _now,
          wentOffAt: wentOff,
          lastPromptAt: wentOff.add(const Duration(minutes: 30)),
        ),
        isFalse,
      );
      // Went off again since the last offer.
      expect(
        workoutPromptArmed(
          _r(),
          now: _now,
          wentOffAt: wentOff,
          lastPromptAt: wentOff.subtract(const Duration(days: 1)),
        ),
        isTrue,
      );
    });

    test('still arms after a one-time reminder switched itself off', () {
      expect(
        workoutPromptArmed(_r(enabled: false), now: _now, wentOffAt: wentOff),
        isTrue,
      );
    });

    test('a went-off time far ahead of the clock does not count', () {
      expect(
        workoutPromptArmed(
          _r(),
          now: _now,
          wentOffAt: _now.add(const Duration(hours: 1)),
        ),
        isFalse,
      );
    });
  });

  group('workoutPromptArmed without a time trigger', () {
    final noTime = _r(conditions: const [_battery]);

    test('arms on any arrival while on, once a day', () {
      expect(workoutPromptArmed(noTime, now: _now), isTrue);
      expect(
        workoutPromptArmed(
          noTime,
          now: _now,
          lastPromptAt: _now.subtract(const Duration(hours: 2)),
        ),
        isFalse,
      );
      expect(
        workoutPromptArmed(
          noTime,
          now: _now,
          lastPromptAt: DateTime(2026, 12, 25, 23, 59),
        ),
        isTrue,
      );
    });

    test('not while off', () {
      final off = _r(conditions: const [_battery], enabled: false);
      expect(workoutPromptArmed(off, now: _now), isFalse);
    });

    test('a reminder with no triggers at all counts as without time', () {
      expect(workoutPromptArmed(_r(conditions: const []), now: _now), isTrue);
    });
  });

  test('drives never arm the arrival prompt', () {
    final drive = _r(kind: ActivityKind.drive);
    expect(workoutPromptArmed(drive, now: _now, wentOffAt: _now), isFalse);
  });

  group('isAtPlace', () {
    test('uses the geofence state of the place when there is one', () {
      expect(
        isAtPlace(
          _gym,
          SensorSnapshot(now: _now, geofenceInside: {_gym.geofenceKey: true}),
        ),
        isTrue,
      );
      expect(
        isAtPlace(
          _gym,
          SensorSnapshot(now: _now, geofenceInside: {_gym.geofenceKey: false}),
        ),
        isFalse,
      );
    });

    test('uses the position otherwise', () {
      expect(isAtPlace(_gym, _at(18.5201, 73.8501)), isTrue);
      expect(isAtPlace(_gym, _at(18.60, 73.85)), isFalse);
    });

    test('an unknown position is not at the place', () {
      expect(isAtPlace(_gym, SensorSnapshot(now: _now)), isFalse);
    });

    test('a place saved as "leave" still means being there', () {
      const leaving = LocationCondition(
        latitude: 18.52,
        longitude: 73.85,
        trigger: LocationTrigger.leave,
      );
      expect(isAtPlace(leaving, _at(18.52, 73.85)), isTrue);
    });
  });

  test('dueWorkoutPrompts lists armed reminders at their place', () {
    final wentOff = {
      'a': _now.subtract(const Duration(minutes: 20)),
      'b': _now.subtract(const Duration(minutes: 20)),
    };
    final reminders = [
      _r(id: 'a'),
      _r(id: 'b'),
      _r(id: 'c'), // Hasn't gone off.
      _r(id: 'd', kind: null),
    ];
    final due = dueWorkoutPrompts(
      reminders,
      _at(18.52, 73.85),
      wentOff: wentOff,
      prompted: {'b': _now.subtract(const Duration(minutes: 5))},
    );
    expect(due.map((r) => r.id), ['a']);
    expect(
      dueWorkoutPrompts(
        reminders,
        _at(19.0, 73.85),
        wentOff: wentOff,
        prompted: const {},
      ),
      isEmpty,
    );
  });
}
