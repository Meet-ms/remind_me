import 'dart:convert';

import 'package:alarm/alarm.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/engine/time_schedule.dart';
import 'package:remind_me/models/condition.dart';
import 'package:remind_me/models/reminder.dart';
import 'package:remind_me/models/reminder_sound.dart';
import 'package:remind_me/models/trigger_record.dart';
import 'package:remind_me/services/evaluation_service.dart';
import 'package:remind_me/services/reminder_store.dart';
import 'package:remind_me/services/sound_settings_store.dart';
import 'package:remind_me/services/time_scheduler.dart';
import 'package:remind_me/services/trigger_history_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Stands in for the alarm plugin.
class _FakeAlarms implements PlannedAlarms {
  final armed = <int, AlarmSettings>{};
  final stopped = <int>[];
  var sets = 0;
  var refuse = false;

  @override
  Future<Set<int>> ids() async => armed.keys.toSet();

  @override
  Future<bool> set(AlarmSettings settings) async {
    sets++;
    if (refuse) return false;
    armed[settings.id] = settings;
    return true;
  }

  @override
  Future<void> stop(int id) async {
    stopped.add(id);
    armed.remove(id);
  }
}

/// A one-time [TimeCondition] an hour from now.
TimeCondition _inAnHour() {
  final t = DateTime.now().add(const Duration(hours: 1));
  return TimeCondition(
    startMinutes: t.hour * 60 + t.minute,
    date: DateTime(t.year, t.month, t.day),
  );
}

Reminder _r(
  List<Condition> conditions, {
  String id = '1',
  String title = 't',
  bool repeat = false,
  bool enabled = true,
  Delivery delivery = Delivery.alarm,
}) => Reminder(
  id: id,
  title: title,
  conditions: conditions,
  repeat: repeat,
  enabled: enabled,
  delivery: delivery,
);

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const notifications = MethodChannel(
    'dexterous.com/flutter/local_notifications',
  );
  const timezone = MethodChannel('flutter_timezone');
  final calls = <MethodCall>[];
  final pending = <int>{};
  var exactAllowed = true;
  late _FakeAlarms alarms;

  Iterable<MethodCall> called(String name) =>
      calls.where((c) => c.method == name);

  String scheduleMode(MethodCall c) =>
      ((c.arguments as Map)['platformSpecifics'] as Map)['scheduleMode']
          as String;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    SharedPreferences.setMockInitialValues({});
    calls.clear();
    pending.clear();
    exactAllowed = true;
    TimeScheduler.restartForTest();
    TimeScheduler.alarms = alarms = _FakeAlarms();
    messenger.setMockMethodCallHandler(timezone, (_) async => 'Asia/Kolkata');
    messenger.setMockMethodCallHandler(notifications, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'zonedSchedule':
          if (!exactAllowed && scheduleMode(call) == 'exactAllowWhileIdle') {
            throw PlatformException(code: 'exact_alarms_not_permitted');
          }
          pending.add((call.arguments as Map)['id'] as int);
        case 'cancel':
          pending.remove((call.arguments as Map)['id']);
        case 'pendingNotificationRequests':
          return [
            for (final id in pending)
              {'id': id, 'title': 't', 'body': 'b', 'payload': ''},
          ];
        case 'initialize':
          return true;
      }
      return null;
    });
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TimeScheduler.alarms = const PlannedAlarms();
    messenger.setMockMethodCallHandler(timezone, null);
    messenger.setMockMethodCallHandler(notifications, null);
  });

  group('alarms', () {
    test('are handed to the alarm plugin ahead, once', () async {
      final when = _inAnHour();
      final r = _r([when]);
      await TimeScheduler.sync([r]);
      await TimeScheduler.sync([r]);

      expect(alarms.sets, 1);
      final alarm = alarms.armed.values.single;
      final d = when.date!;
      expect(
        alarm.dateTime,
        DateTime(d.year, d.month, d.day, 0, when.startMinutes),
      );
      expect(alarm.payload, '1');
      // Reminders at the same time keep theirs, and a ring missed while the
      // phone was off comes when it is back on.
      expect(alarm.allowSameSecondScheduling, isTrue);
      expect(alarm.androidStaleAfter, isNull);
      expect(await TimeScheduler.handedOver(), {'1'});
      expect(called('zonedSchedule'), isEmpty);
    });

    test('repeating ones are planned for each ring ahead', () async {
      await TimeScheduler.sync([
        _r(const [TimeCondition(startMinutes: 540)], repeat: true),
      ]);
      expect(alarms.armed, hasLength(alarmPlanDays));
    });

    test('are handed over again when changed or missing', () async {
      final when = _inAnHour();
      await TimeScheduler.sync([
        _r([when]),
      ]);
      final id = alarms.armed.keys.single;

      await TimeScheduler.sync([
        _r([when], title: 'renamed'),
      ]);
      expect(alarms.sets, 2);
      expect(alarms.armed[id]!.notificationSettings.title, 'renamed');

      alarms.armed.clear();
      await TimeScheduler.sync([
        _r([when], title: 'renamed'),
      ]);
      expect(alarms.sets, 3);
      expect(alarms.armed.keys, [id]);

      await SoundSettingsStore().save(
        Delivery.alarm,
        const ReminderSound(kind: SoundKind.file, uri: 'u', name: 'Bell'),
      );
      await TimeScheduler.sync([
        _r([when], title: 'renamed'),
      ]);
      expect(alarms.sets, 4);
    });

    test('taken out of the plan are stopped, unless their time came', () async {
      final when = _inAnHour();
      await TimeScheduler.sync([
        _r([when]),
      ]);
      final id = alarms.armed.keys.single;
      await TimeScheduler.sync([
        _r([when], enabled: false),
      ]);
      expect(alarms.stopped, [id]);
      expect(await TimeScheduler.handedOver(), isEmpty);

      // One that is ringing or snoozed is left to the user.
      alarms.stopped.clear();
      await TimeScheduler.sync([
        _r([when]),
      ]);
      final prefs = await SharedPreferences.getInstance();
      final past = DateTime.now()
          .subtract(const Duration(minutes: 1))
          .millisecondsSinceEpoch;
      await prefs.setString(
        'time_plan',
        prefs
            .getString('time_plan')!
            .replaceFirst(RegExp(r'"at":\d+'), '"at":$past'),
      );
      await TimeScheduler.sync([]);
      expect(alarms.stopped, isEmpty);
    });

    test('refused ones are not counted as handed over', () async {
      final r = _r([_inAnHour()]);
      alarms.refuse = true;
      await TimeScheduler.sync([r]);
      expect(await TimeScheduler.handedOver(), isEmpty);

      alarms.refuse = false;
      await TimeScheduler.sync([r]);
      expect(alarms.sets, 2);
      expect(await TimeScheduler.handedOver(), {'1'});
    });

    test('two reminders at the same minute each get one', () async {
      final when = _inAnHour();
      await TimeScheduler.sync([
        _r([when], id: 'a'),
        _r([when], id: 'b'),
      ]);
      expect(
        alarms.armed.values.map((a) => a.payload),
        unorderedEquals(['a', 'b']),
      );
    });
  });

  group('notifications', () {
    test('are scheduled exactly, once, and again if missing', () async {
      final r = _r([_inAnHour()], delivery: Delivery.notification);
      await TimeScheduler.sync([r]);
      await TimeScheduler.sync([r]);
      expect(called('zonedSchedule'), hasLength(1));
      expect(
        scheduleMode(called('zonedSchedule').single),
        'exactAllowWhileIdle',
      );
      expect(alarms.armed, isEmpty);

      pending.clear();
      await TimeScheduler.sync([r]);
      expect(called('zonedSchedule'), hasLength(2));
      expect(await TimeScheduler.handedOver(), {'1'});
    });

    test('are handed over again after the app restarts', () async {
      // A force stop deletes them from Android; the plugin still lists them.
      final r = _r([_inAnHour()], delivery: Delivery.notification);
      await TimeScheduler.sync([r]);
      TimeScheduler.restartForTest();
      await TimeScheduler.sync([r]);
      expect(called('zonedSchedule'), hasLength(2));
      await TimeScheduler.sync([r]);
      expect(called('zonedSchedule'), hasLength(2));
    });

    test('fall back to inexact without the exact alarm permission', () async {
      exactAllowed = false;
      await TimeScheduler.sync([
        _r([_inAnHour()], delivery: Delivery.notification),
      ]);
      expect(called('zonedSchedule').map(scheduleMode), [
        'exactAllowWhileIdle',
        'inexactAllowWhileIdle',
      ]);
      expect(pending, hasLength(1));
      expect(await TimeScheduler.handedOver(), {'1'});
    });

    test('a daily one repeats by itself', () async {
      await TimeScheduler.sync([
        _r(
          const [TimeCondition(startMinutes: 540)],
          repeat: true,
          delivery: Delivery.notification,
        ),
      ]);
      final args = called('zonedSchedule').single.arguments as Map;
      expect(args['matchDateTimeComponents'], DateTimeComponents.time.index);
    });
  });

  test('cancelFor takes back only that reminder\'s deliveries', () async {
    final when = _inAnHour();
    await TimeScheduler.sync([
      _r([when], id: 'a'),
      _r([when], id: 'b'),
      _r([when], id: 'c', delivery: Delivery.notification),
    ]);
    final a = alarms.armed.entries.singleWhere((e) => e.value.payload == 'a');
    await TimeScheduler.cancelFor('a');
    await TimeScheduler.cancelFor('c');
    expect(alarms.stopped, [a.key]);
    expect(alarms.armed.values.single.payload, 'b');
    expect(pending, isEmpty);
    expect(await TimeScheduler.handedOver(), {'b'});
  });

  group('what the OS delivered', () {
    // Due all day today, from midnight.
    final today = DateTime.now();
    final r = _r([
      TimeCondition(
        startMinutes: 0,
        date: DateTime(today.year, today.month, today.day),
      ),
    ]);
    final start = DateTime(today.year, today.month, today.day);

    Future<void> handedOverAt(DateTime at) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'ios_history_plan',
        jsonEncode([
          {
            ...TriggerRecord(
              id: r.id,
              title: r.title,
              delivery: r.delivery,
              at: at,
            ).toJson(),
            'repeat': 'none',
          },
        ]),
      );
      await prefs.setString(
        'ios_one_time_due',
        jsonEncode({
          r.id: {
            'definition': r.definitionKey,
            'at': at.millisecondsSinceEpoch,
          },
        }),
      );
    }

    test('is not delivered again, and recorded once', () async {
      await handedOverAt(start);
      final now = DateTime.now();
      final byOs = await TimeScheduler.deliveredByOs([r], now);
      expect(byOs, {'1'});
      expect(isDeliveredByOs(r, byOs: byOs), isTrue);
      await TimeScheduler.deliveredByOs([r], now);
      expect(await TriggerHistoryStore().load(), hasLength(1));
    });

    test('only counts for the start it was handed over for', () async {
      await handedOverAt(start.subtract(const Duration(days: 1)));
      expect(await TimeScheduler.deliveredByOs([r], DateTime.now()), isEmpty);
    });

    test('switches a one-time alarm off', () async {
      await handedOverAt(start);
      await ReminderStore().save([r]);
      await TimeScheduler.sync([r]);
      final saved = (await ReminderStore().load()).single;
      expect(saved.enabled, isFalse);
      expect(saved.lastTriggeredAt, start);
    });
  });
}
