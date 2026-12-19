import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../engine/monitoring_status.dart';
import '../models/reminder.dart';
import 'app_log.dart';
import 'evaluation_service.dart';
import 'ios_refresh_service.dart';
import 'ios_time_scheduler.dart';
import 'location_monitor.dart';
import 'notification_service.dart';
import 'permission_service.dart';
import 'reminder_store.dart';

const _checkInterval = Duration(seconds: 60);

@pragma('vm:entry-point')
Future<void> onServiceStart(ServiceInstance service) async {
  AppLog.source = 'service';
  DartPluginRegistrant.ensureInitialized();
  AppLog.log('service', 'background service started');
  await NotificationService.instance.init();
  String? shownStatus;
  Future<void> showStatus(List<Reminder> reminders) async {
    final status = monitoringStatus(reminders);
    // Only on a change, so a swiped away notification stays away.
    if (status == shownStatus) return;
    try {
      await NotificationService.instance.showMonitoringNotification(status);
      shownStatus = status;
    } catch (e) {
      // The plugin's notification stays, so monitoring carries on.
      AppLog.log('service', 'could not update the notification: $e');
    }
  }

  await showStatus(await ReminderStore().load());

  final locationMonitor = LocationMonitor(
    onStateChanged: () async {
      await runEvaluationPass(reason: 'location-tracker');
    },
  );

  var running = false;
  Future<void> tick(String reason) async {
    if (running) return;
    running = true;
    try {
      final reminders = await runEvaluationPass(reason: reason);
      await showStatus(reminders);
      await locationMonitor.update(reminders);
      service.invoke('updated');
    } catch (e, st) {
      AppLog.log('service', 'tick ($reason) failed: $e\n$st');
    } finally {
      running = false;
    }
  }

  service.on('stop').listen((_) async {
    AppLog.log('service', 'stop requested');
    await locationMonitor.stop();
    await service.stopSelf();
  });
  service.on('evaluate').listen((_) => tick('service-evaluate-request'));

  Timer.periodic(_checkInterval, (_) => tick('service-tick'));
  unawaited(tick('service-start'));
}

/// Controls the Android foreground service that polls time, Wi-Fi and
/// battery triggers and tracks the position for location triggers while the
/// app is closed. Native geofence events back up the position tracking.
class MonitorService {
  static final _service = FlutterBackgroundService();
  static const _locationTypeKey = 'monitor_service_location_type';

  /// Registers the service. [withLocation] adds the foreground service type
  /// needed to read the position in the background; Android refuses to start
  /// a location-type service without the location permission.
  static Future<void> configure({bool withLocation = false}) async {
    await NotificationService.instance.init();
    await _service.configure(
      androidConfiguration: AndroidConfiguration(
        onStart: onServiceStart,
        autoStart: false,
        isForegroundMode: true,
        notificationChannelId: NotificationService.serviceChannelId,
        // Shown until the service puts its status line in its place.
        initialNotificationTitle: 'Monitoring reminders',
        initialNotificationContent: '',
        foregroundServiceNotificationId:
            NotificationService.serviceNotificationId,
        foregroundServiceTypes: [
          AndroidForegroundType.specialUse,
          if (withLocation) AndroidForegroundType.location,
        ],
      ),
      iosConfiguration: IosConfiguration(autoStart: false),
    );
  }

  static Stream<Map<String, dynamic>?> get onUpdated => _service.on('updated');

  /// Starts the service when an enabled reminder needs it, stops it
  /// otherwise, and asks a running service to re-check straight away.
  static Future<void> sync(List<Reminder> reminders) async {
    // iOS has no equivalent background process: time reminders are scheduled
    // ahead, and the rest relies on region events and background refresh.
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      await IosTimeScheduler.sync(reminders);
      await IosRefreshService.sync(reminders);
      return;
    }
    if (defaultTargetPlatform != TargetPlatform.android) return;
    final active = reminders.where((r) => r.enabled && r.needsPolling);
    final shouldRun = active.isNotEmpty;
    final withLocation =
        active.any((r) => r.locationConditions.isNotEmpty) &&
        await PermissionService.hasLocation();
    final prefs = await SharedPreferences.getInstance();

    var running = await _service.isRunning();
    // A service started without the location type cannot track the position,
    // so restart it once location is needed.
    if (running &&
        withLocation &&
        !(prefs.getBool(_locationTypeKey) ?? false)) {
      AppLog.log('service', 'restarting service to add the location type');
      _service.invoke('stop');
      for (var i = 0; i < 20 && await _service.isRunning(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      running = await _service.isRunning();
    }

    if (shouldRun && !running) {
      AppLog.log(
        'service',
        'starting background service (locationType=$withLocation)',
      );
      await configure(withLocation: withLocation);
      await prefs.setBool(_locationTypeKey, withLocation);
      await _service.startService();
    } else if (shouldRun) {
      _service.invoke('evaluate');
    } else if (running) {
      AppLog.log('service', 'no reminders need the service; stopping it');
      _service.invoke('stop');
    }
  }
}
