import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../engine/time_schedule.dart';
import '../engine/track_stats.dart';
import '../models/activity.dart';
import '../models/reminder.dart';
import '../models/reminder_sound.dart';
import '../models/tracked_session.dart';
import '../utils/stable_hash.dart';
import 'app_log.dart';
import 'sound_settings_store.dart';
import 'tracking_recorder.dart';

const snoozeDuration = Duration(minutes: 10);

const _snoozeActionId = 'snooze';
const _doneActionId = 'done';
const _trackActionId = 'track';
const _notNowActionId = 'not_now';
const _stopTrackingActionId = 'stop_tracking';
const _iosCategoryId = 'reminder';
const _iosTrackCategoryId = 'reminder_track';
const _iosPromptCategoryId = 'track_prompt';

/// Compact copy of what is needed to show a reminder again (snooze), kept in
/// the notification payload so it works even if the reminder was deleted.
class _Payload {
  _Payload(this.id, this.title, this.note, this.delivery, this.activity);

  final String id;
  final String title;
  final String note;
  final Delivery delivery;

  /// So the snoozed notification still offers to track a drive.
  final ActivityPlan? activity;

  factory _Payload.of(Reminder r) =>
      _Payload(r.id, r.title, r.note, r.delivery, r.activity);

  bool get offersTrack => activity?.kind == ActivityKind.drive;

  String encode() => jsonEncode({
    'id': id,
    'title': title,
    'note': note,
    'delivery': delivery.name,
    if (activity case final a?) 'activity': a.toJson(),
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
        ActivityPlan.fromJson(j['activity']),
      );
    } catch (_) {
      return null;
    }
  }
}

/// What tapping a notification, or one of its buttons, asks the app to do.
sealed class NotificationTap {
  const NotificationTap();
}

/// Track [request]: straight away if [confirmed] (the Track button),
/// otherwise after asking (a tap on the prompt itself).
class TrackTap extends NotificationTap {
  const TrackTap(this.request, {required this.confirmed});

  final TrackingRequest request;
  final bool confirmed;
}

/// Show the session being recorded.
class OpenTrackingTap extends NotificationTap {
  const OpenTrackingTap();
}

/// Stop the session being recorded.
class StopTrackingTap extends NotificationTap {
  const StopTrackingTap();
}

/// Show the finished session [id].
class OpenSessionTap extends NotificationTap {
  const OpenSessionTap(this.id);

  final String id;
}

/// What [actionId] (null for a tap on the notification itself) on a
/// notification with [payload] asks the app to do, or null for nothing.
NotificationTap? tapFor(String? actionId, String? payload) {
  Map<String, dynamic>? json;
  try {
    json = payload == null ? null : jsonDecode(payload) as Map<String, dynamic>;
  } catch (_) {}
  final type = json?['type'];
  TrackingRequest? request() => type == 'prompt'
      ? TrackingRequest.fromJson(json?['request'])
      : switch (_Payload.decode(payload)) {
          _Payload(:final activity?, :final id, :final title) =>
            TrackingRequest.forPlan(activity, reminderId: id, title: title),
          _ => null,
        };

  switch (actionId) {
    case _trackActionId:
      final r = request();
      return r == null ? null : TrackTap(r, confirmed: true);
    case _stopTrackingActionId:
      return const StopTrackingTap();
    case null || '':
      return switch (type) {
        'prompt' => switch (request()) {
          final r? => TrackTap(r, confirmed: false),
          null => null,
        },
        'tracking' => const OpenTrackingTap(),
        'session' => switch (json?['id']) {
          final String id => OpenSessionTap(id),
          _ => null,
        },
        _ => null,
      };
    default:
      return null;
  }
}

Future<void> _handleResponse(NotificationResponse response) async {
  switch (response.actionId) {
    case _snoozeActionId:
      final payload = _Payload.decode(response.payload);
      if (payload == null) return;
      await NotificationService.instance.init();
      await NotificationService.instance._scheduleSnooze(payload);
    case _doneActionId || _notNowActionId:
      return;
    default:
      // Track, Stop and taps open the app; only its isolate has a handler.
      final tap = tapFor(response.actionId, response.payload);
      if (tap != null) NotificationService.onOpenApp?.call(tap);
  }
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
  static const activityChannelId = 'activity_tracking';
  static const serviceNotificationId = 888;
  static const _soundChannelPrefix = 'reminders_';

  /// Set by the app's own isolate to act on taps that open it.
  static void Function(NotificationTap tap)? onOpenApp;

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  bool _launchTaken = false;

  static int idFor(String reminderId) => stableHash(reminderId);

  static int _promptIdFor(String reminderId) =>
      stableHash('prompt:$reminderId');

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
            DarwinNotificationCategory(
              _iosTrackCategoryId,
              actions: [
                DarwinNotificationAction.plain(
                  _trackActionId,
                  'Track drive',
                  options: {DarwinNotificationActionOption.foreground},
                ),
                DarwinNotificationAction.plain(
                  _snoozeActionId,
                  'Snooze 10 min',
                ),
                DarwinNotificationAction.plain(_doneActionId, 'Done'),
              ],
            ),
            DarwinNotificationCategory(
              _iosPromptCategoryId,
              actions: [
                DarwinNotificationAction.plain(
                  _trackActionId,
                  'Track',
                  options: {DarwinNotificationActionOption.foreground},
                ),
                DarwinNotificationAction.plain(_notNowActionId, 'Not now'),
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
    await android?.createNotificationChannel(
      const AndroidNotificationChannel(
        activityChannelId,
        'Workout and drive tracking',
        description: 'Offers to track a workout or drive, and its summary',
        importance: Importance.high,
      ),
    );
    _ready = true;
  }

  /// What was tapped to open the app, once per launch; null if it wasn't
  /// opened from a notification.
  Future<NotificationTap?> takeLaunchTap() async {
    if (_launchTaken) return null;
    _launchTaken = true;
    await init();
    final details = await _plugin.getNotificationAppLaunchDetails();
    final response = details?.notificationResponse;
    if (details?.didNotificationLaunchApp != true || response == null) {
      return null;
    }
    return tapFor(response.actionId, response.payload);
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

  /// Puts [status] in the background service's notification while a session
  /// is recorded on Android, with a running clock and a Stop button.
  Future<void> showTrackingNotification(TrackingStatus status) async {
    await init();
    final what = status.kind == ActivityKind.drive ? 'drive' : 'workout';
    final remaining = status.remainingMeters;
    final steps = status.steps;
    await _plugin.show(
      id: serviceNotificationId,
      title: 'Tracking $what · ${formatDistance(status.distanceMeters)}',
      body: remaining != null
          ? '${formatDistance(remaining)} to ${status.placeName}'
          : steps != null
          ? '$steps steps'
          : null,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          serviceChannelId,
          'Background monitoring',
          importance: Importance.low,
          priority: Priority.low,
          ongoing: true,
          autoCancel: false,
          onlyAlertOnce: true,
          showWhen: true,
          when: status.startedAt.millisecondsSinceEpoch,
          usesChronometer: true,
          icon: notificationIcon,
          color: notificationColor,
          actions: const [
            AndroidNotificationAction(
              _stopTrackingActionId,
              'Stop',
              showsUserInterface: true,
              cancelNotification: false,
            ),
          ],
        ),
      ),
      payload: jsonEncode({'type': 'tracking'}),
    );
  }

  /// Offers to track [request]: on arriving at a workout place, or when a
  /// drive reminder rings as an alarm.
  Future<void> showTrackPrompt(TrackingRequest request) async {
    await init();
    final workout = request.kind == ActivityKind.workout;
    final place = request.placeName;
    await _plugin.show(
      id: _promptIdFor(request.reminderId),
      title: workout ? 'Track your workout?' : 'Track your drive?',
      body: workout
          ? 'You’re at $place. Tap Track to record it.'
          : place.isEmpty
          ? 'Tap Track to record it.'
          : 'To $place. Tap Track to record it.',
      notificationDetails: const NotificationDetails(
        iOS: DarwinNotificationDetails(
          categoryIdentifier: _iosPromptCategoryId,
        ),
        android: AndroidNotificationDetails(
          activityChannelId,
          'Workout and drive tracking',
          importance: Importance.high,
          priority: Priority.high,
          icon: notificationIcon,
          color: notificationColor,
          actions: [
            AndroidNotificationAction(
              _trackActionId,
              'Track',
              showsUserInterface: true,
            ),
            AndroidNotificationAction(_notNowActionId, 'Not now'),
          ],
        ),
      ),
      payload: jsonEncode({'type': 'prompt', 'request': request.toJson()}),
    );
  }

  /// Tells that [summary] was saved, when it ended without the user.
  Future<void> showSessionFinished(SessionSummary summary) async {
    await init();
    final parts = [
      formatDistance(summary.distanceMeters),
      formatDuration(summary.duration),
      if (summary.end == SessionEnd.arrived && summary.placeName.isNotEmpty)
        'arrived at ${summary.placeName}',
      if (summary.end == SessionEnd.timeLimit) 'stopped after the time limit',
    ];
    await _plugin.show(
      id: stableHash('session:${summary.id}'),
      title: '${summary.kind.label} tracked',
      body: parts.join(' · '),
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          activityChannelId,
          'Workout and drive tracking',
          importance: Importance.high,
          priority: Priority.high,
          icon: notificationIcon,
          color: notificationColor,
        ),
      ),
      payload: jsonEncode({'type': 'session', 'id': summary.id}),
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
  /// own channel. [offerTrack] adds a button to track a drive.
  NotificationDetails _details(ReminderSound sound, {bool offerTrack = false}) {
    final custom = !sound.isDefault;
    final channelId = custom
        ? '$_soundChannelPrefix${sound.channelSuffix}'
        : defaultChannelId;
    return NotificationDetails(
      iOS: DarwinNotificationDetails(
        categoryIdentifier: offerTrack ? _iosTrackCategoryId : _iosCategoryId,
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
        actions: [
          if (offerTrack)
            const AndroidNotificationAction(
              _trackActionId,
              'Track drive',
              showsUserInterface: true,
            ),
          const AndroidNotificationAction(
            _snoozeActionId,
            'Snooze 10 min',
            cancelNotification: true,
          ),
          const AndroidNotificationAction(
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
      notificationDetails: _details(sound, offerTrack: payload.offersTrack),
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
      notificationDetails: _details(sound, offerTrack: p.offersTrack),
      androidScheduleMode: mode,
      payload: p.encode(),
    );

    try {
      await schedule(AndroidScheduleMode.exactAllowWhileIdle);
    } catch (_) {
      await schedule(AndroidScheduleMode.inexactAllowWhileIdle);
    }
  }

  /// Schedules a time reminder with the OS ahead of time. On Android an exact
  /// alarm needs the "Alarms & reminders" permission; without it the
  /// notification may come a few minutes late.
  Future<void> schedulePlanned(PlannedDelivery p) async {
    await init();
    final r = p.reminder;
    final payload = _Payload.of(r);
    final sound = await SoundSettingsStore().load(r.delivery);
    final at = tz.TZDateTime.from(p.at, await _localZone());

    Future<void> schedule(AndroidScheduleMode mode) => _plugin.zonedSchedule(
      id: idFor(p.key),
      title: r.title,
      body: r.note.isEmpty ? 'Reminder triggered' : r.note,
      scheduledDate: at,
      notificationDetails: _details(sound, offerTrack: payload.offersTrack),
      androidScheduleMode: mode,
      matchDateTimeComponents: switch (p.repeat) {
        PlanRepeat.none => null,
        PlanRepeat.daily => DateTimeComponents.time,
        PlanRepeat.weekly => DateTimeComponents.dayOfWeekAndTime,
      },
      payload: payload.encode(),
    );

    try {
      await schedule(AndroidScheduleMode.exactAllowWhileIdle);
    } on PlatformException catch (e) {
      if (defaultTargetPlatform != TargetPlatform.android) rethrow;
      AppLog.log('time', 'exact alarms not allowed (${e.code}); inexact');
      await schedule(AndroidScheduleMode.inexactAllowWhileIdle);
    }
  }

  /// The ids of the notifications scheduled and not delivered yet. Repeating
  /// ones stay scheduled after each delivery.
  Future<Set<int>> pendingIds() async {
    await init();
    return {for (final n in await _plugin.pendingNotificationRequests()) n.id};
  }

  /// Removes the notification [id], whether it is pending or shown.
  Future<void> cancel(int id) async {
    await init();
    await _plugin.cancel(id: id);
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

  /// Removes a pending or shown notification, and any offer to track, e.g.
  /// when its reminder is deleted or disabled.
  Future<void> cancelFor(String reminderId) async {
    await init();
    await _plugin.cancel(id: idFor(reminderId));
    await _plugin.cancel(id: _promptIdFor(reminderId));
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
