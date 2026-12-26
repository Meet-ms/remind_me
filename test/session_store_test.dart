import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:remind_me/models/activity.dart';
import 'package:remind_me/models/tracked_session.dart';
import 'package:remind_me/services/session_store.dart';

final _t0 = DateTime(2026, 12, 26, 7);

const _request = TrackingRequest(
  kind: ActivityKind.workout,
  reminderId: 'r',
  title: 'Run',
);

TrackPoint _p(double north, int seconds) => TrackPoint(
  lat: 18.5 + north / 111195,
  lon: 73.8,
  time: _t0.add(Duration(seconds: seconds)),
  accuracy: 5,
);

ActiveSession _session(String id, {DateTime? startedAt}) => ActiveSession(
  id: id,
  request: _request,
  startedAt: startedAt ?? _t0,
  points: [_p(0, 0), _p(500, 180), _p(1000, 360)],
  steps: 900,
);

void main() {
  late Directory dir;
  late SessionStore store;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('sessions_test');
    store = SessionStore(root: () async => dir);
  });

  tearDown(() => dir.delete(recursive: true));

  test('starts empty', () async {
    expect(await store.summaries(), isEmpty);
    expect(await store.active(), isNull);
    expect(await store.load('1'), isNull);
    expect(await store.finishActive(end: SessionEnd.stopped), isNull);
  });

  test('keeps the session being recorded', () async {
    await store.saveActive(_session('1'));
    final active = await store.active();
    expect(active?.id, '1');
    expect(active?.points, hasLength(3));
    expect(active?.steps, 900);
  });

  test('finishing saves the route and the summary', () async {
    await store.saveActive(_session('1'));
    final summary = await store.finishActive(end: SessionEnd.stopped);
    expect(summary?.distanceMeters, closeTo(1000, 2));
    // Without an end time, it ends at the last fix.
    expect(summary?.endedAt, _t0.add(const Duration(seconds: 360)));
    expect(await store.active(), isNull);
    expect((await store.summaries()).single.id, '1');
    final loaded = await store.load('1');
    expect(loaded?.points, hasLength(3));
    expect(loaded?.summary.steps, 900);
    // Nothing half-written is left behind.
    final names = dir.listSync().map((f) => p.basename(f.path));
    expect(names.where((n) => n.endsWith('.tmp')), isEmpty);
  });

  test('lists sessions newest first', () async {
    for (final (id, hours) in [('a', 0), ('b', 5), ('c', 2)]) {
      await store.saveActive(
        _session(id, startedAt: _t0.add(Duration(hours: hours))),
      );
      await store.finishActive(end: SessionEnd.stopped, endedAt: _t0);
    }
    expect((await store.summaries()).map((s) => s.id), ['b', 'c', 'a']);
  });

  test('finishing the same session twice keeps one entry', () async {
    await store.saveActive(_session('1'));
    await store.finishActive(end: SessionEnd.stopped);
    await store.saveActive(_session('1'));
    await store.finishActive(end: SessionEnd.arrived);
    final all = await store.summaries();
    expect(all.single.end, SessionEnd.arrived);
  });

  test('deletes a session and its route', () async {
    await store.saveActive(_session('1'));
    await store.finishActive(end: SessionEnd.stopped);
    await store.saveActive(_session('2'));
    await store.finishActive(end: SessionEnd.stopped);
    await store.delete('1');
    expect((await store.summaries()).map((s) => s.id), ['2']);
    expect(await store.load('1'), isNull);
    expect(File(p.join(dir.path, 'session_1.json')).existsSync(), isFalse);
    // Deleting what isn't there is fine.
    await store.delete('nope');
    expect(await store.summaries(), hasLength(1));
  });

  test('ids that are not plain names are refused', () async {
    await store.saveActive(_session('1'));
    await store.finishActive(end: SessionEnd.stopped);
    expect(await store.load('../index'), isNull);
    expect(await store.load(''), isNull);
    await store.delete('../index');
    await store.delete('index');
    expect(await store.summaries(), hasLength(1));
    // A recorded session with such an id is dropped, not written.
    await store.saveActive(_session('../escape'));
    expect(await store.finishActive(end: SessionEnd.stopped), isNull);
    expect(await store.active(), isNull);
    expect(File(p.join(dir.parent.path, 'escape.json')).existsSync(), isFalse);
  });

  test('announces finished and deleted sessions', () async {
    var changes = 0;
    final sub = SessionStore.changes.listen((_) => changes++);
    await store.saveActive(_session('1'));
    await pumpEventQueue();
    expect(changes, 0);
    await store.finishActive(end: SessionEnd.stopped);
    await pumpEventQueue();
    expect(changes, 1);
    await store.delete('1');
    await pumpEventQueue();
    expect(changes, 2);
    // Nothing to finish, nothing announced.
    await store.finishActive(end: SessionEnd.stopped);
    await pumpEventQueue();
    expect(changes, 2);
    await sub.cancel();
  });

  test('a session named like the store files does not clash', () async {
    for (final id in ['index', 'active']) {
      await store.saveActive(_session(id));
      await store.finishActive(end: SessionEnd.stopped);
    }
    expect((await store.summaries()).map((s) => s.id).toSet(), {
      'index',
      'active',
    });
    await store.delete('index');
    expect((await store.summaries()).single.id, 'active');
    expect((await store.load('active'))?.points, hasLength(3));
  });

  test('damaged files read as empty', () async {
    File(p.join(dir.path, 'index.json')).writeAsStringSync('{not json');
    File(p.join(dir.path, 'active.json')).writeAsStringSync('[1, 2]');
    File(p.join(dir.path, 'session_5.json')).writeAsStringSync('"text"');
    expect(await store.summaries(), isEmpty);
    expect(await store.active(), isNull);
    expect(await store.load('5'), isNull);
  });

  test('creates its folder when needed', () async {
    final nested = Directory(p.join(dir.path, 'a', 'b'));
    final deep = SessionStore(root: () async => nested);
    await deep.saveActive(_session('1'));
    expect((await deep.active())?.id, '1');
  });
}
