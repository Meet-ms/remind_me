import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/engine/time_schedule.dart';
import 'package:remind_me/models/condition.dart';
import 'package:remind_me/models/reminder.dart';

Reminder _r(
  List<Condition> conditions, {
  String id = '1',
  bool repeat = true,
  bool enabled = true,
  Combinator combinator = Combinator.all,
}) => Reminder(
  id: id,
  title: 't',
  conditions: conditions,
  repeat: repeat,
  enabled: enabled,
  combinator: combinator,
);

void main() {
  final monday10 = DateTime(2026, 1, 5, 10);
  const nine = TimeCondition(startMinutes: 540);
  const noon = TimeCondition(startMinutes: 720);

  test('a daily reminder is one repeating notification', () {
    final p = planTimeNotifications([
      _r(const [nine]),
    ], monday10).single;
    expect(p.repeat, PlanRepeat.daily);
    expect(p.at, DateTime(2026, 1, 6, 9)); // today's start has passed
    expect(
      planTimeNotifications([
        _r(const [noon]),
      ], monday10).single.at,
      DateTime(2026, 1, 5, 12),
    );
  });

  test('chosen weekdays each get a weekly notification', () {
    final plan = planTimeNotifications([
      _r(const [
        TimeCondition(startMinutes: 540, weekdays: {1, 3}),
      ]),
    ], monday10);
    expect(plan.every((p) => p.repeat == PlanRepeat.weekly), isTrue);
    expect(plan.map((p) => p.at), [
      DateTime(2026, 1, 7, 9),
      DateTime(2026, 1, 12, 9), // this Monday's start has passed
    ]);
  });

  test('a one-time reminder is planned once', () {
    final p = planTimeNotifications([
      _r(const [nine], repeat: false),
    ], monday10).single;
    expect(p.repeat, PlanRepeat.none);
    expect(p.at, DateTime(2026, 1, 6, 9));
  });

  test('dates are planned however far away, and past ones not at all', () {
    TimeCondition on(DateTime d) => TimeCondition(startMinutes: 540, date: d);
    expect(
      planTimeNotifications([
        _r([on(DateTime(2028, 2, 29))]),
      ], monday10).single.at,
      DateTime(2028, 2, 29, 9),
    );
    expect(
      planTimeNotifications([
        _r([on(DateTime(2025, 1, 1))]),
      ], monday10),
      isEmpty,
    );
  });

  test('several conditions fire only when the combination turns true', () {
    const from8on = TimeCondition(startMinutes: 480);
    const wednesdayNine = TimeCondition(startMinutes: 540, weekdays: {3});
    final both = _r(const [from8on, wednesdayNine]);
    expect(upcomingStarts(both, monday10).first, DateTime(2026, 1, 7, 9));

    final any = _r(const [nine, noon], combinator: Combinator.any);
    // Noon adds nothing: the reminder has been true since nine.
    expect(upcomingStarts(any, monday10).take(2), [
      DateTime(2026, 1, 6, 9),
      DateTime(2026, 1, 7, 9),
    ]);
  });

  test('stays within the limit, keeping repeats and then the soonest', () {
    final many = [
      for (var i = 0; i < 10; i++)
        _r(const [nine, nine], id: 'multi$i', combinator: Combinator.any),
      _r(const [nine], id: 'daily'),
    ];
    final plan = planTimeNotifications(many, monday10);
    expect(plan, hasLength(maxPlannedNotifications));
    expect(plan.first.reminder.id, 'daily');
    expect(plan.last.at.isBefore(DateTime(2026, 1, 13)), isTrue);
    expect({for (final p in plan) p.key}, hasLength(plan.length));
  });

  test('ignores disabled and mixed reminders', () {
    expect(
      planTimeNotifications([
        _r(const [nine], enabled: false),
        _r(const [nine, BatteryCondition()]),
      ], monday10),
      isEmpty,
    );
  });

  group('Android alarms', () {
    test('a one-time alarm is planned once, however far away', () {
      final p = planTimeAlarms([
        _r([
          TimeCondition(startMinutes: 540, date: DateTime(2026, 6, 1)),
        ], repeat: false),
      ], monday10).single;
      expect(p.at, DateTime(2026, 6, 1, 9));
      expect(p.repeat, PlanRepeat.none);
    });

    test('a repeating alarm is planned once per ring for the coming days', () {
      final plan = planTimeAlarms([
        _r(const [nine]),
      ], monday10);
      expect(plan, hasLength(alarmPlanDays));
      expect(plan.first.at, DateTime(2026, 1, 6, 9));
      expect(plan.last.at, DateTime(2026, 1, 13, 9));
      expect(plan.every((p) => p.repeat == PlanRepeat.none), isTrue);
      expect({for (final p in plan) p.key}, hasLength(plan.length));
    });

    test('a weekly alarm still has its next ring planned', () {
      final plan = planTimeAlarms([
        _r(const [
          TimeCondition(startMinutes: 540, weekdays: {1}),
        ]),
      ], monday10);
      // This Monday's start has passed; the next is within the days ahead.
      expect(plan.map((p) => p.at), [DateTime(2026, 1, 12, 9)]);
    });

    test('reminders due at the same minute each get their alarm', () {
      final plan = planTimeAlarms([
        _r(const [nine], id: 'a', repeat: false),
        _r(const [nine], id: 'b', repeat: false),
      ], monday10);
      expect(plan.map((p) => p.reminder.id), ['a', 'b']);
      expect(plan.first.key, isNot(plan.last.key));
    });

    test('stays within the limit, soonest first', () {
      final plan = planTimeAlarms([
        for (var i = 0; i < 10; i++) _r(const [nine], id: 'daily$i'),
      ], monday10);
      expect(plan, hasLength(maxPlannedAlarms));
      expect(plan.first.at, DateTime(2026, 1, 6, 9));
      for (var i = 1; i < plan.length; i++) {
        expect(plan[i].at.isBefore(plan[i - 1].at), isFalse);
      }
    });

    test('ignores disabled and mixed reminders', () {
      expect(
        planTimeAlarms([
          _r(const [nine], enabled: false),
          _r(const [nine, BatteryCondition()]),
        ], monday10),
        isEmpty,
      );
    });
  });

  group('wake-ups', () {
    const place = LocationCondition(latitude: 1, longitude: 2);

    test('wake the service when a mixed reminder\'s time starts', () {
      expect(
        nextTimeWake([
          _r(const [noon, place]),
        ], monday10),
        DateTime(2026, 1, 5, 12),
      );
      // Nine has passed today.
      expect(
        nextTimeWake([
          _r(const [nine, place], combinator: Combinator.any),
        ], monday10),
        DateTime(2026, 1, 6, 9),
      );
    });

    test('the soonest start wins', () {
      expect(
        nextTimeWake([
          _r(const [nine, place], id: 'a'),
          _r(const [noon, place], id: 'b'),
        ], monday10),
        DateTime(2026, 1, 5, 12),
      );
    });

    test('skip what the OS delivers, but not what it refused', () {
      final timeOnly = _r(const [noon]);
      expect(nextTimeWake([timeOnly], monday10, handedOver: {'1'}), isNull);
      expect(nextTimeWake([timeOnly], monday10), DateTime(2026, 1, 5, 12));
      // A mixed one is checked by the service whatever the OS holds.
      expect(
        nextTimeWake(
          [
            _r(const [noon, place]),
          ],
          monday10,
          handedOver: {'1'},
        ),
        DateTime(2026, 1, 5, 12),
      );
    });

    test('follow weekdays and dates', () {
      const wednesday = TimeCondition(startMinutes: 540, weekdays: {3});
      expect(
        nextTimeWake([
          _r(const [wednesday, place]),
        ], monday10),
        DateTime(2026, 1, 7, 9),
      );
      // Only Mondays, and this one's start has passed: next week.
      const monday = TimeCondition(startMinutes: 540, weekdays: {1});
      expect(
        nextTimeWake([
          _r(const [monday, place]),
        ], monday10),
        DateTime(2026, 1, 12, 9),
      );
      final later = TimeCondition(startMinutes: 540, date: DateTime(2026, 3));
      expect(
        nextTimeWake([
          _r([later, place]),
        ], monday10),
        DateTime(2026, 3, 1, 9),
      );
      final past = TimeCondition(startMinutes: 540, date: DateTime(2025));
      expect(
        nextTimeWake([
          _r([past, place]),
        ], monday10),
        isNull,
      );
    });

    test('none for disabled reminders or ones without a time', () {
      expect(
        nextTimeWake([
          _r(const [noon, place], enabled: false),
          _r(const [place, BatteryCondition()]),
        ], monday10),
        isNull,
      );
    });
  });

  test('the start of the time a reminder is due', () {
    final daily = _r(const [nine]);
    expect(lastStart(daily, monday10), DateTime(2026, 1, 5, 9));
    expect(lastStart(daily, DateTime(2026, 1, 5, 9)), DateTime(2026, 1, 5, 9));
    // Before today's start: yesterday's.
    expect(lastStart(daily, DateTime(2026, 1, 5, 8)), DateTime(2026, 1, 4, 9));
    final once = _r([
      TimeCondition(startMinutes: 540, date: DateTime(2026, 1, 5)),
    ], repeat: false);
    expect(lastStart(once, monday10), DateTime(2026, 1, 5, 9));
    expect(lastStart(once, DateTime(2026, 1, 5, 8)), isNull);
  });

  test('detects delivered one-time reminders, but not edited ones', () {
    final r = _r(const [nine], repeat: false);
    final at = DateTime(2026, 1, 5, 9);
    final due = {'1': (definition: r.definitionKey, at: at)};
    expect(deliveredOneTimes(due, [r], monday10), {'1': at});
    expect(deliveredOneTimes(due, [r], DateTime(2026, 1, 5, 8)), isEmpty);
    final edited = _r(const [noon], repeat: false);
    expect(deliveredOneTimes(due, [edited], monday10), isEmpty);
    final off = _r(const [nine], repeat: false, enabled: false);
    expect(deliveredOneTimes(due, [off], monday10), isEmpty);
  });
}
