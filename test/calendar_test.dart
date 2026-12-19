import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/engine/calendar.dart';
import 'package:remind_me/engine/history.dart';
import 'package:remind_me/engine/time_schedule.dart';
import 'package:remind_me/models/condition.dart';
import 'package:remind_me/models/reminder.dart';
import 'package:remind_me/models/trigger_record.dart';

/// A Wednesday.
final _now = DateTime(2026, 12, 16, 12);

Reminder _r(
  List<Condition> conditions, {
  Combinator combinator = Combinator.all,
  bool repeat = true,
  bool enabled = true,
}) => Reminder(
  id: 'r',
  title: 't',
  conditions: conditions,
  combinator: combinator,
  repeat: repeat,
  enabled: enabled,
);

TriggerRecord _record(DateTime at, {String id = 'r'}) =>
    TriggerRecord(id: id, title: 't', delivery: Delivery.alarm, at: at);

List<CalendarEntry> _entries(
  DateTime day, {
  List<Reminder> reminders = const [],
  List<TriggerRecord> history = const [],
}) => entriesOn(day, reminders: reminders, history: history, now: _now);

void main() {
  const nine = TimeCondition(startMinutes: 9 * 60);
  const evening = TimeCondition(startMinutes: 18 * 60);

  group('upcomingOn', () {
    test('lists only times still to come', () {
      final r = _r(const [nine]);
      expect(upcomingOn(r, DateTime(2026, 12, 16), _now), isEmpty);
      expect(upcomingOn(r, DateTime(2026, 12, 17), _now), [
        DateTime(2026, 12, 17, 9),
      ]);
      expect(upcomingOn(r, DateTime(2026, 12, 15), _now), isEmpty);
    });

    test('honours weekdays and dates', () {
      final friday = _r(const [
        TimeCondition(startMinutes: 540, weekdays: {DateTime.friday}),
      ]);
      expect(upcomingOn(friday, DateTime(2026, 12, 18), _now), hasLength(1));
      expect(upcomingOn(friday, DateTime(2026, 12, 17), _now), isEmpty);

      final dated = _r([
        TimeCondition(startMinutes: 540, date: DateTime(2026, 12, 20)),
      ]);
      expect(upcomingOn(dated, DateTime(2026, 12, 20), _now), hasLength(1));
      expect(upcomingOn(dated, DateTime(2026, 12, 27), _now), isEmpty);
    });

    test('a one-time reminder appears once', () {
      final r = _r(const [evening], repeat: false);
      expect(upcomingOn(r, DateTime(2026, 12, 16), _now), hasLength(1));
      expect(upcomingOn(r, DateTime(2026, 12, 17), _now), isEmpty);
    });

    test('skips disabled reminders and ones without a time', () {
      final off = _r(const [evening], enabled: false);
      final battery = _r(const [BatteryCondition()]);
      expect(upcomingOn(off, DateTime(2026, 12, 16), _now), isEmpty);
      expect(upcomingOn(battery, DateTime(2026, 12, 16), _now), isEmpty);
    });
  });

  group('entriesOn', () {
    test('flags times that also need other triggers', () {
      const conditions = [evening, BatteryCondition()];
      final both = _entries(_now, reminders: [_r(conditions)]);
      expect(both.single.conditional, isTrue);
      final either = _entries(
        _now,
        reminders: [_r(conditions, combinator: Combinator.any)],
      );
      expect(either.single.conditional, isFalse);
    });

    test('mixes history and upcoming in time order', () {
      final entries = _entries(
        _now,
        reminders: [
          _r(const [evening]),
        ],
        history: [
          _record(DateTime(2026, 12, 16, 8)),
          _record(DateTime(2026, 12, 15, 8)),
        ],
      );
      expect([for (final e in entries) e.delivered], [true, false]);
    });
  });

  group('mergeHistory', () {
    test('drops repeats within a minute and old records', () {
      final merged = mergeHistory(
        [_record(DateTime(2026, 12, 16, 9))],
        [
          _record(DateTime(2026, 12, 16, 9, 0, 30)),
          _record(DateTime(2026, 12, 16, 9), id: 'other'),
          _record(_now.subtract(historyRetention)),
        ],
        _now,
      );
      expect(merged, hasLength(2));
    });

    test('keeps the newest records up to the limit', () {
      final merged = mergeHistory(const [], [
        for (var i = 0; i < maxHistoryRecords + 5; i++)
          _record(_now.subtract(Duration(minutes: i))),
      ], _now);
      expect(merged, hasLength(maxHistoryRecords));
      expect(merged.last.at, _now);
    });
  });

  group('deliveryTimes', () {
    final first = DateTime(2026, 12, 2, 9);

    test('gives each delivery up to now', () {
      expect(deliveryTimes(first, PlanRepeat.none, _now), [first]);
      expect(deliveryTimes(first, PlanRepeat.weekly, _now), [
        first,
        DateTime(2026, 12, 9, 9),
        DateTime(2026, 12, 16, 9),
      ]);
      expect(deliveryTimes(first, PlanRepeat.daily, _now), hasLength(15));
    });

    test('gives nothing before the first one', () {
      final later = DateTime(2026, 12, 17);
      expect(deliveryTimes(later, PlanRepeat.daily, _now), isEmpty);
    });
  });
}
