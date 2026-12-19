import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/engine/monitoring_status.dart';
import 'package:remind_me/models/condition.dart';
import 'package:remind_me/models/reminder.dart';

Reminder _r(Condition condition, {bool enabled = true}) => Reminder(
  id: '1',
  title: 'Secret',
  conditions: [condition],
  enabled: enabled,
);

void main() {
  const battery = BatteryCondition();
  const place = LocationCondition(latitude: 1, longitude: 2);

  test('counts the active reminders', () {
    expect(monitoringStatus([_r(battery)]), '1 reminder active');
    expect(monitoringStatus([_r(battery), _r(battery)]), '2 reminders active');
  });

  test('mentions location only for an active location trigger', () {
    expect(
      monitoringStatus([_r(battery), _r(place)]),
      '2 reminders active · using location',
    );
    expect(
      monitoringStatus([_r(battery), _r(place, enabled: false)]),
      '1 reminder active',
    );
  });
}
