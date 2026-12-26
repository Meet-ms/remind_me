import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/engine/track_stats.dart';
import 'package:remind_me/models/activity.dart';
import 'package:remind_me/models/condition.dart';
import 'package:remind_me/models/tracked_session.dart';

final _t0 = DateTime(2026, 12, 26, 7);

/// [north] metres north of a fixed spot, [seconds] after [_t0]. A degree of
/// latitude is about 111.2 km.
TrackPoint _p(
  double north,
  int seconds, {
  double accuracy = 5,
  double? speed,
}) => TrackPoint(
  lat: 18.5 + north / 111195,
  lon: 73.8,
  time: _t0.add(Duration(seconds: seconds)),
  accuracy: accuracy,
  speed: speed,
);

void main() {
  group('RouteBuilder', () {
    test('adds up the distance between fixes', () {
      final route = routeOf([_p(0, 0), _p(100, 30), _p(200, 60)]);
      expect(route.route, hasLength(3));
      expect(route.distance, closeTo(200, 1));
    });

    test('leaves out fixes that are too coarse', () {
      final route = routeOf([
        _p(0, 0),
        _p(500, 30, accuracy: maxUsableAccuracy + 1),
        _p(100, 60),
      ]);
      expect(route.route, hasLength(2));
      expect(route.distance, closeTo(100, 1));
    });

    test('leaves out a coarse first fix', () {
      final route = routeOf([_p(0, 0, accuracy: 300), _p(100, 30)]);
      expect(route.route.single.time, _p(100, 30).time);
      expect(route.distance, 0);
    });

    test('ignores wobble while standing still', () {
      final route = routeOf([
        for (var i = 0; i < 20; i++) _p(i.isEven ? 0 : 3, i * 2),
      ]);
      expect(route.route, hasLength(1));
      expect(route.distance, 0);
    });

    test('allows for wobble of coarse fixes', () {
      // 12 m apart, but each may be 40 m off.
      final route = routeOf([_p(0, 0, accuracy: 40), _p(12, 10, accuracy: 40)]);
      expect(route.distance, 0);
    });

    test('leaves out jumps faster than anything travels', () {
      final route = routeOf([_p(0, 0), _p(5000, 10), _p(50, 20)]);
      expect(route.route, hasLength(2));
      expect(route.distance, closeTo(50, 1));
    });

    test('leaves out fixes that are not newer than the last', () {
      final route = routeOf([_p(0, 10), _p(100, 10), _p(200, 5)]);
      expect(route.route, hasLength(1));
    });

    test('recovers from a first fix that was far off', () {
      // A stale fix 8 km away, then the real route.
      final route = routeOf([
        _p(8000, 0),
        for (var i = 1; i <= 6; i++) _p(i * 100.0, i * 10),
      ]);
      expect(route.route.first.time, _p(100, 10).time);
      expect(route.distance, closeTo(500, 2));
    });

    test('goes on after a confirmed jump without counting it', () {
      final route = routeOf([
        _p(0, 0),
        _p(100, 10),
        // Fixes far away, agreeing with each other.
        _p(9000, 20),
        _p(9100, 30),
        _p(9200, 40),
      ]);
      expect(route.route, hasLength(5));
      expect(route.distance, closeTo(300, 2));
    });

    test('a single jump and back is still left out', () {
      final route = routeOf([_p(0, 0), _p(9000, 10), _p(100, 20)]);
      expect(route.route, hasLength(2));
      expect(route.distance, closeTo(100, 1));
    });

    test('takes the measured speed when it is believable', () {
      final route = routeOf([_p(0, 0), _p(100, 10, speed: 12)]);
      expect(route.maxSpeed, 12);
    });

    test('falls back to the speed between fixes', () {
      final wild = routeOf([_p(0, 0), _p(100, 10, speed: 60)]);
      expect(wild.maxSpeed, closeTo(10, 0.1));
      final none = routeOf([_p(0, 0), _p(100, 10)]);
      expect(none.maxSpeed, closeTo(10, 0.1));
      expect(routeOf([_p(0, 0)]).maxSpeed, isNull);
    });

    test('without a measured speed, the top speed is not thrown by uneven '
        'fixes', () {
      // 10 m/s on average, in moves of 10 m and 30 m two seconds apart.
      var north = 0.0;
      final route = routeOf([
        for (var i = 0; i <= 30; i++)
          _p(north += i == 0 ? 0 : (i.isEven ? 10 : 30), i * 2),
      ]);
      expect(route.maxSpeed, closeTo(10, 1.5));
      expect(route.distance, closeTo(600, 2));
    });

    test('a route shorter than the window has no top speed of its own', () {
      final route = routeOf([_p(0, 0), _p(30, 2), _p(60, 4)]);
      expect(route.maxSpeed, isNull);
      // But it has a speed now.
      expect(route.speed, closeTo(15, 0.5));
    });

    test('a measured 0 while moving is not believed', () {
      final route = routeOf([_p(0, 0), _p(100, 10, speed: 0)]);
      expect(route.maxSpeed, closeTo(10, 0.1));
      expect(route.speed, closeTo(10, 0.1));
    });

    test('the current speed drops to 0 when standing still', () {
      final route = RouteBuilder();
      expect(route.speed, isNull);
      route
        ..add(_p(0, 0))
        ..add(_p(100, 10, speed: 9.5));
      expect(route.speed, 9.5);
      route.add(_p(101, 12));
      expect(route.speed, 0);
      // A coarse fix tells nothing.
      route.add(_p(400, 14, accuracy: 300));
      expect(route.speed, 0);
    });
  });

  group('autoEnd', () {
    const home = LocationCondition(
      latitude: 18.5,
      longitude: 73.8,
      radiusMeters: 100,
    );

    test('ends a workout after six hours and a drive after twelve', () {
      for (final (kind, limit) in [
        (ActivityKind.workout, const Duration(hours: 6)),
        (ActivityKind.drive, const Duration(hours: 12)),
      ]) {
        expect(timeLimitFor(kind), limit);
        expect(
          autoEnd(
            kind: kind,
            startedAt: _t0,
            now: _t0.add(limit - const Duration(seconds: 1)),
          ),
          isNull,
        );
        expect(
          autoEnd(kind: kind, startedAt: _t0, now: _t0.add(limit)),
          SessionEnd.timeLimit,
        );
      }
    });

    test('ends a drive on arriving, only once it had left', () {
      final there = _p(20, 600);
      SessionEnd? end({required bool hasLeft, ActivityKind? kind}) => autoEnd(
        kind: kind ?? ActivityKind.drive,
        startedAt: _t0,
        now: there.time,
        point: there,
        destination: home,
        hasLeft: hasLeft,
      );
      expect(end(hasLeft: true), SessionEnd.arrived);
      expect(end(hasLeft: false), isNull);
      // A workout place is not a destination.
      expect(end(hasLeft: true, kind: ActivityKind.workout), isNull);
    });

    test('does not count arriving on a fix too coarse to tell', () {
      final coarse = _p(20, 600, accuracy: 400);
      expect(
        autoEnd(
          kind: ActivityKind.drive,
          startedAt: _t0,
          now: coarse.time,
          point: coarse,
          destination: home,
          hasLeft: true,
        ),
        isNull,
      );
    });

    test('isAwayFrom needs a clear margin past the radius', () {
      expect(isAwayFrom(home, _p(150, 0, accuracy: 10)), isTrue);
      expect(isAwayFrom(home, _p(105, 0, accuracy: 10)), isFalse);
      expect(isAwayFrom(home, _p(2000, 0, accuracy: 200)), isFalse);
    });
  });

  test('summarize takes the figures of the route', () {
    final session = ActiveSession(
      id: '1',
      request: const TrackingRequest(
        kind: ActivityKind.workout,
        reminderId: 'r',
        title: 'Morning run',
        place: LocationCondition(latitude: 1, longitude: 2, label: 'Park'),
      ),
      startedAt: _t0,
      points: [_p(0, 0), _p(1000, 300), _p(2000, 600)],
      steps: 2400,
    );
    final s = summarize(
      session,
      endedAt: _t0.add(const Duration(minutes: 10)),
      end: SessionEnd.stopped,
    );
    expect(s.distanceMeters, closeTo(2000, 2));
    expect(s.duration, const Duration(minutes: 10));
    expect(s.averageSpeed, closeTo(3.33, 0.01));
    expect(s.steps, 2400);
    expect(s.placeName, 'Park');
    expect(s.title, 'Morning run');
    // An end before the start (clock set back) is taken as the start.
    expect(
      summarize(
        session,
        endedAt: _t0.subtract(const Duration(minutes: 1)),
        end: SessionEnd.interrupted,
      ).duration,
      Duration.zero,
    );
  });

  group('formatting', () {
    test('distance', () {
      expect(formatDistance(0), '0 m');
      expect(formatDistance(830.4), '830 m');
      expect(formatDistance(999.6), '1.00 km');
      expect(formatDistance(1000), '1.00 km');
      expect(formatDistance(5240), '5.24 km');
      expect(formatDistance(123456), '123 km');
    });

    test('duration', () {
      expect(formatDuration(Duration.zero), '0:00');
      expect(formatDuration(const Duration(minutes: 12, seconds: 5)), '12:05');
      expect(
        formatDuration(const Duration(hours: 1, minutes: 2, seconds: 5)),
        '1:02:05',
      );
    });

    test('pace', () {
      expect(formatPace(1000 / 332), '5:32 /km');
      expect(formatPace(null), isNull);
      // Standing still has no pace.
      expect(formatPace(0), isNull);
    });

    test('speed', () {
      expect(formatSpeed(10), '36 km/h');
      expect(formatSpeed(null), isNull);
    });
  });
}
