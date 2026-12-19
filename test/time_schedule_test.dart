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
