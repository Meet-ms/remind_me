import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/engine/reminder_order.dart';
import 'package:remind_me/models/condition.dart';
import 'package:remind_me/models/reminder.dart';
import 'package:remind_me/models/trigger_record.dart';

Reminder _r(String id, {bool enabled = true, DateTime? lastTriggeredAt}) =>
    Reminder(
      id: id,
      title: id,
      conditions: const [BatteryCondition()],
      enabled: enabled,
      lastTriggeredAt: lastTriggeredAt,
    );

TriggerRecord _went(String id, DateTime at) =>
    TriggerRecord(id: id, title: id, delivery: Delivery.notification, at: at);

List<String> _ids(List<Reminder> list) => [for (final r in list) r.id];

void main() {
  final monday = DateTime(2026, 12, 14);
  final tuesday = DateTime(2026, 12, 15);
  final wednesday = DateTime(2026, 12, 16);

  test('active reminders come first', () {
    final order = listOrder([
      _r('off', enabled: false, lastTriggeredAt: wednesday),
      _r('on'),
    ], const []);
    expect(_ids(order), ['on', 'off']);
  });

  test('then the one that went off latest', () {
    final order = listOrder([
      _r('a', lastTriggeredAt: monday),
      _r('b', lastTriggeredAt: wednesday),
      _r('c', enabled: false, lastTriggeredAt: monday),
      _r('d', enabled: false, lastTriggeredAt: tuesday),
    ], const []);
    expect(_ids(order), ['b', 'a', 'd', 'c']);
  });

  test('ones that never went off come last, in saved order', () {
    final order = listOrder([
      _r('new'),
      _r('newer'),
      _r('went', lastTriggeredAt: monday),
      _r('newest'),
      _r('off', enabled: false),
      _r('off went', enabled: false, lastTriggeredAt: monday),
    ], const []);
    expect(_ids(order), ['went', 'new', 'newer', 'newest', 'off went', 'off']);
  });

  test('history counts, such as what iOS delivered with the app closed', () {
    final reminders = [
      _r('a', lastTriggeredAt: tuesday),
      _r('b', lastTriggeredAt: monday),
    ];
    final order = listOrder(reminders, [
      _went('b', wednesday),
      _went('a', monday),
      _went('deleted', wednesday),
    ]);
    expect(_ids(order), ['b', 'a']);
    expect(lastWentOff(reminders, [_went('b', wednesday)]), {
      'a': tuesday,
      'b': wednesday,
    });
  });

  test('an empty list stays empty', () {
    expect(listOrder(const [], const []), isEmpty);
  });
}
