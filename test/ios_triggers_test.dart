import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/engine/evaluation_log.dart';
import 'package:remind_me/engine/reminder_engine.dart';
import 'package:remind_me/models/condition.dart';
import 'package:remind_me/models/reminder.dart';
import 'package:remind_me/services/evaluation_service.dart';
import 'package:remind_me/services/ios_refresh_service.dart';
import 'package:remind_me/services/time_scheduler.dart';
import 'package:remind_me/services/notification_service.dart';
import 'package:remind_me/services/reminder_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _time = TimeCondition(startMinutes: 540);
const _place = LocationCondition(latitude: 1, longitude: 2);

Reminder _r(
  List<Condition> c, {
  bool? lastState,
  bool enabled = true,
  bool repeat = true,
  Delivery delivery = Delivery.notification,
}) => Reminder(
  id: '1',
  title: 't',
  conditions: c,
  lastState: lastState,
  enabled: enabled,
  repeat: repeat,
  delivery: delivery,
);

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;

  test('isTimeOnly', () {
    expect(_r(const [_time, _time]).isTimeOnly, isTrue);
    expect(_r(const [_time, _place]).isTimeOnly, isFalse);
    expect(_r(const []).isTimeOnly, isFalse);
  });

  test('a hidden Wi-Fi name does not count as disconnected', () {
    final r = _r(const [
      WifiCondition(trigger: WifiTrigger.disconnected),
    ], lastState: false);
    final hidden = SensorSnapshot(now: DateTime(2026), wifiReadable: false);
    final res = evaluateReminders([r], hidden);
    expect(res.fired, isEmpty);
    expect(res.reminders.single.lastState, isFalse);
    expect(
      describeSnapshot(hidden, {ConditionType.wifi}),
      contains('wifi=unreadable'),
    );
    final disconnected = SensorSnapshot(now: DateTime(2026));
    expect(evaluateReminders([r], disconnected).fired, hasLength(1));
  });

  test('refresh is asked for only when it is needed', () {
    bool needed(Reminder r) => IosRefreshService.needsRefresh([r]);
    expect(needed(_r(const [_time])), isFalse);
    expect(needed(_r(const [_place])), isFalse);
    expect(needed(_r(const [_time, _place])), isTrue);
    expect(needed(_r(const [BatteryCondition()])), isTrue);
    expect(needed(_r(const [WifiCondition()], enabled: false)), isFalse);
  });

  test('Android delivers time-only reminders itself unless the OS did', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    expect(isDeliveredByOs(_r(const [_time])), isFalse);
    expect(isDeliveredByOs(_r(const [_time]), byOs: {'1'}), isTrue);
    expect(isDeliveredByOs(_r(const [_time]), byOs: {'2'}), isFalse);
    // Only time-only reminders are handed to the OS.
    expect(isDeliveredByOs(_r(const [_time, _place]), byOs: {'1'}), isFalse);
  });

  group('on iOS', () {
    const notifications = MethodChannel(
      'dexterous.com/flutter/local_notifications',
    );
    const timezone = MethodChannel('flutter_timezone');
    final calls = <MethodCall>[];
    final pending = <int>{};

    Iterable<MethodCall> called(String name) =>
        calls.where((c) => c.method == name);

    setUp(() {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      IOSFlutterLocalNotificationsPlugin.registerWith();
      SharedPreferences.setMockInitialValues({});
      calls.clear();
      pending.clear();
      messenger.setMockMethodCallHandler(timezone, (_) async => 'Asia/Kolkata');
      messenger.setMockMethodCallHandler(notifications, (call) async {
        calls.add(call);
        switch (call.method) {
          case 'zonedSchedule':
            pending.add((call.arguments as Map)['id'] as int);
          case 'cancel':
            pending.remove(call.arguments);
          case 'pendingNotificationRequests':
            return [
              for (final id in pending)
                {'id': id, 'title': 't', 'body': 'b', 'payload': ''},
            ];
          case 'initialize' || 'requestPermissions':
            return true;
        }
        return null;
      });
    });
    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(timezone, null);
      messenger.setMockMethodCallHandler(notifications, null);
    });

    // This threw before, so no reminder could be saved.
    test('notifications set up and ask for permission', () async {
      await NotificationService.instance.requestPermission();
      expect(called('requestPermissions'), hasLength(1));
    });

    test('time-only reminders are left to iOS, others are not', () {
      expect(isDeliveredByOs(_r(const [_time])), isTrue);
      expect(isDeliveredByOs(_r(const [_time, _place])), isFalse);
    });

    test('alarm reminders are shown as notifications', () async {
      await deliver(_r(const [_place], delivery: Delivery.alarm));
      expect(called('show'), hasLength(1));
    });

    test(
      'a reminder is scheduled once and cancelled when turned off',
      () async {
        await TimeScheduler.sync([
          _r(const [_time]),
        ]);
        await TimeScheduler.sync([
          _r(const [_time]),
        ]);
        expect(pending, hasLength(1));
        final args = called('zonedSchedule').first.arguments as Map;
        expect(args['timeZoneName'], 'Asia/Kolkata');
        expect(args['matchDateTimeComponents'], DateTimeComponents.time.index);

        await TimeScheduler.sync([
          _r(const [_time], enabled: false),
        ]);
        expect(pending, isEmpty);
      },
    );

    test('notifications planned by an older version are taken back', () async {
      SharedPreferences.setMockInitialValues({
        'ios_planned_notifications': ['42'],
      });
      pending.add(42);
      await TimeScheduler.sync([]);
      expect(pending, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('ios_planned_notifications'), isNull);
    });

    test('a one-time reminder switches off after delivery', () async {
      final tomorrow = DateTime.now().add(const Duration(days: 1));
      final r = _r([
        TimeCondition(startMinutes: 540, date: tomorrow),
      ], repeat: false);
      await ReminderStore().save([r]);
      await TimeScheduler.sync([r]);
      expect(pending, hasLength(1));
      expect((await ReminderStore().load()).single.enabled, isTrue);

      // Pretend the notification was due a minute ago.
      final prefs = await SharedPreferences.getInstance();
      final due = prefs.getString('ios_one_time_due')!;
      final past = DateTime.now()
          .subtract(const Duration(minutes: 1))
          .millisecondsSinceEpoch;
      await prefs.setString(
        'ios_one_time_due',
        due.replaceFirst(RegExp(r'"at":\d+'), '"at":$past'),
      );
      await TimeScheduler.sync([r]);
      final saved = (await ReminderStore().load()).single;
      expect(saved.enabled, isFalse);
      expect(saved.lastTriggeredAt!.millisecondsSinceEpoch, past);
    });
  });
}
