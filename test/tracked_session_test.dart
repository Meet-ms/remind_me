import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/models/activity.dart';
import 'package:remind_me/models/condition.dart';
import 'package:remind_me/models/reminder.dart';
import 'package:remind_me/models/tracked_session.dart';

const _gym = LocationCondition(
  latitude: 18.52,
  longitude: 73.85,
  radiusMeters: 120,
  label: 'Gym',
);
final _t0 = DateTime(2026, 12, 26, 7);

/// Through JSON text and back, as when saved.
Object? _roundTrip(Object json) => jsonDecode(jsonEncode(json));

void main() {
  group('ActivityPlan', () {
    test('round-trips', () {
      const plan = ActivityPlan(kind: ActivityKind.workout, place: _gym);
      final back = ActivityPlan.fromJson(_roundTrip(plan.toJson()))!;
      expect(back.kind, ActivityKind.workout);
      expect(back.place.latitude, 18.52);
      expect(back.place.radiusMeters, 120);
      expect(back.placeName, 'Gym');
    });

    test('a damaged or unknown plan reads as none', () {
      expect(ActivityPlan.fromJson(null), isNull);
      expect(ActivityPlan.fromJson('workout'), isNull);
      expect(ActivityPlan.fromJson({'kind': 'swim', 'place': {}}), isNull);
      expect(ActivityPlan.fromJson({'kind': 'drive'}), isNull);
      expect(
        ActivityPlan.fromJson({
          'kind': 'drive',
          'place': {'type': 'location'},
        }),
        isNull,
      );
    });

    test('a place without a name has a stand-in', () {
      const plan = ActivityPlan(
        kind: ActivityKind.drive,
        place: LocationCondition(latitude: 1, longitude: 2),
      );
      expect(plan.placeName, 'the place');
    });
  });

  group('Reminder with an activity', () {
    Reminder reminder({ActivityPlan? activity}) => Reminder(
      id: '1',
      title: 'Gym',
      conditions: const [TimeCondition(startMinutes: 420)],
      activity: activity,
    );

    test('keeps its plan when saved and loaded', () {
      final r = reminder(
        activity: const ActivityPlan(kind: ActivityKind.workout, place: _gym),
      );
      final back = Reminder.fromJson(
        _roundTrip(r.toJson())! as Map<String, dynamic>,
      );
      expect(back.activity?.kind, ActivityKind.workout);
      expect(back.activity?.place.label, 'Gym');
      expect(back.definitionKey, r.definitionKey);
    });

    test('keeps its plan when switched or copied', () {
      final r = reminder(
        activity: const ActivityPlan(kind: ActivityKind.drive, place: _gym),
      );
      expect(r.switched(false, _t0).activity?.kind, ActivityKind.drive);
      expect(r.copyWith(title: 'Drive').activity?.kind, ActivityKind.drive);
    });

    test('without a plan, saves and keys as before', () {
      final r = reminder();
      expect(r.toJson().containsKey('activity'), isFalse);
      expect(jsonDecode(r.definitionKey), isNot(contains('activity')));
      expect(Reminder.fromJson(r.toJson()).activity, isNull);
    });

    test('a plan changes the definition key', () {
      final with_ = reminder(
        activity: const ActivityPlan(kind: ActivityKind.workout, place: _gym),
      );
      expect(with_.definitionKey, isNot(reminder().definitionKey));
    });

    test('a damaged plan loses the plan, not the reminder', () {
      final json = reminder().toJson()..['activity'] = {'kind': 42};
      final back = Reminder.fromJson(json);
      expect(back.title, 'Gym');
      expect(back.activity, isNull);
    });
  });

  group('TrackPoint', () {
    test('round-trips, with and without speed', () {
      final p = TrackPoint(
        lat: 18.5,
        lon: 73.8,
        time: _t0,
        accuracy: 4.5,
        speed: 3.2,
      );
      final back = TrackPoint.fromJson(_roundTrip(p.toJson()))!;
      expect(back.lat, 18.5);
      expect(back.time, _t0);
      expect(back.accuracy, 4.5);
      expect(back.speed, 3.2);
      final noSpeed = TrackPoint.fromJson([1, 2, 0, 5]);
      expect(noSpeed?.speed, isNull);
      expect(noSpeed?.lat, 1.0);
    });

    test('anything else is not a point', () {
      expect(TrackPoint.fromJson(null), isNull);
      expect(TrackPoint.fromJson([1, 2, 3]), isNull);
      expect(TrackPoint.fromJson(['a', 2, 3, 4]), isNull);
      expect(TrackPoint.fromJson([1, 2, 3.5, 4]), isNull);
    });
  });

  group('TrackingRequest', () {
    test('round-trips with and without a place', () {
      const r = TrackingRequest(
        kind: ActivityKind.drive,
        reminderId: 'r1',
        title: 'Drive to Mum',
        place: _gym,
      );
      final back = TrackingRequest.fromJson(_roundTrip(r.toJson()))!;
      expect(back.kind, ActivityKind.drive);
      expect(back.reminderId, 'r1');
      expect(back.placeName, 'Gym');
      const bare = TrackingRequest(
        kind: ActivityKind.workout,
        reminderId: 'r2',
        title: 'Run',
      );
      final bareBack = TrackingRequest.fromJson(_roundTrip(bare.toJson()))!;
      expect(bareBack.place, isNull);
      expect(bareBack.placeName, '');
    });

    test('is made from a reminder plan', () {
      final r = TrackingRequest.forPlan(
        const ActivityPlan(kind: ActivityKind.workout, place: _gym),
        reminderId: 'r',
        title: 'Gym',
      );
      expect(r.kind, ActivityKind.workout);
      expect(r.place?.label, 'Gym');
    });

    test('an unknown kind or missing fields read as none', () {
      expect(TrackingRequest.fromJson({'kind': 'fly'}), isNull);
      expect(
        TrackingRequest.fromJson({'kind': 'drive', 'reminderId': 'r'}),
        isNull,
      );
      // A damaged place is left out, the request kept.
      final r = TrackingRequest.fromJson({
        'kind': 'drive',
        'reminderId': 'r',
        'title': 't',
        'place': {'latitude': 'x'},
      });
      expect(r?.place, isNull);
    });
  });

  group('sessions', () {
    const request = TrackingRequest(
      kind: ActivityKind.workout,
      reminderId: 'r',
      title: 'Run',
      place: _gym,
    );

    test('an active session round-trips, dropping damaged points', () {
      final s = ActiveSession(
        id: '17',
        request: request,
        startedAt: _t0,
        points: [TrackPoint(lat: 1, lon: 2, time: _t0, accuracy: 3)],
        steps: 120,
        hasLeft: true,
      );
      final json = _roundTrip(s.toJson())! as Map;
      (json['points'] as List).add('junk');
      final back = ActiveSession.fromJson(json)!;
      expect(back.id, '17');
      expect(back.points, hasLength(1));
      expect(back.steps, 120);
      expect(back.hasLeft, isTrue);
      expect(back.request.title, 'Run');
      expect(ActiveSession.fromJson({'id': '1'}), isNull);
    });

    test('a summary round-trips and works out its figures', () {
      final s = SessionSummary(
        id: '1',
        kind: ActivityKind.drive,
        reminderId: 'r',
        title: 'Drive',
        placeName: 'Mum',
        startedAt: _t0,
        endedAt: _t0.add(const Duration(minutes: 30)),
        distanceMeters: 18000,
        end: SessionEnd.arrived,
        maxSpeed: 25,
      );
      final back = SessionSummary.fromJson(_roundTrip(s.toJson()))!;
      expect(back.end, SessionEnd.arrived);
      expect(back.duration, const Duration(minutes: 30));
      expect(back.averageSpeed, 10);
      expect(back.maxSpeed, 25);
      expect(back.steps, isNull);
    });

    test('a summary too short to time has no average speed', () {
      final s = SessionSummary(
        id: '1',
        kind: ActivityKind.workout,
        reminderId: 'r',
        title: 'Run',
        placeName: '',
        startedAt: _t0,
        endedAt: _t0,
        distanceMeters: 0,
        end: SessionEnd.stopped,
      );
      expect(s.averageSpeed, isNull);
    });

    test('a summary with an unknown end reads as stopped', () {
      final back = SessionSummary.fromJson({
        'id': '1',
        'kind': 'workout',
        'startedAt': 0,
        'endedAt': 1000,
        'distanceMeters': 5,
        'end': 'teleported',
      })!;
      expect(back.end, SessionEnd.stopped);
      expect(back.title, 'Workout');
      expect(SessionSummary.fromJson({'id': '1', 'kind': 'workout'}), isNull);
    });
  });
}
