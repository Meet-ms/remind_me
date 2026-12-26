import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/models/reminder.dart';
import 'package:remind_me/models/trigger_record.dart';
import 'package:remind_me/services/ios_time_scheduler.dart';
import 'package:remind_me/services/trigger_history_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

TriggerRecord _record(DateTime at) => TriggerRecord(
  id: '1',
  title: 'Water plants',
  delivery: Delivery.alarm,
  at: at,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final store = TriggerHistoryStore();
  final hourAgo = DateTime.now().subtract(const Duration(hours: 1));

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('saves and loads records', () async {
    await store.add([_record(hourAgo)]);
    final loaded = (await store.load()).single;
    expect(loaded.title, 'Water plants');
    expect(loaded.delivery, Delivery.alarm);
  });

  test('unreadable history loads as empty', () async {
    SharedPreferences.setMockInitialValues({'trigger_history_v1': 'nonsense'});
    expect(await store.load(), isEmpty);
  });

  test('cleared records do not come back', () async {
    await store.add([_record(hourAgo)]);
    await store.clear();
    await store.add([_record(hourAgo)]);
    expect(await store.load(), isEmpty);
  });

  test('notes when recording started, and restarts it on clear', () async {
    final before = DateTime.now().millisecondsSinceEpoch;
    final started = await store.startedAt();
    expect(started.millisecondsSinceEpoch, greaterThanOrEqualTo(before));
    expect(await store.startedAt(), started);

    await Future<void>.delayed(const Duration(milliseconds: 5));
    await store.clear();
    expect((await store.startedAt()).isAfter(started), isTrue);
  });

  test('keeps a start saved by an earlier run', () async {
    final earlier = DateTime(2026, 12, 1);
    SharedPreferences.setMockInitialValues({
      'trigger_history_started': earlier.millisecondsSinceEpoch,
    });
    expect(await store.startedAt(), earlier);
  });

  test('records what iOS delivered on its own, once', () async {
    SharedPreferences.setMockInitialValues({
      'ios_history_plan': jsonEncode([
        {..._record(hourAgo).toJson(), 'repeat': 'none'},
      ]),
    });
    await IosTimeScheduler.recordDeliveries();
    await IosTimeScheduler.recordDeliveries();
    expect(await store.load(), hasLength(1));
  });

  test('records what iOS delivered since the last scheduling, once', () async {
    SharedPreferences.setMockInitialValues({
      'ios_history_plan': jsonEncode([
        {..._record(hourAgo).toJson(), 'repeat': 'none'},
      ]),
    });
    await IosTimeScheduler.sync([]);
    await IosTimeScheduler.sync([]);
    expect(await store.load(), hasLength(1));
  });
}
