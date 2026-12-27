import 'dart:convert';

import 'package:alarm/alarm.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../engine/time_schedule.dart';
import '../models/reminder.dart';
import '../models/reminder_sound.dart';
import '../models/trigger_record.dart';
import '../utils/stable_hash.dart';
import 'alarm_service.dart';
import 'app_log.dart';
import 'notification_service.dart';
import 'reminder_store.dart';
import 'sound_settings_store.dart';
import 'trigger_history_store.dart';

bool get _isIos => defaultTargetPlatform == TargetPlatform.iOS;

/// What [TimeScheduler] needs of the alarm plugin; replaced in tests.
class PlannedAlarms {
  const PlannedAlarms();

  /// The ids of the alarms the plugin holds: due, ringing or snoozed.
  Future<Set<int>> ids() async => {
    for (final a in await Alarm.getAlarms()) a.id,
  };

  /// Arms [settings]. False if Android refused it.
  Future<bool> set(AlarmSettings settings) async {
    await AlarmService.ensureInit();
    return Alarm.set(alarmSettings: settings);
  }

  Future<void> stop(int id) async {
    await AlarmService.ensureInit();
    await Alarm.stop(id);
  }
}

enum _Kind { notification, alarm }

/// A notification or alarm handed to the OS, as remembered between syncs.
class _Handed {
  const _Handed({
    required this.kind,
    required this.id,
    required this.reminderId,
    required this.at,
    required this.signature,
    required this.ok,
  });

  final _Kind kind;
  final int id;
  final String reminderId;

  /// When it is first due.
  final DateTime at;

  /// What it was handed over with; a change hands it over again.
  final String signature;

  /// Whether the OS took it.
  final bool ok;

  String get key => '${kind.name}:$id';

  _Handed withOk(bool ok) => _Handed(
    kind: kind,
    id: id,
    reminderId: reminderId,
    at: at,
    signature: signature,
    ok: ok,
  );

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'id': id,
    'reminder': reminderId,
    'at': at.millisecondsSinceEpoch,
    'signature': signature,
    'ok': ok,
  };

  factory _Handed.fromJson(Map<String, dynamic> j) => _Handed(
    kind: _Kind.values.byName(j['kind'] as String),
    id: j['id'] as int,
    reminderId: j['reminder'] as String,
    at: DateTime.fromMillisecondsSinceEpoch(j['at'] as int),
    signature: j['signature'] as String,
    ok: j['ok'] as bool,
  );
}

/// Hands time-only reminders to the OS ahead of time. iOS does not run the
/// app at a set time, and Android pauses the app's own checks while the phone
/// sleeps (Doze), so the OS delivers them by itself:
/// - on iOS, as notifications, alarms included;
/// - on Android, notifications through the notification plugin and alarms
///   through the alarm plugin, both with exact alarms that go off in Doze.
///
/// What was handed over is recorded in the history once its time has passed,
/// and one-time reminders then switch off, as the app may not have run then.
class TimeScheduler {
  static const _planKey = 'time_plan';

  /// The notification ids older versions handed to iOS.
  static const _legacyPlannedKey = 'ios_planned_notifications';
  static const _oneTimeKey = 'ios_one_time_due';
  static const _historyKey = 'ios_history_plan';

  @visibleForTesting
  static PlannedAlarms alarms = const PlannedAlarms();

  // Force-stopping the app (by the user, or by some phones' battery savers)
  // deletes its scheduled notifications from Android, yet the notification
  // plugin still lists them as pending. So the first sync after the app
  // starts hands them all over again. The alarm plugin re-arms its own alarms
  // when it starts.
  static bool _notificationsRearmed = false;

  /// Makes the next sync act as the first one after the app started.
  @visibleForTesting
  static void restartForTest() => _notificationsRearmed = false;

  // Syncs within one isolate run one at a time.
  static Future<void> _queue = Future.value();

  static Future<void> _enqueue(String what, Future<void> Function() body) {
    final run = _queue.then((_) async {
      try {
        await body();
      } catch (e, st) {
        AppLog.log('time', '$what failed: $e\n$st');
      }
    });
    _queue = run;
    return run;
  }

  /// Brings what the OS holds in step with [reminders] and switches off
  /// one-time reminders whose time has passed. Never throws.
  static Future<void> sync(List<Reminder> reminders) =>
      _enqueue('scheduling time reminders', () => _sync(reminders));

  /// Takes back what was handed over for [reminderId], shown or not, for
  /// example when it is deleted, switched off or edited. The next [sync]
  /// hands over what is still wanted.
  static Future<void> cancelFor(String reminderId) =>
      _enqueue('cancelling time reminders', () async {
        final prefs = await _prefs();
        await _recordDeliveries(prefs, DateTime.now());
        final plan = _loadPlan(prefs);
        final mine = plan.values.where((h) => h.reminderId == reminderId);
        for (final h in mine.toList()) {
          switch (h.kind) {
            case _Kind.notification:
              await NotificationService.instance.cancel(h.id);
            case _Kind.alarm:
              await alarms.stop(h.id);
          }
          plan.remove(h.key);
        }
        await _savePlan(prefs, plan.values);
        // So none of it is recorded as delivered.
        await prefs.setString(
          _historyKey,
          jsonEncode([
            for (final e in _decodeList(prefs.getString(_historyKey)))
              if (e['id'] != reminderId) e,
          ]),
        );
        await prefs.setString(
          _oneTimeKey,
          jsonEncode({
            for (final MapEntry(:key, :value) in _decodeDueRaw(
              prefs.getString(_oneTimeKey),
            ).entries)
              if (key != reminderId) key: value,
          }),
        );
      });

  /// Adds to history what the OS has delivered since the last scheduling, so
  /// the calendar doesn't list it as missed. Safe to repeat.
  static Future<void> recordDeliveries() async {
    try {
      await _recordDeliveries(await _prefs(), DateTime.now());
    } catch (e, st) {
      AppLog.log('time', 'recording deliveries failed: $e\n$st');
    }
  }

  /// Which of the time-only [fired] reminders the OS delivered by itself at
  /// the start of the time they are due, as handed over. Read from the
  /// history rather than the plan, which drops what has come due: a pass in
  /// another isolate may have synced in the meantime.
  static Future<Set<String>> deliveredByOs(
    Iterable<Reminder> fired,
    DateTime now,
  ) async {
    final timeOnly = fired.where((r) => r.isTimeOnly).toList();
    if (timeOnly.isEmpty) return const {};
    await _recordDeliveries(await _prefs(), now);
    final delivered = {
      for (final t in await TriggerHistoryStore().load())
        (t.id, t.at.millisecondsSinceEpoch),
    };
    return {
      for (final r in timeOnly)
        if (lastStart(r, now) case final start?
            when delivered.contains((r.id, start.millisecondsSinceEpoch)))
          r.id,
    };
  }

  /// The reminders all of whose coming deliveries the OS took, as of the
  /// last [sync].
  static Future<Set<String>> handedOver() async {
    try {
      final plan = _loadPlan(await _prefs()).values;
      final refused = {
        for (final h in plan)
          if (!h.ok) h.reminderId,
      };
      return {
        for (final h in plan)
          if (h.ok && !refused.contains(h.reminderId)) h.reminderId,
      };
    } catch (e) {
      AppLog.log('time', 'reading what the OS delivers failed: $e');
      return const {};
    }
  }

  static Future<SharedPreferences> _prefs() async {
    final prefs = await SharedPreferences.getInstance();
    // Other isolates (UI, service, geofence events) write these too.
    await prefs.reload();
    return prefs;
  }

  // The OS does not say what it delivered, so it is worked out from what was
  // handed over last time.
  static Future<void> _recordDeliveries(
    SharedPreferences prefs,
    DateTime now,
  ) => TriggerHistoryStore().add(_delivered(prefs.getString(_historyKey), now));

  static Future<void> _sync(List<Reminder> reminders) async {
    final now = DateTime.now();
    final prefs = await _prefs();
    await _recordDeliveries(prefs, now);
    final done = deliveredOneTimes(
      _decodeDue(prefs.getString(_oneTimeKey)),
      reminders,
      now,
    );
    var current = reminders;
    if (done.isNotEmpty) {
      current = await ReminderStore().update(
        (all) => [
          for (final r in all)
            if (done[r.id] case final at?)
              r.copyWith(enabled: false, lastTriggeredAt: at)
            else
              r,
        ],
      );
      AppLog.log('time', 'one-time reminders delivered: ${done.length}');
    }

    final sounds = {
      for (final d in Delivery.values) d: await SoundSettingsStore().load(d),
    };
    final wanted = <String, (PlannedDelivery, _Handed)>{};
    void want(_Kind kind, int id, PlannedDelivery p) {
      final r = p.reminder;
      final h = _Handed(
        kind: kind,
        id: id,
        reminderId: r.id,
        at: p.at,
        signature: jsonEncode([r.definitionKey, sounds[r.delivery]!.toJson()]),
        ok: false,
      );
      wanted[h.key] = (p, h);
    }

    // iOS shows alarms as notifications.
    final asNotifications = _isIos
        ? current
        : current.where((r) => r.delivery == Delivery.notification);
    for (final p in planTimeNotifications(asNotifications, now)) {
      want(_Kind.notification, NotificationService.idFor(p.key), p);
    }
    if (!_isIos) {
      final asAlarms = current.where((r) => r.delivery == Delivery.alarm);
      for (final p in planTimeAlarms(asAlarms, now)) {
        want(_Kind.alarm, stableHash('alarm:${p.key}'), p);
      }
    }

    final previous = _loadPlan(prefs);
    // Saved first, so a failure below cannot leave anything untracked.
    await _savePlan(prefs, [
      ...previous.values,
      for (final (_, h) in wanted.values)
        if (!previous.containsKey(h.key)) h,
    ]);
    await prefs.remove(_legacyPlannedKey);

    final stale = [
      for (final h in previous.values)
        if (!wanted.containsKey(h.key)) h,
    ];
    final notifications = NotificationService.instance;
    await notifications.cancelPending({
      for (final h in stale)
        if (h.kind == _Kind.notification) h.id,
    });
    for (final h in stale) {
      // One whose time has come is ringing, snoozed or over: the user's.
      if (h.kind == _Kind.alarm && h.at.isAfter(now)) await alarms.stop(h.id);
    }

    // iOS has always been handed everything again; Android is synced every
    // minute, so only what changed or went missing is handed over again.
    bool wants(_Kind kind) => wanted.values.any((w) => w.$2.kind == kind);
    final pending =
        !_isIos && _notificationsRearmed && wants(_Kind.notification)
        ? await notifications.pendingIds()
        : const <int>{};
    final armed = wants(_Kind.alarm) ? await alarms.ids() : const <int>{};
    final result = <_Handed>[];
    final handed = <PlannedDelivery>[];
    var changed = 0;
    var refused = 0;
    for (final (p, h) in wanted.values) {
      final before = previous[h.key];
      final held = switch (h.kind) {
        _Kind.notification => pending.contains(h.id),
        _Kind.alarm => armed.contains(h.id),
      };
      final upToDate =
          !_isIos &&
          held &&
          before != null &&
          before.ok &&
          before.signature == h.signature;
      if (!upToDate) changed++;
      final ok = upToDate || await _handOver(p, h, sounds);
      if (!ok) refused++;
      result.add(h.withOk(ok));
      if (ok) handed.add(p);
    }
    _notificationsRearmed = true;
    await _savePlan(prefs, result);

    await prefs.setString(
      _oneTimeKey,
      jsonEncode({
        for (final p in handed)
          if (!p.reminder.repeat)
            p.reminder.id: {
              'definition': p.reminder.definitionKey,
              'at': p.at.millisecondsSinceEpoch,
            },
      }),
    );
    await prefs.setString(
      _historyKey,
      jsonEncode([
        for (final p in handed)
          {
            ...TriggerRecord(
              id: p.reminder.id,
              title: p.reminder.title,
              delivery: p.reminder.delivery,
              at: p.at,
            ).toJson(),
            'repeat': p.repeat.name,
          },
      ]),
    );
    if (_isIos || changed > 0 || refused > 0 || stale.isNotEmpty) {
      final alarmCount = result.where((h) => h.kind == _Kind.alarm).length;
      AppLog.log(
        'time',
        'with the OS: ${result.length - alarmCount} notification(s), '
            '$alarmCount alarm(s); $changed new or changed, '
            '${stale.length} taken back'
            '${refused > 0 ? ', $refused REFUSED' : ''}',
      );
    }
  }

  /// Hands [p] to the OS. False, and logged, if that failed.
  static Future<bool> _handOver(
    PlannedDelivery p,
    _Handed h,
    Map<Delivery, ReminderSound> sounds,
  ) async {
    final r = p.reminder;
    try {
      switch (h.kind) {
        case _Kind.notification:
          await NotificationService.instance.schedulePlanned(p);
          return true;
        case _Kind.alarm:
          final ok = await alarms.set(
            AlarmService.settingsFor(
              reminderId: r.id,
              title: r.title,
              note: r.note,
              sound: sounds[Delivery.alarm]!,
              at: p.at,
              id: h.id,
            ),
          );
          if (!ok) AppLog.log('time', 'Android refused the alarm "${r.title}"');
          return ok;
      }
    } catch (e) {
      AppLog.log('time', 'handing "${r.title}" to the OS failed: $e');
      return false;
    }
  }

  static Map<String, _Handed> _loadPlan(SharedPreferences prefs) {
    final plan = <String, _Handed>{
      // Handed over by an older version: cancelled once no longer wanted.
      for (final id in prefs.getStringList(_legacyPlannedKey) ?? const [])
        if (int.tryParse(id) case final id?)
          'notification:$id': _Handed(
            kind: _Kind.notification,
            id: id,
            reminderId: '',
            at: DateTime.fromMillisecondsSinceEpoch(0),
            signature: '',
            ok: true,
          ),
    };
    for (final e in _decodeList(prefs.getString(_planKey))) {
      try {
        final h = _Handed.fromJson(e);
        plan[h.key] = h;
      } catch (_) {
        // An unreadable entry is dropped; the next sync hands it over again.
      }
    }
    return plan;
  }

  static Future<void> _savePlan(
    SharedPreferences prefs,
    Iterable<_Handed> plan,
  ) => prefs.setString(_planKey, jsonEncode([for (final h in plan) h]));

  static List<Map<String, dynamic>> _decodeList(String? raw) {
    if (raw == null) return const [];
    try {
      return [
        for (final e in jsonDecode(raw) as List)
          Map<String, dynamic>.from(e as Map),
      ];
    } catch (_) {
      return const [];
    }
  }

  static List<TriggerRecord> _delivered(String? raw, DateTime now) {
    try {
      return [
        for (final e in _decodeList(raw))
          for (final at in deliveryTimes(
            TriggerRecord.fromJson(e).at,
            PlanRepeat.values.byName(e['repeat'] as String),
            now,
          ))
            TriggerRecord.fromJson({...e, 'at': at.millisecondsSinceEpoch}),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Definitions stored by older versions include the reminder's sound.
  static String _withoutSound(String definition) => jsonEncode(
    (jsonDecode(definition) as Map<String, dynamic>)..remove('sound'),
  );

  static Map<String, dynamic> _decodeDueRaw(String? raw) {
    if (raw == null) return {};
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  static Map<String, OneTimeDue> _decodeDue(String? raw) {
    if (raw == null) return {};
    try {
      return (jsonDecode(raw) as Map<String, dynamic>).map(
        (id, v) => MapEntry(id, (
          definition: _withoutSound((v as Map)['definition'] as String),
          at: DateTime.fromMillisecondsSinceEpoch(v['at'] as int),
        )),
      );
    } catch (_) {
      return {};
    }
  }
}
