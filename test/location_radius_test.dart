import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/models/activity.dart';
import 'package:remind_me/models/condition.dart';
import 'package:remind_me/models/reminder.dart';

Reminder _saved(double radius, {double? placeRadius}) => Reminder.fromJson(
  Reminder(
    id: '1',
    title: 't',
    conditions: [
      LocationCondition(
        latitude: 19.07969,
        longitude: 72.90927,
        radiusMeters: radius,
        trigger: LocationTrigger.leave,
        label: 'R Odeon Mall',
      ),
    ],
    activity: placeRadius == null
        ? null
        : ActivityPlan(
            kind: ActivityKind.workout,
            place: LocationCondition(
              latitude: 1,
              longitude: 2,
              radiusMeters: placeRadius,
            ),
          ),
  ).toJson(),
);

void main() {
  test('a trigger saved with a smaller radius is raised to the minimum', () {
    final place = _saved(140).locationConditions.single;
    expect(place.radiusMeters, minTriggerRadius);
    expect(place.describe(), 'Away from 200 m of R Odeon Mall');
    // The OS geofence is registered with the same radius.
    expect(place.geofenceKey, 'g_19.07969_72.90927_200');
    // The rest of the place is kept.
    expect(place.trigger, LocationTrigger.leave);
    expect((place.latitude, place.longitude), (19.07969, 72.90927));
  });

  test('larger radii are kept', () {
    expect(_saved(200).locationConditions.single.radiusMeters, 200);
    expect(_saved(350).locationConditions.single.radiusMeters, 350);
  });

  test('a raised radius stays the same when saved again', () {
    final once = _saved(150);
    final again = Reminder.fromJson(once.toJson());
    expect(again.definitionKey, once.definitionKey);
  });

  test('workout places and drive destinations keep their radius', () {
    final r = _saved(300, placeRadius: 50);
    expect(r.activity!.place.radiusMeters, 50);
  });
}
