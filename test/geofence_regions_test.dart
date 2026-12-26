import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/engine/activity_prompts.dart';
import 'package:remind_me/models/activity.dart';
import 'package:remind_me/models/condition.dart';
import 'package:remind_me/models/reminder.dart';
import 'package:remind_me/services/geofence_service.dart';

const _home = LocationCondition(latitude: 1, longitude: 2, label: 'Home');
const _gym = LocationCondition(latitude: 3, longitude: 4, label: 'Gym');
final _now = DateTime(2026, 12, 26, 8);

Reminder _r(
  String id, {
  List<Condition> conditions = const [],
  ActivityKind? kind,
  bool enabled = true,
  DateTime? lastTriggeredAt,
}) => Reminder(
  id: id,
  title: id,
  conditions: conditions,
  enabled: enabled,
  lastTriggeredAt: lastTriggeredAt,
  activity: kind == null ? null : ActivityPlan(kind: kind, place: _gym),
);

void main() {
  test('triggers are watched only while their reminder is on', () {
    final regions = GeofenceService.triggerRegions([
      _r('a', conditions: const [_home]),
      _r('b', conditions: const [_gym], enabled: false),
    ]);
    expect(regions.keys, [_home.geofenceKey]);
  });

  test('a workout place is watched as well, not a destination', () {
    final workout = GeofenceService.desired([
      _r('a', kind: ActivityKind.workout),
    ], now: _now);
    expect(workout.keys, [_gym.geofenceKey]);
    final drive = GeofenceService.desired([
      _r('a', kind: ActivityKind.drive),
    ], now: _now);
    expect(drive, isEmpty);
  });

  test('a workout place is not a trigger', () {
    final regions = GeofenceService.triggerRegions([
      _r('a', kind: ActivityKind.workout),
    ]);
    expect(regions, isEmpty);
  });

  test('a one-time workout reminder that went off keeps its place for a '
      'while', () {
    final wentOff = _r(
      'a',
      kind: ActivityKind.workout,
      enabled: false,
      lastTriggeredAt: _now.subtract(const Duration(hours: 1)),
    );
    expect(GeofenceService.desired([wentOff], now: _now), hasLength(1));
    expect(
      GeofenceService.desired([wentOff], now: _now.add(workoutPromptWindow)),
      isEmpty,
    );
  });

  test('a place used twice is watched once', () {
    final regions = GeofenceService.desired([
      _r('a', kind: ActivityKind.workout),
      _r('b', kind: ActivityKind.workout),
    ], now: _now);
    expect(regions, hasLength(1));
  });
}
