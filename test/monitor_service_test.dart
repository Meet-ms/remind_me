import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/engine/service_plan.dart';
import 'package:remind_me/models/condition.dart';
import 'package:remind_me/models/reminder.dart';
import 'package:remind_me/services/background_service.dart';
import 'package:remind_me/services/reminder_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Stands in for the plugin: records what the app saves and starts.
class _FakeService implements FlutterBackgroundService {
  bool running = false;
  bool refuseStart = false;
  int starts = 0;
  final configs = <AndroidConfiguration>[];
  final invoked = <String>[];

  AndroidConfiguration get saved => configs.last;

  @override
  Future<bool> configure({
    required IosConfiguration iosConfiguration,
    required AndroidConfiguration androidConfiguration,
  }) async {
    configs.add(androidConfiguration);
    return true;
  }

  @override
  Future<bool> startService() async {
    if (refuseStart) {
      throw PlatformException(
        code: '100',
        message: 'ForegroundServiceStartNotAllowedException',
      );
    }
    starts++;
    running = true;
    return true;
  }

  @override
  Future<bool> isRunning() async => running;

  @override
  void invoke(String method, [Map<String, dynamic>? arg]) {
    invoked.add(method);
    if (method == 'stop') running = false;
  }

  @override
  Stream<Map<String, dynamic>?> on(String method) => const Stream.empty();
}

class _FakeInstance implements ServiceInstance {
  bool stopped = false;

  @override
  Future<void> stopSelf() async => stopped = true;

  @override
  void invoke(String method, [Map<String, dynamic>? args]) {}

  @override
  Stream<Map<String, dynamic>?> on(String method) => const Stream.empty();
}

const _battery = BatteryCondition();
const _place = LocationCondition(latitude: 1, longitude: 2);

Reminder _r(Condition condition, {bool enabled = true}) => Reminder(
  id: '1',
  title: 'Secret',
  conditions: [condition],
  enabled: enabled,
);

const _withLocation = [
  AndroidForegroundType.specialUse,
  AndroidForegroundType.location,
];
const _withoutLocation = [AndroidForegroundType.specialUse];

Future<bool?> _savedLocationType() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  return prefs.getBool(MonitorService.locationTypeKey);
}

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const notifications = MethodChannel(
    'dexterous.com/flutter/local_notifications',
  );
  late _FakeService fake;
  var access = LocationAccess.whileInUse;

  setUpAll(() {
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    messenger.setMockMethodCallHandler(
      notifications,
      (call) async => call.method == 'initialize' ? true : null,
    );
  });

  tearDownAll(() => messenger.setMockMethodCallHandler(notifications, null));

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    fake = _FakeService();
    MonitorService.service = fake;
    access = LocationAccess.whileInUse;
    MonitorService.locationAccess = () async => access;
  });

  tearDown(() => debugDefaultTargetPlatformOverride = null);

  group('sync', () {
    test(
      'starts with the location type on "while using" and keeps the restart on',
      () async {
        await MonitorService.sync([_r(_place)]);

        expect(fake.starts, 1);
        expect(fake.saved.foregroundServiceTypes, _withLocation);
        expect(fake.saved.autoStartOnBoot, isTrue);
        expect(await _savedLocationType(), isTrue);
      },
    );

    test('starts without the location type when location is denied', () async {
      access = LocationAccess.none;

      await MonitorService.sync([_r(_place)]);

      expect(fake.starts, 1);
      expect(fake.saved.foregroundServiceTypes, _withoutLocation);
      expect(await _savedLocationType(), isFalse);
    });

    test('restarts a service running without the location type', () async {
      // As after a reboot without "all the time" access, once it is granted.
      SharedPreferences.setMockInitialValues({
        MonitorService.locationTypeKey: false,
      });
      fake.running = true;

      await MonitorService.sync([_r(_place)]);

      expect(fake.invoked, ['stop']);
      expect(fake.starts, 1);
      expect(fake.saved.foregroundServiceTypes, _withLocation);
      expect(await _savedLocationType(), isTrue);
    });

    test(
      'only asks a running service with what it needs to re-check',
      () async {
        SharedPreferences.setMockInitialValues({
          MonitorService.locationTypeKey: true,
        });
        fake.running = true;

        await MonitorService.sync([_r(_place)]);

        expect(fake.invoked, ['evaluate']);
        expect(fake.starts, 0);
        expect(fake.configs, isEmpty);
      },
    );

    test('stops the service and its restart when nothing needs it', () async {
      SharedPreferences.setMockInitialValues({
        MonitorService.locationTypeKey: true,
      });
      fake.running = true;

      await MonitorService.sync([_r(_place, enabled: false)]);

      expect(fake.invoked, ['stop']);
      expect(fake.saved.autoStartOnBoot, isFalse);
      // The saved type still matches what the service ran with.
      expect(fake.saved.foregroundServiceTypes, _withLocation);
      expect(fake.starts, 0);
    });

    test('turns the restart off when nothing runs or needs to', () async {
      await MonitorService.sync([]);

      expect(fake.saved.autoStartOnBoot, isFalse);
      expect(fake.invoked, isEmpty);
      expect(fake.starts, 0);
    });
  });

  group('init', () {
    test('keeps the saved location type and the restart', () async {
      SharedPreferences.setMockInitialValues({
        MonitorService.locationTypeKey: true,
      });
      await ReminderStore().save([_r(_battery)]);

      await MonitorService.init();

      expect(fake.saved.foregroundServiceTypes, _withLocation);
      expect(fake.saved.autoStartOnBoot, isTrue);
      expect(fake.starts, 0);
    });

    test('turns the restart off without reminders', () async {
      await MonitorService.init();

      expect(fake.saved.foregroundServiceTypes, _withoutLocation);
      expect(fake.saved.autoStartOnBoot, isFalse);
    });
  });

  group('startAfterGeofenceEvent', () {
    test('starts a stopped service with location on "all the time"', () async {
      access = LocationAccess.always;
      await ReminderStore().save([_r(_place)]);

      expect(await MonitorService.startAfterGeofenceEvent(), isTrue);
      expect(fake.starts, 1);
      expect(fake.saved.foregroundServiceTypes, _withLocation);
      expect(fake.saved.autoStartOnBoot, isTrue);
      expect(await _savedLocationType(), isTrue);
    });

    test('leaves the location type out on "while using"', () async {
      await ReminderStore().save([_r(_place)]);

      expect(await MonitorService.startAfterGeofenceEvent(), isTrue);
      expect(fake.saved.foregroundServiceTypes, _withoutLocation);
      expect(await _savedLocationType(), isFalse);
    });

    test('does nothing when the service runs already', () async {
      await ReminderStore().save([_r(_place)]);
      fake.running = true;

      expect(await MonitorService.startAfterGeofenceEvent(), isFalse);
      expect(fake.starts, 0);
      expect(fake.invoked, isEmpty);
    });

    test('does nothing when no enabled reminder needs the service', () async {
      await ReminderStore().save([_r(_place, enabled: false)]);

      expect(await MonitorService.startAfterGeofenceEvent(), isFalse);
      expect(fake.starts, 0);
    });

    test('reports a start Android refused instead of throwing', () async {
      await ReminderStore().save([_r(_place)]);
      fake.refuseStart = true;

      expect(await MonitorService.startAfterGeofenceEvent(), isFalse);
    });

    test('does nothing on iOS', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await ReminderStore().save([_r(_place)]);

      expect(await MonitorService.startAfterGeofenceEvent(), isFalse);
      expect(fake.configs, isEmpty);
    });
  });

  test(
    'a service restarted by Android stops if no reminder needs it',
    () async {
      await ReminderStore().save([_r(_battery, enabled: false)]);
      final instance = _FakeInstance();

      await onServiceStart(instance);

      expect(instance.stopped, isTrue);
    },
  );
}
