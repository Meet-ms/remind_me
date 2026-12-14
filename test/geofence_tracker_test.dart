import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/engine/geofence_tracker.dart';
import 'package:remind_me/models/condition.dart';
import 'package:remind_me/utils/geo.dart';

// Roughly 111.32 km per degree of longitude at the equator, so 0.001 deg is
// about 111 m.
const _center = (lat: 0.0, lon: 0.0);
const _place = LocationCondition(latitude: 0, longitude: 0, radiusMeters: 100);
final _targets = {_place.geofenceKey: _place};
final _t0 = DateTime(2026, 1, 1, 10);

LocationFix _fix(double lonDeg, {int seconds = 0, double accuracy = 10}) =>
    LocationFix(
      lat: _center.lat,
      lon: lonDeg,
      accuracy: accuracy,
      time: _t0.add(Duration(seconds: seconds)),
    );

void main() {
  group('distanceToSegmentMeters', () {
    test('is the perpendicular distance when the path passes by', () {
      // Path runs north-south 0.001 deg (~111 m) east of the point.
      final d = distanceToSegmentMeters(0, 0, -0.01, 0.001, 0.01, 0.001);
      expect(d, closeTo(111.3, 1));
    });

    test('is the distance to the nearest end when the path stops short', () {
      final d = distanceToSegmentMeters(0, 0, 0.001, 0.001, 0.002, 0.001);
      expect(d, closeTo(157.4, 1.5));
    });

    test('handles a zero-length path', () {
      final d = distanceToSegmentMeters(0, 0, 0, 0.001, 0, 0.001);
      expect(d, closeTo(111.3, 1));
    });
  });

  group('detectTransitions', () {
    Map<String, List<bool>> run({
      Map<String, bool> state = const {},
      LocationFix? previous,
      required LocationFix current,
    }) => detectTransitions(
      targets: _targets,
      state: state,
      previous: previous,
      current: current,
    );

    test('records a baseline when the state is unknown', () {
      expect(run(current: _fix(0.0)), {
        _place.geofenceKey: [true],
      });
      expect(run(current: _fix(0.01)), {
        _place.geofenceKey: [false],
      });
    });

    test('reports arrival and departure', () {
      final key = _place.geofenceKey;
      expect(run(state: {key: false}, current: _fix(0.0005)), {
        key: [true],
      });
      expect(run(state: {key: true}, current: _fix(0.01)), {
        key: [false],
      });
    });

    test('sees a region crossed between two fixes', () {
      final key = _place.geofenceKey;
      // 30 s apart at train speed: ~500 m west to ~500 m east of the place.
      final result = run(
        state: {key: false},
        previous: _fix(-0.0045),
        current: _fix(0.0045, seconds: 30),
      );
      expect(result, {
        key: [true, false],
      });
    });

    test('ignores a path that passes well clear of the region', () {
      const far = LocationCondition(
        latitude: 0.01,
        longitude: 0,
        radiusMeters: 100,
      );
      final result = detectTransitions(
        targets: {far.geofenceKey: far},
        state: {far.geofenceKey: false},
        previous: _fix(-0.0045),
        current: _fix(0.0045, seconds: 30),
      );
      expect(result, isEmpty);
    });

    test('does not treat a long gap between fixes as a crossing', () {
      final key = _place.geofenceKey;
      final result = run(
        state: {key: false},
        previous: _fix(-0.0045),
        current: _fix(0.0045, seconds: 60 * 10),
      );
      expect(result, isEmpty);
    });

    test('keeps the region while hovering just past the edge', () {
      final key = _place.geofenceKey;
      // ~105 m: outside the 100 m radius but within the exit margin.
      expect(run(state: {key: true}, current: _fix(0.00095)), isEmpty);
    });

    test('ignores fixes too imprecise for the region', () {
      final key = _place.geofenceKey;
      final result = run(
        state: {key: false},
        current: _fix(0.0, accuracy: 500),
      );
      expect(result, isEmpty);
    });
  });

  group('tracking profile', () {
    test('samples more often as the region gets closer', () {
      expect(profileFor(50000), TrackingProfile.far);
      expect(profileFor(5000), TrackingProfile.near);
      expect(profileFor(500), TrackingProfile.close);
    });

    test('measures from the edge of the nearest region, never below zero', () {
      expect(nearestEdgeMeters([_place], _fix(0.0)), 0);
      expect(nearestEdgeMeters([_place], _fix(0.002)), closeTo(122.6, 1));
    });
  });
}
