import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/models/activity.dart';
import 'package:remind_me/models/condition.dart';
import 'package:remind_me/models/tracked_session.dart';
import 'package:remind_me/services/session_store.dart';
import 'package:remind_me/services/tracking_recorder.dart';

final _t0 = DateTime(2026, 12, 26, 7);
const _destination = LocationCondition(
  latitude: 18.5,
  longitude: 73.8,
  radiusMeters: 100,
  label: 'Office',
);

/// [north] metres north of [_destination], [seconds] after [_t0].
TrackPoint _p(double north, int seconds, {double? speed}) => TrackPoint(
  lat: 18.5 + north / 111195,
  lon: 73.8,
  time: _t0.add(Duration(seconds: seconds)),
  accuracy: 5,
  speed: speed,
);

TrackingRequest _request(ActivityKind kind, {LocationCondition? place}) =>
    TrackingRequest(
      kind: kind,
      reminderId: 'r',
      title: kind == ActivityKind.drive ? 'Drive to work' : 'Run',
      place: place,
    );

/// Lets streams, timers and file writes run.
Future<void> _settle([int ms = 30]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

class _Rig {
  _Rig(Directory dir) : store = SessionStore(root: () async => dir) {
    recorder = TrackingRecorder(
      positions: (_) {
        positionCalls++;
        return (positions = StreamController<TrackPoint>()).stream;
      },
      steps: () {
        stepCalls++;
        return steps.stream;
      },
      store: store,
      clock: () => now,
      onUpdate: updates.add,
      onFinished: (s) => finished.complete(s),
      saveEvery: const Duration(milliseconds: 20),
    );
  }

  final SessionStore store;
  late final TrackingRecorder recorder;
  late StreamController<TrackPoint> positions;
  final steps = StreamController<int>();
  final updates = <TrackingStatus>[];
  final finished = Completer<SessionSummary>();
  var now = _t0;
  var positionCalls = 0;
  var stepCalls = 0;

  /// Feeds [p] and moves the clock to its time.
  Future<void> fix(TrackPoint p) async {
    now = p.time;
    positions.add(p);
    await _settle(5);
  }
}

void main() {
  late Directory dir;
  late _Rig rig;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('recorder_test');
    rig = _Rig(dir);
  });

  tearDown(() async {
    await rig.recorder.stop(SessionEnd.stopped);
    await dir.delete(recursive: true);
  });

  test('records a workout until it is stopped', () async {
    await rig.recorder.start(_request(ActivityKind.workout));
    expect(rig.recorder.isRecording, isTrue);
    expect((await rig.store.active())?.request.title, 'Run');
    for (var i = 0; i <= 4; i++) {
      await rig.fix(_p(i * 100, i * 30));
    }
    expect(rig.recorder.status?.distanceMeters, closeTo(400, 2));
    expect(rig.updates.last.distanceMeters, closeTo(400, 2));

    final summary = await rig.recorder.stop(SessionEnd.stopped);
    expect(rig.recorder.isRecording, isFalse);
    expect(summary?.distanceMeters, closeTo(400, 2));
    expect(summary?.end, SessionEnd.stopped);
    expect(summary?.duration, const Duration(minutes: 2));
    expect(await rig.finished.future, same(summary));
    expect(await rig.store.active(), isNull);
    expect((await rig.store.load(summary!.id))?.points, hasLength(5));
    // Stopping again does nothing.
    expect(await rig.recorder.stop(SessionEnd.stopped), isNull);
  });

  test('saves the session as it goes', () async {
    await rig.recorder.start(_request(ActivityKind.workout));
    await rig.fix(_p(0, 0));
    await rig.fix(_p(100, 30));
    await _settle(60);
    expect((await rig.store.active())?.points, hasLength(2));
  });

  test('shares every fix with others that need positions', () async {
    await rig.recorder.start(_request(ActivityKind.workout));
    final shared = <TrackPoint>[];
    final sub = rig.recorder.fixes.listen(shared.add);
    await rig.fix(_p(0, 0));
    await rig.fix(_p(1, 1)); // Wobble, left out of the route but shared.
    expect(shared, hasLength(2));
    await sub.cancel();
  });

  test('leaves out a position kept from well before the start', () async {
    await rig.recorder.start(_request(ActivityKind.workout));
    rig.positions.add(
      TrackPoint(
        lat: 19,
        lon: 73,
        time: _t0.subtract(const Duration(minutes: 10)),
        accuracy: 5,
      ),
    );
    await _settle(5);
    await rig.fix(_p(0, 0));
    await rig.fix(_p(100, 30));
    expect(rig.recorder.status?.distanceMeters, closeTo(100, 2));
    final summary = await rig.recorder.stop(SessionEnd.stopped);
    expect((await rig.store.load(summary!.id))?.points, hasLength(2));
  });

  test('starting while recording does nothing', () async {
    await rig.recorder.start(_request(ActivityKind.workout));
    final id = (await rig.store.active())?.id;
    await rig.recorder.start(_request(ActivityKind.drive));
    expect(rig.recorder.status?.kind, ActivityKind.workout);
    expect((await rig.store.active())?.id, id);
    expect(rig.positionCalls, 1);
  });

  test('counts a workout\'s steps from when it started', () async {
    await rig.recorder.start(_request(ActivityKind.workout));
    rig.steps.add(52000);
    await _settle(5);
    expect(rig.recorder.status?.steps, 0);
    rig.steps.add(52030);
    await _settle(5);
    expect(rig.recorder.status?.steps, 30);
    final summary = await rig.recorder.stop(SessionEnd.stopped);
    expect(summary?.steps, 30);
  });

  test('a workout goes on without a step counter', () async {
    await rig.recorder.start(_request(ActivityKind.workout));
    rig.steps.addError(StateError('no sensor'));
    await rig.fix(_p(0, 0));
    await rig.fix(_p(100, 30));
    expect(rig.recorder.isRecording, isTrue);
    expect(rig.recorder.status?.steps, isNull);
    expect(rig.recorder.status?.distanceMeters, closeTo(100, 2));
  });

  test('a drive does not count steps', () async {
    await rig.recorder.start(_request(ActivityKind.drive));
    expect(rig.stepCalls, 0);
  });

  test('a drive ends by itself on reaching its destination', () async {
    await rig.recorder.start(_request(ActivityKind.drive, place: _destination));
    // Starting off far from the destination.
    await rig.fix(_p(3000, 0));
    expect(rig.updates.last.remainingMeters, closeTo(3000, 2));
    await rig.fix(_p(1500, 120, speed: 12.5));
    expect(rig.updates.last.speed, 12.5);
    await rig.fix(_p(40, 240));
    final summary = await rig.finished.future;
    expect(summary.end, SessionEnd.arrived);
    expect(summary.placeName, 'Office');
    expect(summary.distanceMeters, closeTo(2960, 3));
    expect(rig.recorder.isRecording, isFalse);
  });

  test('a drive that starts at its destination ends only on return', () async {
    await rig.recorder.start(_request(ActivityKind.drive, place: _destination));
    await rig.fix(_p(10, 0));
    await rig.fix(_p(50, 30));
    expect(rig.recorder.isRecording, isTrue);
    await rig.fix(_p(2000, 300));
    await rig.fix(_p(20, 600));
    expect((await rig.finished.future).end, SessionEnd.arrived);
  });

  test('a workout does not end at its place', () async {
    await rig.recorder.start(
      _request(ActivityKind.workout, place: _destination),
    );
    await rig.fix(_p(2000, 0));
    await rig.fix(_p(10, 600));
    expect(rig.recorder.isRecording, isTrue);
  });

  test('ends by itself after the time limit', () async {
    await rig.recorder.start(_request(ActivityKind.workout));
    rig.now = _t0.add(const Duration(hours: 6));
    final summary = await rig.finished.future.timeout(
      const Duration(seconds: 2),
    );
    expect(summary.end, SessionEnd.timeLimit);
  });

  test('listens again after position updates fail', () async {
    await rig.recorder.start(_request(ActivityKind.workout));
    rig.positions.addError(Exception('location off'));
    await _settle(60);
    expect(rig.positionCalls, greaterThan(1));
    await rig.fix(_p(0, 0));
    await rig.fix(_p(100, 30));
    expect(rig.recorder.status?.distanceMeters, closeTo(100, 2));
  });

  test('a status passes between isolates as plain values', () {
    final status = TrackingStatus(
      kind: ActivityKind.drive,
      title: 'Drive',
      placeName: 'Office',
      startedAt: _t0,
      distanceMeters: 1234,
      speed: 20,
      remainingMeters: 500,
    );
    final back = TrackingStatus.fromMap(Map.of(status.toMap()))!;
    expect(back.kind, ActivityKind.drive);
    expect(back.startedAt, _t0);
    expect(back.distanceMeters, 1234);
    expect(back.remainingMeters, 500);
    expect(back.steps, isNull);
    expect(TrackingStatus.fromMap(null), isNull);
    expect(TrackingStatus.fromMap({'kind': 'walk'}), isNull);
  });
}
