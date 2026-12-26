import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/models/activity.dart';
import 'package:remind_me/models/condition.dart';
import 'package:remind_me/models/tracked_session.dart';
import 'package:remind_me/services/notification_service.dart';

const _office = LocationCondition(
  latitude: 18.5,
  longitude: 73.8,
  label: 'Office',
);

/// A reminder's payload, as the notifications carry it.
String _reminder({ActivityPlan? activity}) => jsonEncode({
  'id': 'r1',
  'title': 'Drive to work',
  'note': '',
  'delivery': 'notification',
  if (activity != null) 'activity': activity.toJson(),
});

final _prompt = jsonEncode({
  'type': 'prompt',
  'request': const TrackingRequest(
    kind: ActivityKind.workout,
    reminderId: 'r2',
    title: 'Gym',
    place: _office,
  ).toJson(),
});

void main() {
  test("a drive reminder's Track button tracks its drive straight away", () {
    final tap = tapFor(
      'track',
      _reminder(
        activity: const ActivityPlan(kind: ActivityKind.drive, place: _office),
      ),
    );
    expect(tap, isA<TrackTap>());
    final track = tap! as TrackTap;
    expect(track.confirmed, isTrue);
    expect(track.request.kind, ActivityKind.drive);
    expect(track.request.reminderId, 'r1');
    expect(track.request.title, 'Drive to work');
    expect(track.request.placeName, 'Office');
  });

  test('Track on a reminder without a plan does nothing', () {
    expect(tapFor('track', _reminder()), isNull);
  });

  test('the arrival prompt asks first, its Track button does not', () {
    final asked = tapFor(null, _prompt);
    expect(asked, isA<TrackTap>());
    expect((asked! as TrackTap).confirmed, isFalse);
    expect((asked as TrackTap).request.title, 'Gym');
    final straight = tapFor('track', _prompt) as TrackTap?;
    expect(straight?.confirmed, isTrue);
    expect(straight?.request.kind, ActivityKind.workout);
    // An empty action id is a tap on the notification too.
    expect(tapFor('', _prompt), isA<TrackTap>());
  });

  test('Not now and the reminder buttons open nothing', () {
    expect(tapFor('not_now', _prompt), isNull);
    expect(tapFor('done', _reminder()), isNull);
    expect(tapFor('snooze', _reminder()), isNull);
    expect(tapFor(null, _reminder()), isNull);
  });

  test('the tracking notification opens the session or stops it', () {
    final payload = jsonEncode({'type': 'tracking'});
    expect(tapFor(null, payload), isA<OpenTrackingTap>());
    expect(tapFor('stop_tracking', payload), isA<StopTrackingTap>());
  });

  test('the finished notification opens its session', () {
    final tap = tapFor(null, jsonEncode({'type': 'session', 'id': '42'}));
    expect((tap! as OpenSessionTap).id, '42');
    expect(tapFor(null, jsonEncode({'type': 'session', 'id': 42})), isNull);
  });

  test('damaged or missing payloads open nothing', () {
    expect(tapFor(null, null), isNull);
    expect(tapFor('track', null), isNull);
    expect(tapFor(null, '{oops'), isNull);
    expect(tapFor('track', '[1, 2]'), isNull);
    expect(
      tapFor(null, jsonEncode({'type': 'prompt', 'request': 'x'})),
      isNull,
    );
    expect(tapFor('something_new', _prompt), isNull);
  });
}
