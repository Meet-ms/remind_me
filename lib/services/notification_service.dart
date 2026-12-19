import 'dart:convert';
import 'dart:ui' show Color;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../engine/time_schedule.dart';
import '../models/reminder.dart';
import '../models/reminder_sound.dart';
import '../utils/stable_hash.dart';
import 'sound_settings_store.dart';

const snoozeDuration = Duration(minutes: 10);

const _snoozeActionId = 'snooze';
const _doneActionId = 'done';
const _iosCategoryId = 'reminder';

/// Compact copy of what is needed to show a reminder again (snooze), kept in
/// the notification payload so it works even if the reminder was deleted.
class _Payload {
  _Payload(this.id, this.title, this.note, this.delivery);

  final String id;
  final String title;
  final String note;
  final Delivery delivery;

  factory _Payload.of(Reminder r) =>
      _Payload(r.id, r.title, r.note, r.delivery);

  String encode() => jsonEncode({
    'id': id,
    'title': title,
    'note': note,
    'delivery': delivery.name,
  });

  static _Payload? decode(String? raw) {
    if (raw == null) return null;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      return _Payload(
        j['id'] as String,
        j['title'] as String,
        j['note'] as String,
        Delivery.values.asNameMap()[j['delivery']] ?? Delivery.notification,
      );
    } catch (_) {
      return null;
    }
  }
}

Future<void> _handleResponse(NotificationResponse response) async {
  if (response.actionId != _snoozeActionId) return;
  final payload = _Payload.decode(response.payload);
  if (payload == null) return;
  await NotificationService.instance.init();
  await NotificationService.instance._scheduleSnooze(payload);
}

@pragma('vm:entry-point')
Future<void> notificationBackgroundHandler(NotificationResponse response) =>
    _handleResponse(response);

/// Android drawable for the status bar and drawer: the logo's bell outline.
const notificationIcon = 'ic_stat_remind_me';

/// The logo's purple, behind the outline in the drawer.
const notificationColor = Color(0xFF9B5CF6);

class NotificationService {
  static const _logo = 'ic_notification_logo';
  NotificationService._();
  static final instance = NotificationService._();

  static const defaultChannelId = 'reminders';
  static const serviceChannelId = 'remind_me_service';
  static const serviceNotificationId = 888;
  static const _soundChannelPrefix = 'reminders_';

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  static int idFor(String reminderId) => stableHash(reminderId);

  Future<void> init() async {
    if (_ready) return;
    await _plugin.initialize(
      settings: InitializationSettings(
        android: const AndroidInitializationSettings(notificationIcon),
        // Permission is requested when a reminder is saved, not here.
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestSoundPermission: false,
          requestBadgePermission: false,
          notificationCategories: [
            DarwinNotificationCategory(
              _iosCategoryId,
              actions: [
                DarwinNotificationAction.plain(
                  _snoozeActionId,
                  'Snooze 10 min',
                ),
                DarwinNotificationAction.plain(_doneActionId, 'Done'),
              ],
            ),
          ],
        ),
      ),
      onDidReceiveNotificationResponse: _handleResponse,
      onDidReceiveBackgroundNotificationResponse: notificationBackgroundHandler,
    );
    final android = _android;
    await android?.createNotificationChannel(
      const AndroidNotificationChannel(
        defaultChannelId,
        'Reminders',
        description: 'Notifications when a reminder triggers',
        importance: Importance.high,
      ),
    );
    await android?.createNotificationChannel(
      const AndroidNotificationChannel(
        serviceChannelId,
        'Background monitoring',
        description: 'Keeps Remind Me watching your triggers',
        importance: Importance.low,
      ),
    );
    _ready = true;
  }

  /// Sets the text of the running background service's notification to the one
  /// line [status].
  Future<void> showMonitoringNotification(String status) async {
    await init();
    await _plugin.show(
      id: serviceNotificationId,
      title: status,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          serviceChannelId,
          'Background monitoring',
          importance: Importance.low,
          priority: Priority.low,
          ongoing: true,
          autoCancel: false,
          onlyAlertOnce: true,
          showWhen: false,
          icon: notificationIcon,
          color: notificationColor,
        ),
      ),
    );
  }

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  Future<void> requestPermission() async {
    await init();
    await _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >()
        ?.requestPermissions(alert: true, sound: true);
    await _android?.requestNotificationsPermission();
    // Needed to schedule exact snoozes; falls back to inexact if refused.
    await _android?.requestExactAlarmsPermission();
  }

  /// Android 8+ fixes the sound per channel, so each distinct sound gets its
  /// own channel.
  NotificationDetails _details(ReminderSound sound) {
    final custom = !sound.isDefault;
    final channelId = custom
        ? '$_soundChannelPrefix${sound.channelSuffix}'
        : defaultChannelId;
    return NotificationDetails(
      iOS: DarwinNotificationDetails(
        categoryIdentifier: _iosCategoryId,
        sound: custom ? sound.uri : null,
      ),
      android: AndroidNotificationDetails(
        channelId,
        custom ? 'Reminders (${sound.label})' : 'Reminders',
        importance: Importance.high,
        priority: Priority.high,
        category: AndroidNotificationCategory.reminder,
        icon: notificationIcon,
        color: notificationColor,
        largeIcon: const DrawableResourceAndroidBitmap(_logo),
        sound: custom ? UriAndroidNotificationSound(sound.uri!) : null,
        actions: const [
          AndroidNotificationAction(
            _snoozeActionId,
            'Snooze 10 min',
            cancelNotification: true,
          ),
          AndroidNotificationAction(
            _doneActionId,
            'Done',
            cancelNotification: true,
          ),
        ],
      ),
    );
  }

  Future<void> show(Reminder reminder) async {
    await init();
    final payload = _Payload.of(reminder);
    final sound = await SoundSettingsStore().load(reminder.delivery);
    await _plugin.show(
      id: idFor(reminder.id),
      title: reminder.title,
      body: reminder.note.isEmpty ? 'Reminder triggered' : reminder.note,
      notificationDetails: _details(sound),
      payload: payload.encode(),
    );
  }

  Future<void> _scheduleSnooze(_Payload p) async {
    // An absolute instant, so no local time zone database is needed.
    final when = tz.TZDateTime.now(tz.UTC).add(snoozeDuration);
    final sound = await SoundSettingsStore().load(p.delivery);

    Future<void> schedule(AndroidScheduleMode mode) => _plugin.zonedSchedule(
      id: idFor(p.id),
      title: p.title,
      body: p.note.isEmpty ? 'Reminder (snoozed)' : p.note,
      scheduledDate: when,
      notificationDetails: _details(sound),
      androidScheduleMode: mode,
      payload: p.encode(),
    );

    try {
      await schedule(AndroidScheduleMode.exactAllowWhileIdle);
    } catch (_) {
      await schedule(AndroidScheduleMode.inexactAllowWhileIdle);
    }
  }

  /// Schedules a time reminder with iOS ahead of time.
  Future<void> schedulePlanned(PlannedNotification p) async {
    await init();
    final r = p.reminder;
    final sound = await SoundSettingsStore().load(r.delivery);
    await _plugin.zonedSchedule(
      id: idFor(p.key),
      title: r.title,
      body: r.note.isEmpty ? 'Reminder triggered' : r.note,
      scheduledDate: tz.TZDateTime.from(p.at, await _localZone()),
      notificationDetails: _details(sound),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      matchDateTimeComponents: switch (p.repeat) {
        PlanRepeat.none => null,
        PlanRepeat.daily => DateTimeComponents.time,
        PlanRepeat.weekly => DateTimeComponents.dayOfWeekAndTime,
      },
      payload: _Payload.of(r).encode(),
    );
  }

  /// Looked up each time, as the user may have travelled since.
  static Future<tz.Location> _localZone() async {
    if (!tz.timeZoneDatabase.isInitialized) tz_data.initializeTimeZones();
    final zone = await FlutterTimezone.getLocalTimezone();
    return tz.getLocation(zone.identifier);
  }

  /// Cancels those of [ids] not delivered yet; shown ones stay visible.
  Future<void> cancelPending(Set<int> ids) async {
    if (ids.isEmpty) return;
    await init();
    for (final n in await _plugin.pendingNotificationRequests()) {
      if (ids.contains(n.id)) await _plugin.cancel(id: n.id);
    }
  }

  /// Removes a pending or shown notification, e.g. when its reminder is
  /// deleted or disabled.
  Future<void> cancelFor(String reminderId) async {
    await init();
    await _plugin.cancel(id: idFor(reminderId));
  }

  /// Deletes the channels of sounds that are no longer chosen.
  Future<void> pruneChannels() async {
    await init();
    final sound = await SoundSettingsStore().load(Delivery.notification);
    final keep = {
      if (!sound.isDefault) '$_soundChannelPrefix${sound.channelSuffix}',
    };
    final channels = await _android?.getNotificationChannels() ?? [];
    for (final c in channels) {
      if (c.id.startsWith(_soundChannelPrefix) && !keep.contains(c.id)) {
        await _android?.deleteNotificationChannel(channelId: c.id);
      }
    }
  }
}
