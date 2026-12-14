import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/engine/evaluation_log.dart';
import 'package:remind_me/engine/reminder_engine.dart';
import 'package:remind_me/models/condition.dart';
import 'package:remind_me/models/reminder.dart';
import 'package:remind_me/services/app_log.dart';

const _place = LocationCondition(
  latitude: 12.9,
  longitude: 77.6,
  radiusMeters: 150,
  label: 'Office',
);

Reminder _reminder({bool? lastState, bool repeat = true}) => Reminder(
  id: 'r1',
  title: 'Badge',
  conditions: const [_place],
  lastState: lastState,
  repeat: repeat,
);

SensorSnapshot _snapshot({Map<String, bool> regions = const {}}) =>
    SensorSnapshot(now: DateTime(2026, 1, 1, 9), geofenceInside: regions);

String _explain(Reminder r, SensorSnapshot s) {
  final result = evaluateReminders([r], s);
  return describeEvaluation(
    r,
    result.reminders.single,
    s,
    fired: result.fired.isNotEmpty,
  );
}

void main() {
  group('formatLogLine', () {
    test('has timestamp with offset, source, tag and message', () {
      final line = formatLogLine(
        DateTime(2026, 12, 13, 13, 51, 9),
        'service',
        'eval',
        'hello',
      );
      expect(
        line,
        matches(
          r'^2026-12-13T13:51:09\.000[+-]\d\d:\d\d \[service\] \[eval\] hello$',
        ),
      );
    });

    test('indents continuation lines so entries stay one per timestamp', () {
      final line = formatLogLine(DateTime(2026), 'ui', 'x', 'a\nb\n');
      expect(line.split('\n'), hasLength(2));
      expect(line.split('\n').last, '    b');
    });
  });

  group('LogFile', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('applog_test'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('appends lines in order and reads them back', () async {
      final log = LogFile(dir);
      await log.write('one');
      await log.write('two');
      expect(await log.readAll(), 'one\ntwo\n');
    });

    test('keeps writes from concurrent callers intact', () async {
      final log = LogFile(dir);
      await Future.wait([for (var i = 0; i < 20; i++) log.write('line $i')]);
      final lines = (await log.readAll()).trim().split('\n');
      expect(lines, [for (var i = 0; i < 20; i++) 'line $i']);
    });

    test('rotates when too large, keeping the previous file', () async {
      final log = LogFile(dir, maxBytes: 50, checkEvery: 1);
      for (final c in ['a', 'b', 'c', 'd', 'e']) {
        await log.write(c * 40);
      }
      final all = await log.readAll();
      expect(all, contains('e' * 40));
      expect(all, contains('d' * 40));
      expect(all, contains('c' * 40));
      expect(all, isNot(contains('a' * 40)));
      expect(log.previous.existsSync(), isTrue);
    });

    test('clear removes everything', () async {
      final log = LogFile(dir, maxBytes: 10, checkEvery: 1);
      await log.write('x' * 20);
      await log.write('y' * 20);
      await log.clear();
      expect(await log.readAll(), isEmpty);
    });

    test('never throws when the directory cannot be created', () async {
      final blocker = File('${dir.path}${Platform.pathSeparator}file')
        ..writeAsStringSync('');
      final log = LogFile(
        Directory('${blocker.path}${Platform.pathSeparator}sub'),
      );
      await expectLater(log.write('x'), completes);
    });
  });

  group('describeEvaluation', () {
    final key = _place.geofenceKey;

    test('explains a fire', () {
      final text = _explain(
        _reminder(lastState: false),
        _snapshot(regions: {key: true}),
      );
      expect(text, contains('"Badge" (r1)'));
      expect(text, contains('T Within 150 m of Office'));
      expect(text, contains('last=false -> true'));
      expect(text, contains('FIRED'));
    });

    test('marks a one-time reminder as disabled after firing', () {
      final text = _explain(
        _reminder(lastState: false, repeat: false),
        _snapshot(regions: {key: true}),
      );
      expect(text, contains('FIRED (one-time, now disabled)'));
    });

    test('explains why nothing fired', () {
      expect(
        _explain(_reminder(lastState: false), _snapshot(regions: {key: false})),
        contains('conditions not met'),
      );
      expect(
        _explain(_reminder(lastState: true), _snapshot(regions: {key: true})),
        contains('still true'),
      );
      expect(
        _explain(_reminder(lastState: true), _snapshot(regions: {key: false})),
        contains('re-armed'),
      );
      expect(
        _explain(_reminder(), _snapshot(regions: {key: true})),
        contains('baseline recorded'),
      );
    });

    test('says when it is waiting for data', () {
      expect(
        _explain(_reminder(lastState: false), _snapshot()),
        contains('waiting for data: location'),
      );
    });
  });

  test('describeSnapshot leaves out Wi-Fi names and coordinates', () {
    final s = SensorSnapshot(
      now: DateTime(2026),
      geofenceInside: const {'a': true, 'b': false},
      wifiSsid: 'HomeNet',
      batteryLevel: 40,
      isCharging: false,
    );
    final text = describeSnapshot(s, ConditionType.values.toSet());
    expect(text, contains('regions=2 (inside=1)'));
    expect(text, contains('wifi=connected'));
    expect(text, contains('battery=40%'));
    expect(text, isNot(contains('HomeNet')));
  });
}
