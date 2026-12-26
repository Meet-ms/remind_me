import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/engine/monitoring_status.dart';
import 'package:remind_me/engine/service_plan.dart';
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
  const wifi = WifiCondition(ssid: 'Home');

  String status(List<Reminder> reminders, {bool locationUsable = true}) =>
      monitoringStatus(reminders, locationUsable: locationUsable);

  group('monitoringStatus', () {
    test('counts the active reminders, never naming them', () {
      expect(status([_r(battery)]), '1 reminder active');
      expect(status([_r(battery), _r(battery)]), '2 reminders active');
      expect(status([_r(place)]), isNot(contains('Secret')));
    });

    test('says "using location" for a location trigger it can use', () {
      expect(
        status([_r(battery), _r(place)]),
        '2 reminders active · using location',
      );
    });

    test('says "needs location" for a location trigger it cannot use', () {
      expect(
        status([_r(battery), _r(place)], locationUsable: false),
        '2 reminders active · needs location',
      );
    });

    test('mentions location for Wi-Fi only when it is missing', () {
      expect(status([_r(wifi)]), '1 reminder active');
      expect(
        status([_r(wifi)], locationUsable: false),
        '1 reminder active · needs location',
      );
      expect(
        status([_r(wifi), _r(place)]),
        '2 reminders active · using location',
      );
    });

    test('never mentions location when no active reminder needs it', () {
      expect(status([_r(battery)], locationUsable: false), '1 reminder active');
      expect(
        status([
          _r(battery),
          _r(place, enabled: false),
          _r(wifi, enabled: false),
        ], locationUsable: false),
        '1 reminder active',
      );
      expect(
        status([_r(const TimeCondition(startMinutes: 540))]),
        '1 reminder active',
      );
    });
  });

  group('monitoringCanUseLocation', () {
    bool canUse({
      bool switchedOn = true,
      LocationAccess access = LocationAccess.always,
      bool withLocationType = true,
    }) => monitoringCanUseLocation(
      switchedOn: switchedOn,
      access: access,
      withLocationType: withLocationType,
    );

    test('needs the Location switch on', () {
      expect(canUse(), isTrue);
      expect(canUse(switchedOn: false), isFalse);
    });

    test('needs the permission', () {
      expect(canUse(access: LocationAccess.none), isFalse);
    });

    test('with "While using" only, needs the location type', () {
      expect(canUse(access: LocationAccess.whileInUse), isTrue);
      expect(
        canUse(access: LocationAccess.whileInUse, withLocationType: false),
        isFalse,
      );
      // "All the time" works without it, for Wi-Fi-only monitoring.
      expect(canUse(withLocationType: false), isTrue);
    });
  });
}
