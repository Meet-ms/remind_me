import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/engine/calendar.dart';
import 'package:remind_me/engine/history.dart';
import 'package:remind_me/engine/time_schedule.dart';
import 'package:remind_me/models/activity.dart';
import 'package:remind_me/models/condition.dart';
import 'package:remind_me/models/reminder.dart';
import 'package:remind_me/models/tracked_session.dart';
import 'package:remind_me/models/trigger_record.dart';

/// A Wednesday.
final _now = DateTime(2026, 12, 16, 12);
final _today = DateTime(2026, 12, 16);
final _yesterday = DateTime(2026, 12, 15);
final _tomorrow = DateTime(2026, 12, 17);

/// History is complete from well before the days tested.
final _recorded = DateTime(2026, 12, 1);

Reminder _r(
  List<Condition> conditions, {
  String id = 'r',
  Combinator combinator = Combinator.all,
  bool repeat = true,
  bool enabled = true,
  DateTime? activeSince,
}) => Reminder(
  id: id,
  title: 't',
  conditions: conditions,
  combinator: combinator,
  repeat: repeat,
  enabled: enabled,
  activeSince: activeSince,
);

TriggerRecord _record(DateTime at, {String id = 'r'}) =>
    TriggerRecord(id: id, title: 't', delivery: Delivery.alarm, at: at);

List<CalendarEntry> _entries(
  DateTime day, {
  List<Reminder> reminders = const [],
  List<TriggerRecord> history = const [],
  DateTime? recordedSince,
}) => entriesOn(
  day,
  reminders: reminders,
  history: history,
  now: _now,
  recordedSince: recordedSince,
);

List<(EntryKind, DateTime?)> _shown(List<CalendarEntry> entries) => [
  for (final e in entries) (e.kind, e.at),
];

void main() {
  const nine = TimeCondition(startMinutes: 9 * 60);
  const nineToTen = TimeCondition(startMinutes: 9 * 60, endMinutes: 10 * 60);
  const evening = TimeCondition(startMinutes: 18 * 60);
  const battery = BatteryCondition();
  const charging = BatteryCondition(mode: BatteryMode.charging);

  group('times still to come', () {
    test('are listed from now on', () {
      final r = [
        _r(const [nine]),
      ];
      expect(_entries(_today, reminders: r), isEmpty);
      expect(_shown(_entries(_tomorrow, reminders: r)), [
        (EntryKind.scheduled, DateTime(2026, 12, 17, 9)),
      ]);
      expect(_entries(_yesterday, reminders: r), isEmpty);
    });

    test('honour weekdays and dates', () {
      final friday = [
        _r(const [
          TimeCondition(startMinutes: 540, weekdays: {DateTime.friday}),
        ]),
      ];
      expect(_entries(DateTime(2026, 12, 18), reminders: friday), hasLength(1));
      expect(_entries(_tomorrow, reminders: friday), isEmpty);

      final dated = [
        _r([TimeCondition(startMinutes: 540, date: DateTime(2026, 12, 20))]),
      ];
      expect(_entries(DateTime(2026, 12, 20), reminders: dated), hasLength(1));
      expect(_entries(DateTime(2026, 12, 27), reminders: dated), isEmpty);
    });

    test('a one-time reminder has only its next one', () {
      final r = [
        _r(const [evening], repeat: false),
      ];
      expect(_entries(_today, reminders: r), hasLength(1));
      expect(_entries(_tomorrow, reminders: r), isEmpty);
    });

    test('flag times that also need other triggers', () {
      final both = _entries(
        _today,
        reminders: [
          _r(const [evening, battery]),
        ],
      );
      expect(both.single.kind, EntryKind.scheduled);
      expect(both.single.conditional, isTrue);

      final either = _entries(
        _today,
        reminders: [
          _r(const [evening, battery], combinator: Combinator.any),
        ],
      );
      final timed = either.singleWhere((e) => e.kind == EntryKind.scheduled);
      expect(timed.conditional, isFalse);
    });
  });

  group('any-time entries', () {
    test('list reminders without a time only today', () {
      final r = [
        _r(const [battery]),
      ];
      expect(_shown(_entries(_today, reminders: r)), [
        (EntryKind.anyTime, null),
      ]);
      // Until the very end of today.
      expect(
        entriesOn(
          _today,
          reminders: r,
          history: const [],
          now: DateTime(2026, 12, 16, 23, 59, 59),
        ),
        hasLength(1),
      );
      expect(_entries(_tomorrow, reminders: r), isEmpty);
      expect(_entries(DateTime(2027, 3, 1), reminders: r), isEmpty);
      expect(_entries(_yesterday, reminders: r), isEmpty);
      expect(
        _entries(
          _today,
          reminders: [
            _r(const [battery], enabled: false),
          ],
        ),
        isEmpty,
      );
    });

    test('say what sets the reminder off', () {
      final both = _entries(
        _today,
        reminders: [
          _r(const [battery, charging]),
        ],
      );
      expect(both.single.triggers, 'Battery at or below 20% and Charging');
      expect(both.single.conditional, isFalse);

      final either = _entries(
        _today,
        reminders: [
          _r(const [nine, battery, charging], combinator: Combinator.any),
        ],
      );
      expect(either.single.triggers, 'Battery at or below 20% or Charging');
    });

    test('only list mixed reminders that can go off outside their times', () {
      // "Any": the battery alone can set it off, today; its times still show
      // on later days.
      final either = _r(const [evening, battery], combinator: Combinator.any);
      expect(_shown(_entries(_today, reminders: [either])), [
        (EntryKind.anyTime, null),
        (EntryKind.scheduled, DateTime(2026, 12, 16, 18)),
      ]);
      expect(_shown(_entries(_tomorrow, reminders: [either])), [
        (EntryKind.scheduled, DateTime(2026, 12, 17, 18)),
      ]);
      // "All": only at its times.
      final both = _r(const [evening, battery]);
      expect(_shown(_entries(_today, reminders: [both])), [
        (EntryKind.scheduled, DateTime(2026, 12, 16, 18)),
      ]);
    });

    test('come first, then the rest in time order', () {
      final entries = _entries(
        _today,
        reminders: [
          _r(const [evening], id: 'a'),
          _r(const [battery], id: 'b'),
        ],
        history: [
          _record(DateTime(2026, 12, 16, 8)),
          _record(DateTime(2026, 12, 15, 8)),
        ],
      );
      expect(_shown(entries), [
        (EntryKind.anyTime, null),
        (EntryKind.wentOff, DateTime(2026, 12, 16, 8)),
        (EntryKind.scheduled, DateTime(2026, 12, 16, 18)),
      ]);
      expect([for (final e in entries) e.isPast], [false, true, false]);
    });
  });

  group('past times', () {
    test('without a delivery are missed once their time is over', () {
      final r = [
        _r(const [nineToTen]),
      ];
      final missed = (EntryKind.missed, DateTime(2026, 12, 15, 9));
      expect(
        _shown(_entries(_yesterday, reminders: r, recordedSince: _recorded)),
        [missed],
      );
      expect(
        _entries(
          _yesterday,
          reminders: r,
          recordedSince: _recorded,
        ).single.isPast,
        isTrue,
      );
      // 09:00–10:00 is over at noon.
      expect(_shown(_entries(_today, reminders: r, recordedSince: _recorded)), [
        (EntryKind.missed, DateTime(2026, 12, 16, 9)),
      ]);
    });

    test('that can still go off today are scheduled', () {
      // No end: it can go off until midnight.
      final open = _entries(
        _today,
        reminders: [
          _r(const [nine]),
        ],
        recordedSince: _recorded,
      );
      expect(_shown(open), [(EntryKind.scheduled, DateTime(2026, 12, 16, 9))]);

      final officeHours = _r(const [
        TimeCondition(startMinutes: 9 * 60, endMinutes: 17 * 60),
        battery,
      ]);
      final today = _entries(
        _today,
        reminders: [officeHours],
        recordedSince: _recorded,
      ).single;
      expect(today.kind, EntryKind.scheduled);
      expect(today.conditional, isTrue);
      final before = _entries(
        _yesterday,
        reminders: [officeHours],
        recordedSince: _recorded,
      ).single;
      expect(before.kind, EntryKind.missed);
      expect(before.conditional, isTrue);
      expect(before.reminder, officeHours);
    });

    test('that went off show only the delivery', () {
      final entries = _entries(
        _yesterday,
        reminders: [
          _r(const [nine]),
        ],
        history: [_record(DateTime(2026, 12, 15, 9, 0, 40))],
        recordedSince: _recorded,
      );
      expect(_shown(entries), [
        (EntryKind.wentOff, DateTime(2026, 12, 15, 9, 0, 40)),
      ]);
    });

    test('allow for a delivery recorded a little late', () {
      const atNine = TimeCondition(startMinutes: 540, endMinutes: 540);
      List<EntryKind> kinds(DateTime deliveredAt) => [
        for (final e in _entries(
          _yesterday,
          reminders: [
            _r(const [atNine]),
          ],
          history: [_record(deliveredAt)],
          recordedSince: _recorded,
        ))
          e.kind,
      ];
      expect(kinds(DateTime(2026, 12, 15, 9, 4)), [EntryKind.wentOff]);
      expect(kinds(DateTime(2026, 12, 15, 9, 10)), [
        EntryKind.missed,
        EntryKind.wentOff,
      ]);
    });

    test('count a delivery just after midnight for the day before', () {
      final late = [
        _r(const [TimeCondition(startMinutes: 23 * 60 + 58)]),
      ];
      final entries = _entries(
        _yesterday,
        reminders: late,
        history: [_record(DateTime(2026, 12, 16, 0, 2))],
        recordedSince: _recorded,
      );
      expect(entries, isEmpty);
    });

    test('only count deliveries of the same reminder and window', () {
      final twice = _r(const [
        nineToTen,
        TimeCondition(startMinutes: 15 * 60, endMinutes: 16 * 60),
      ], combinator: Combinator.any);
      final entries = _entries(
        _yesterday,
        reminders: [twice],
        history: [
          _record(DateTime(2026, 12, 15, 9, 1)),
          _record(DateTime(2026, 12, 15, 15, 1), id: 'other'),
        ],
        recordedSince: _recorded,
      );
      expect(_shown(entries.where((e) => e.reminder != null).toList()), [
        (EntryKind.missed, DateTime(2026, 12, 15, 15)),
      ]);
    });

    test('are not judged before history is complete', () {
      final r = [
        _r(const [nineToTen]),
      ];
      expect(_entries(_yesterday, reminders: r), isEmpty);
      expect(
        _entries(_yesterday, reminders: r, recordedSince: _today),
        isEmpty,
      );
    });

    test('are not judged before the reminder was switched on', () {
      final r = [
        _r(const [nine], activeSince: DateTime(2026, 12, 15, 10)),
      ];
      expect(
        _entries(_yesterday, reminders: r, recordedSince: _recorded),
        isEmpty,
      );
      expect(
        _entries(_today, reminders: r, recordedSince: _recorded),
        hasLength(1),
      );
    });

    test('are not listed for reminders that are off', () {
      final r = [
        _r(const [nineToTen], enabled: false),
      ];
      expect(
        _entries(_yesterday, reminders: r, recordedSince: _recorded),
        isEmpty,
      );
    });
  });

  group('timeWindowsOn', () {
    List<(DateTime, DateTime)> windows(
      List<TimeCondition> times, {
      Combinator combinator = Combinator.all,
    }) => [
      for (final w in timeWindowsOn(
        _r(times, combinator: combinator),
        _yesterday,
      ))
        (w.start, w.end),
    ];

    DateTime at(int hour, [int minute = 0]) =>
        DateTime(2026, 12, 15, hour, minute);

    test('end after the last minute, or at midnight', () {
      expect(windows(const [nineToTen]), [(at(9), at(10, 1))]);
      expect(windows(const [nine]), [(at(9), _today)]);
    });

    test('combine like the triggers do', () {
      const day = TimeCondition(startMinutes: 9 * 60, endMinutes: 17 * 60);
      const lunch = TimeCondition(startMinutes: 12 * 60, endMinutes: 13 * 60);
      expect(windows(const [day, lunch]), [(at(12), at(13, 1))]);

      const late = TimeCondition(
        startMinutes: 9 * 60 + 30,
        endMinutes: 11 * 60,
      );
      expect(windows(const [nineToTen, late], combinator: Combinator.any), [
        (at(9), at(11, 1)),
      ]);
    });

    test('skip days the triggers do not apply to', () {
      const friday = TimeCondition(startMinutes: 540, weekdays: {5});
      expect(windows(const [friday]), isEmpty);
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

  group('completeSince', () {
    test('is unknown until recording has a start', () {
      expect(completeSince(const [], null, _now), isNull);
    });

    test('starts at the latest of start, retention and the oldest kept', () {
      expect(completeSince(const [], _recorded, _now), _recorded);
      expect(
        completeSince(const [], DateTime(2020), _now),
        _now.subtract(historyRetention),
      );
      final full = [
        for (var i = maxHistoryRecords; i > 0; i--)
          _record(_now.subtract(Duration(minutes: i))),
      ];
      expect(
        completeSince(full, _recorded, _now),
        _now.subtract(const Duration(minutes: maxHistoryRecords)),
      );
      expect(completeSince(full.sublist(1), _recorded, _now), _recorded);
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
  group('tracked sessions', () {
    SessionSummary session(String id, DateTime start) => SessionSummary(
      id: id,
      kind: ActivityKind.workout,
      reminderId: 'r',
      title: 'Run',
      placeName: 'Park',
      startedAt: start,
      endedAt: start.add(const Duration(minutes: 30)),
      distanceMeters: 5000,
      end: SessionEnd.stopped,
    );

    test('are listed on the day they started, in time order', () {
      final morning = session('a', _today.add(const Duration(hours: 7)));
      final entries = entriesOn(
        _today,
        reminders: [
          _r([nineToTen]),
        ],
        history: const [],
        now: _now,
        recordedSince: _recorded,
        sessions: [
          morning,
          session('b', _yesterday.add(const Duration(hours: 23))),
          session('c', _tomorrow),
        ],
      );
      expect(entries.map((e) => e.kind), [EntryKind.tracked, EntryKind.missed]);
      final tracked = entries.first;
      expect(tracked.session, same(morning));
      expect(tracked.at, morning.startedAt);
      expect(tracked.title, 'Run');
      expect(tracked.isPast, isTrue);
      expect(tracked.reminder, isNull);
    });

    test('a session going past midnight stays on its first day', () {
      final late = session('a', _yesterday.add(const Duration(hours: 23)));
      List<CalendarEntry> on(DateTime day) => entriesOn(
        day,
        reminders: const [],
        history: const [],
        now: _now,
        sessions: [late],
      );
      expect(on(_yesterday), hasLength(1));
      expect(on(_today), isEmpty);
    });
  });
}
