import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../engine/monitoring_status.dart';
import '../engine/service_plan.dart';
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
  final initial = await ReminderStore().load();
  // Android restarts the service by itself after a reboot or an app update,
  // when the app may have been told nothing since.
  if (!ServicePlan(initial).shouldRun) {
    AppLog.log('service', 'no reminders need the service; stopping it');
    if (service is AndroidServiceInstance) {
      await service.setAutoStartOnBootMode(false);
    }
    await service.stopSelf();
    return;
  }
  await NotificationService.instance.init();
  String? shownStatus;
  Future<void> showStatus(List<Reminder> reminders) async {
    final status = monitoringStatus(
      reminders,
      locationUsable: await _monitoringCanUseLocation(),
    );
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

  await showStatus(initial);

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

  // So the notification and Wi-Fi triggers follow the Location switch
  // straight away rather than at the next tick.
  StreamSubscription<ServiceStatus>? locationSwitch;
  try {
    locationSwitch = Geolocator.getServiceStatusStream().listen(
      (status) {
        AppLog.log('service', 'location switched ${status.name}');
        unawaited(tick('location-switch'));
      },
      onError: (Object e) =>
          AppLog.log('service', 'location switch events failed: $e'),
    );
  } catch (e) {
    AppLog.log('service', 'could not watch the location switch: $e');
  }

  service.on('stop').listen((_) async {
    AppLog.log('service', 'stop requested');
    await locationSwitch?.cancel();
    await locationMonitor.stop();
    await service.stopSelf();
  });
  service.on('evaluate').listen((_) => tick('service-evaluate-request'));

  Timer.periodic(_checkInterval, (_) => tick('service-tick'));
  unawaited(tick('service-start'));
}

/// Whether this service can use location now (see
/// [monitoringCanUseLocation]). If that can't be read, the notification
/// keeps saying what the reminders use rather than warn for nothing.
Future<bool> _monitoringCanUseLocation() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    // The app writes the type it starts the service with.
    await prefs.reload();
    return monitoringCanUseLocation(
      switchedOn: await Geolocator.isLocationServiceEnabled(),
      access: await MonitorService.locationAccess(),
      withLocationType: prefs.getBool(MonitorService.locationTypeKey) ?? false,
    );
  } catch (e) {
    AppLog.log('service', 'could not check location access: $e');
    return true;
  }
}

/// Controls the Android foreground service that polls time, Wi-Fi and
/// battery triggers and tracks the position for location triggers while the
/// app is closed. Native geofence events back up the position tracking.
///
/// The plugin saves the settings passed to [_configure] and restarts the
/// service with them after a reboot or an app update, through
/// `MonitorBootReceiver.kt`. That receiver drops the location type when
/// Android would refuse it in the background.
class MonitorService {
  @visibleForTesting
  static FlutterBackgroundService service = FlutterBackgroundService();

  @visibleForTesting
  static Future<LocationAccess> Function() locationAccess =
      PermissionService.locationAccess;

  /// Whether the saved settings include the location type, which is the type
  /// the service runs with, or will after a restart. `MonitorBootReceiver.kt`
  /// writes it too, as `flutter.monitor_service_location_type`.
  @visibleForTesting
  static const locationTypeKey = 'monitor_service_location_type';

  /// Registers the service when the app starts, without changing the types
  /// saved for the next restart.
  static Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    await _configure(
      withLocation: prefs.getBool(locationTypeKey) ?? false,
      autoStartOnBoot: ServicePlan(await ReminderStore().load()).shouldRun,
    );
  }

  /// Saves the service settings. [withLocation] adds the foreground service
  /// type needed to read the position in the background; Android refuses to
  /// start a location-type service without the location permission.
  /// [autoStartOnBoot] lets Android restart it after a reboot or an update.
  static Future<void> _configure({
    required bool withLocation,
    required bool autoStartOnBoot,
  }) async {
    await NotificationService.instance.init();
    await service.configure(
      androidConfiguration: AndroidConfiguration(
        onStart: onServiceStart,
        autoStart: false,
        autoStartOnBoot: autoStartOnBoot,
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
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(locationTypeKey, withLocation);
  }

  static Future<void> _start({
    required bool withLocation,
    required String reason,
  }) async {
    AppLog.log(
      'service',
      'starting background service ($reason, locationType=$withLocation)',
    );
    await _configure(withLocation: withLocation, autoStartOnBoot: true);
    await service.startService();
  }

  static Stream<Map<String, dynamic>?> get onUpdated => service.on('updated');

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
    final plan = ServicePlan(reminders);
    final withLocation = plan.locationType(
      await locationAccess(),
      inBackground: false,
    );
    final prefs = await SharedPreferences.getInstance();
    // The boot receiver and the geofence callback may have changed it.
    await prefs.reload();
    final configuredWithLocation = prefs.getBool(locationTypeKey) ?? false;
    final running = await service.isRunning();

    switch (plan.syncAction(
      running: running,
      runningWithLocation: configuredWithLocation,
      wantsLocationType: withLocation,
    )) {
      case ServiceAction.start:
        await _start(withLocation: withLocation, reason: 'app');
      case ServiceAction.restart:
        // A service started without the location type cannot track the
        // position, so restart it once location is needed.
        AppLog.log('service', 'restarting service to add the location type');
        service.invoke('stop');
        for (var i = 0; i < 20 && await service.isRunning(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
        if (await service.isRunning()) {
          service.invoke('evaluate');
        } else {
          await _start(withLocation: withLocation, reason: 'app');
        }
      case ServiceAction.evaluate:
        service.invoke('evaluate');
      case ServiceAction.stop:
        AppLog.log('service', 'no reminders need the service; stopping it');
        await _configure(
          withLocation: configuredWithLocation,
          autoStartOnBoot: false,
        );
        service.invoke('stop');
      case ServiceAction.none:
        // So a reboot does not bring it back either.
        await _configure(
          withLocation: configuredWithLocation,
          autoStartOnBoot: false,
        );
    }
  }

  /// Starts the service after a geofence event if an enabled reminder needs
  /// it but it is not running, for example because the phone blocked the
  /// boot broadcast. Android lets an app start a foreground service for a
  /// short while after a geofence event. Returns true if the service was
  /// started; it then evaluates the reminders itself.
  static Future<bool> startAfterGeofenceEvent() async {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      final plan = ServicePlan(await ReminderStore().load());
      if (!plan.shouldRun || await service.isRunning()) return false;
      await _start(
        withLocation: plan.locationType(
          await locationAccess(),
          inBackground: true,
        ),
        reason: 'geofence event',
      );
      return true;
    } catch (e) {
      // Android may refuse once the geofence event is too old.
      AppLog.log('service', 'could not start after a geofence event: $e');
      return false;
    }
  }
}
