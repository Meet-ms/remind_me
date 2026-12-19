import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remind_me/models/condition.dart';
import 'package:remind_me/models/reminder.dart';
import 'package:remind_me/models/reminder_sound.dart';
import 'package:remind_me/services/ios_time_scheduler.dart';
import 'package:remind_me/services/notification_service.dart';
import 'package:remind_me/services/reminder_store.dart';
import 'package:remind_me/services/sound_picker.dart';
import 'package:remind_me/services/sound_settings_store.dart';
import 'package:remind_me/ui/settings_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

ReminderSound _sound(String name) =>
    ReminderSound(kind: SoundKind.file, uri: name, name: name);

Reminder _reminder({Delivery delivery = Delivery.notification}) => Reminder(
  id: '1',
  title: 't',
  conditions: const [BatteryCondition()],
  delivery: delivery,
);

/// A reminder as saved by versions that kept the sound on each reminder.
Map<String, dynamic> _old(Delivery delivery, ReminderSound sound) => {
  ..._reminder(delivery: delivery).toJson(),
  'sound': sound.toJson(),
};

void _storeOld(List<Map<String, dynamic>> reminders) =>
    SharedPreferences.setMockInitialValues({
      ReminderStore.storageKey: jsonEncode(reminders),
    });

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  final store = SoundSettingsStore();

  Future<String> name(Delivery d) async => (await store.load(d)).name;

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('each sound is saved and loaded on its own', () async {
    expect((await store.load(Delivery.alarm)).isDefault, isTrue);
    await store.save(Delivery.alarm, _sound('a.wav'));
    expect(await name(Delivery.alarm), 'a.wav');
    expect((await store.load(Delivery.notification)).isDefault, isTrue);
  });

  test('takes over the first custom sound of each delivery type', () async {
    _storeOld([
      _old(Delivery.notification, ReminderSound.defaultSound),
      _old(Delivery.notification, _sound('first')),
      _old(Delivery.notification, _sound('second')),
      _old(Delivery.alarm, _sound('ring')),
    ]);
    expect(await name(Delivery.notification), 'first');
    expect(await name(Delivery.alarm), 'ring');
  });

  test('saving reminders first keeps the old sounds', () async {
    _storeOld([_old(Delivery.alarm, _sound('ring'))]);
    await ReminderStore().save([_reminder()]);
    expect(await name(Delivery.alarm), 'ring');
  });

  test('a later choice of the default is not overwritten', () async {
    _storeOld([_old(Delivery.alarm, _sound('ring'))]);
    await store.save(Delivery.alarm, ReminderSound.defaultSound);
    expect((await store.load(Delivery.alarm)).isDefault, isTrue);
  });

  test('old reminders with a sound still load', () async {
    _storeOld([_old(Delivery.alarm, _sound('ring'))]);
    final loaded = await ReminderStore().load();
    expect(loaded.single.delivery, Delivery.alarm);
  });

  test('iosSoundProblem', () {
    expect(iosSoundProblem('a.WAV', 3), isNull);
    expect(iosSoundProblem('a.caf', 29.9), isNull);
    expect(iosSoundProblem('a.mp3', 3), contains('WAV'));
    expect(iosSoundProblem('a.wav', 30), contains('30 seconds'));
    expect(iosSoundProblem('a.wav', null), contains('can’t play'));
  });

  group('iOS notifications', () {
    const channel = MethodChannel('dexterous.com/flutter/local_notifications');
    const timezone = MethodChannel('flutter_timezone');
    final calls = <MethodCall>[];

    Map<Object?, Object?> args(String method) =>
        calls.lastWhere((c) => c.method == method).arguments as Map;
    Object? soundOf(String method) =>
        (args(method)['platformSpecifics'] as Map)['sound'];

    setUp(() {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      IOSFlutterLocalNotificationsPlugin.registerWith();
      calls.clear();
      messenger.setMockMethodCallHandler(timezone, (_) async => 'Asia/Kolkata');
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'pendingNotificationRequests') return <Object>[];
        return call.method == 'initialize' ? true : null;
      });
    });
    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(timezone, null);
      messenger.setMockMethodCallHandler(channel, null);
    });

    test('use the sound for their delivery type, also on snooze', () async {
      await store.save(Delivery.notification, _sound('note.wav'));
      await store.save(Delivery.alarm, _sound('ring.wav'));

      await NotificationService.instance.show(_reminder());
      expect(soundOf('show'), 'note.wav');

      await NotificationService.instance.show(
        _reminder(delivery: Delivery.alarm),
      );
      expect(soundOf('show'), 'ring.wav');

      await notificationBackgroundHandler(
        NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotificationAction,
          actionId: 'snooze',
          payload: args('show')['payload'] as String,
        ),
      );
      expect(soundOf('zonedSchedule'), 'ring.wav');
    });

    test('a delivered one-time reminder stays delivered after the '
        'update', () async {
      final r = Reminder(
        id: '1',
        title: 't',
        conditions: const [TimeCondition(startMinutes: 540)],
        repeat: false,
      );
      final oldDefinition = jsonEncode({
        ...jsonDecode(r.definitionKey) as Map<String, dynamic>,
        'sound': ReminderSound.defaultSound.toJson(),
      });
      SharedPreferences.setMockInitialValues({
        'ios_one_time_due': jsonEncode({
          '1': {'definition': oldDefinition, 'at': 0},
        }),
      });
      await ReminderStore().save([r]);

      await IosTimeScheduler.sync([r]);

      expect((await ReminderStore().load()).single.enabled, isFalse);
      expect(calls.where((c) => c.method == 'zonedSchedule'), isEmpty);
    });
  });

  testWidgets(
    'Settings offers system ringtones only on Android',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: SettingsPage()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Alarm sound'));
      await tester.pumpAndSettle();

      expect(find.text('Audio file from device…'), findsOneWidget);
      expect(
        find.text('System ringtone…'),
        defaultTargetPlatform == TargetPlatform.iOS
            ? findsNothing
            : findsOneWidget,
      );
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );
}
