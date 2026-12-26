import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/engine/service_plan.dart';
import 'package:remind_me/models/condition.dart';
import 'package:remind_me/models/reminder.dart';

const _battery = BatteryCondition();
const _place = LocationCondition(latitude: 1, longitude: 2);

Reminder _r(List<Condition> conditions, {bool enabled = true}) => Reminder(
  id: '1',
  title: 'Secret',
  conditions: conditions,
  enabled: enabled,
);

void main() {
  group('shouldRun', () {
    test('is false without enabled reminders that have triggers', () {
      expect(ServicePlan([]).shouldRun, isFalse);
      expect(
        ServicePlan([
          _r([_battery], enabled: false),
        ]).shouldRun,
        isFalse,
      );
      expect(ServicePlan([_r([])]).shouldRun, isFalse);
    });

    test('is true for any enabled reminder with a trigger', () {
      expect(
        ServicePlan([
          _r([_battery]),
        ]).shouldRun,
        isTrue,
      );
      expect(
        ServicePlan([
          _r([_place]),
        ]).shouldRun,
        isTrue,
      );
    });
  });

  group('usesLocation', () {
    test('counts only enabled reminders', () {
      expect(
        ServicePlan([
          _r([_battery]),
        ]).usesLocation,
        isFalse,
      );
      expect(
        ServicePlan([
          _r([_place], enabled: false),
        ]).usesLocation,
        isFalse,
      );
      expect(
        ServicePlan([
          _r([_battery]),
          _r([_battery, _place]),
        ]).usesLocation,
        isTrue,
      );
    });
  });

  group('locationType', () {
    final location = ServicePlan([
      _r([_place]),
    ]);

    test('from the app, any location access is enough', () {
      expect(
        location.locationType(LocationAccess.always, inBackground: false),
        isTrue,
      );
      expect(
        location.locationType(LocationAccess.whileInUse, inBackground: false),
        isTrue,
      );
      expect(
        location.locationType(LocationAccess.none, inBackground: false),
        isFalse,
      );
    });

    test('in the background, only "all the time" access', () {
      expect(
        location.locationType(LocationAccess.always, inBackground: true),
        isTrue,
      );
      expect(
        location.locationType(LocationAccess.whileInUse, inBackground: true),
        isFalse,
      );
      expect(
        location.locationType(LocationAccess.none, inBackground: true),
        isFalse,
      );
    });

    test('never without an enabled location reminder', () {
      for (final plan in [
        ServicePlan([
          _r([_battery]),
        ]),
        ServicePlan([
          _r([_place], enabled: false),
        ]),
        ServicePlan([]),
      ]) {
        for (final inBackground in [false, true]) {
          expect(
            plan.locationType(
              LocationAccess.always,
              inBackground: inBackground,
            ),
            isFalse,
          );
        }
      }
    });
  });

  group('syncAction', () {
    final needed = ServicePlan([
      _r([_place]),
    ]);
    final notNeeded = ServicePlan([]);

    ServiceAction action(
      ServicePlan plan, {
      required bool running,
      bool runningWithLocation = false,
      bool wantsLocationType = false,
    }) => plan.syncAction(
      running: running,
      runningWithLocation: runningWithLocation,
      wantsLocationType: wantsLocationType,
    );

    test('starts a needed service that is not running', () {
      expect(action(needed, running: false), ServiceAction.start);
      expect(
        action(needed, running: false, wantsLocationType: true),
        ServiceAction.start,
      );
    });

    test('leaves alone a service nothing needs that is not running', () {
      expect(action(notNeeded, running: false), ServiceAction.none);
      expect(
        action(notNeeded, running: false, runningWithLocation: true),
        ServiceAction.none,
      );
    });

    test('stops a running service nothing needs', () {
      expect(action(notNeeded, running: true), ServiceAction.stop);
      expect(
        action(notNeeded, running: true, runningWithLocation: true),
        ServiceAction.stop,
      );
    });

    test('restarts a running service only to add the location type', () {
      expect(
        action(needed, running: true, wantsLocationType: true),
        ServiceAction.restart,
      );
      expect(
        action(
          needed,
          running: true,
          runningWithLocation: true,
          wantsLocationType: true,
        ),
        ServiceAction.evaluate,
      );
      // A type it no longer needs does no harm, so no restart to drop it.
      expect(
        action(needed, running: true, runningWithLocation: true),
        ServiceAction.evaluate,
      );
      expect(action(needed, running: true), ServiceAction.evaluate);
    });
  });
  group('tracking', () {
    test('runs the service with location while a session is tracked', () {
      final plan = ServicePlan([], tracking: true);
      expect(plan.shouldRun, isTrue);
      expect(plan.usesLocation, isTrue);
      final withBattery = ServicePlan([
        _r([_battery]),
      ], tracking: true);
      expect(withBattery.usesLocation, isTrue);
    });

    test('changes nothing when not tracking', () {
      expect(ServicePlan([]).shouldRun, isFalse);
      expect(
        ServicePlan([
          _r([_battery]),
        ]).usesLocation,
        isFalse,
      );
    });
  });
}
