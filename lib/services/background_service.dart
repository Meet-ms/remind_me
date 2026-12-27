import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../engine/geofence_tracker.dart';
import '../engine/monitoring_status.dart';
import '../engine/service_plan.dart';
import '../engine/time_schedule.dart';
import '../models/reminder.dart';
import '../models/tracked_session.dart';
import 'app_log.dart';
import 'evaluation_service.dart';
import 'ios_refresh_service.dart';
import 'location_monitor.dart';
import 'notification_service.dart';
import 'permission_service.dart';
import 'reminder_store.dart';
import 'session_store.dart';
import 'time_scheduler.dart';
import 'tracking_prefs.dart';
import 'tracking_recorder.dart';
import 'tracking_service.dart';

const _checkInterval = Duration(seconds: 60);

/// Sent to `TimeWake.kt` with the time (`at`, ms since the epoch, or null)
/// at which Android is to wake this service, and received from it then.
const scheduleTimeWakeMethod = 'scheduleTimeWake';
const timeWakeMethod = 'timeWake';

@pragma('vm:entry-point')
Future<void> onServiceStart(ServiceInstance service) async {
  AppLog.source = 'service';
  DartPluginRegistrant.ensureInitialized();
  AppLog.log('service', 'background service started');
  // Sessions are recorded in this service, which has only just started, so
  // one saved as being recorded was cut off when the service last stopped.
  try {
    if (await SessionStore().finishActive(end: SessionEnd.interrupted)
        case final cut?) {
      AppLog.log('tracking', 'ended ${cut.kind.name} cut off by a restart');
    }
  } catch (e) {
    AppLog.log('tracking', 'could not end a cut off session: $e');
  }
  final pending = await TrackingRequestStore().take(DateTime.now());
  final initial = await ReminderStore().load();
  // Android restarts the service by itself after a reboot or an app update,
  // when the app may have been told nothing since.
  if (!ServicePlan(initial, tracking: pending != null).shouldRun) {
    AppLog.log('service', 'no reminders need the service; stopping it');
    if (service is AndroidServiceInstance) {
      await service.setAutoStartOnBootMode(false);
    }
    service.invoke(scheduleTimeWakeMethod, {'at': null});
    await service.stopSelf();
    return;
  }
  await NotificationService.instance.init();

  late final TrackingRecorder recorder;
  String? shownStatus;
  Future<void> showStatus(List<Reminder> reminders) async {
    // The notification shows the session while one is recorded.
    if (recorder.isRecording) return;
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

  final locationMonitor = LocationMonitor(
    onStateChanged: () async {
      await runEvaluationPass(reason: 'location-tracker');
    },
  );

  // Android pauses this service while the phone sleeps (Doze), so it has the
  // system wake it when a time trigger the OS doesn't deliver by itself
  // starts. Sent only when it changes.
  DateTime? wakeAt;
  var wakeSent = false;
  Future<void> planWake(List<Reminder> reminders) async {
    final at = nextTimeWake(
      reminders,
      DateTime.now(),
      handedOver: await TimeScheduler.handedOver(),
    );
    if (wakeSent && at == wakeAt) return;
    service.invoke(scheduleTimeWakeMethod, {'at': at?.millisecondsSinceEpoch});
    wakeAt = at;
    wakeSent = true;
    AppLog.log(
      'time',
      at == null ? 'no wake-up needed' : 'wake-up set for ${at.toLocal()}',
    );
  }

  var running = false;
  String? again;
  Future<void> tick(String reason) async {
    if (running) {
      // Run once more afterwards, as this one may come too late for it.
      again = reason;
      return;
    }
    running = true;
    try {
      final reminders = await runEvaluationPass(reason: reason);
      await showStatus(reminders);
      await locationMonitor.update(reminders);
      await planWake(reminders);
      service.invoke('updated');
    } catch (e, st) {
      AppLog.log('service', 'tick ($reason) failed: $e\n$st');
    } finally {
      running = false;
      if (again case final next?) {
        again = null;
        unawaited(tick(next));
      }
    }
  }

  var trackingShownAt = DateTime(0);
  Future<void> showTracking(TrackingStatus status, {bool now = false}) async {
    final at = DateTime.now();
    // The clock runs by itself, so the rest is updated every 10 s at most.
    if (!now && at.difference(trackingShownAt) < const Duration(seconds: 10)) {
      return;
    }
    trackingShownAt = at;
    try {
      await NotificationService.instance.showTrackingNotification(status);
    } catch (e) {
      AppLog.log('tracking', 'could not update the notification: $e');
    }
  }

  Future<void> trackingEnded(SessionSummary summary) async {
    service.invoke('tracking', {'status': null, 'finished': summary.id});
    try {
      // The user stopped it in the app, which shows the summary.
      if (summary.end != SessionEnd.stopped) {
        await NotificationService.instance.showSessionFinished(summary);
      }
      await locationMonitor.borrow(null);
      shownStatus = null;
      trackingShownAt = DateTime(0);
      final reminders = await ReminderStore().load();
      if (!ServicePlan(reminders).shouldRun) {
        AppLog.log('service', 'tracking over, no reminders need the service');
        if (service is AndroidServiceInstance) {
          await service.setAutoStartOnBootMode(false);
        }
        await locationMonitor.stop();
        service.invoke(scheduleTimeWakeMethod, {'at': null});
        await service.stopSelf();
        return;
      }
    } catch (e, st) {
      AppLog.log('tracking', 'after tracking: $e\n$st');
    }
    await tick('tracking-ended');
  }

  recorder = phoneRecorder(
    onUpdate: (status) {
      service.invoke('tracking', {'status': status.toMap()});
      unawaited(showTracking(status));
    },
    onFinished: (summary) => unawaited(trackingEnded(summary)),
  );

  Future<void> startTracking(TrackingRequest request) async {
    if (recorder.isRecording) {
      AppLog.log('tracking', 'already recording; request ignored');
      return;
    }
    try {
      // Frees the isolate's one position stream for the recorder's settings.
      await locationMonitor.stop();
      await recorder.start(request);
      await locationMonitor.borrow(
        recorder.fixes.map(
          (p) => LocationFix(
            lat: p.lat,
            lon: p.lon,
            accuracy: p.accuracy,
            time: p.time,
          ),
        ),
      );
      if (recorder.status case final status?) {
        await showTracking(status, now: true);
      }
    } catch (e, st) {
      AppLog.log('tracking', 'could not start: $e\n$st');
    }
  }

  await showStatus(initial);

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
    // Keeps what was recorded rather than leave it cut off.
    await recorder.stop(SessionEnd.stopped);
    await locationSwitch?.cancel();
    await locationMonitor.stop();
    service.invoke(scheduleTimeWakeMethod, {'at': null});
    await service.stopSelf();
  });
  service.on('evaluate').listen((_) => tick('service-evaluate-request'));
  service.on(timeWakeMethod).listen((_) => tick('time-wake'));
  service.on('startTracking').listen((_) async {
    final request = await TrackingRequestStore().take(DateTime.now());
    if (request != null) await startTracking(request);
  });
  service.on('stopTracking').listen((_) => recorder.stop(SessionEnd.stopped));

  if (pending != null) await startTracking(pending);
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
      await TimeScheduler.sync(reminders);
      await IosRefreshService.sync(reminders);
      return;
    }
    if (defaultTargetPlatform != TargetPlatform.android) return;
    // Android holds the service back while the phone sleeps, so time-only
    // reminders are scheduled ahead too.
    await TimeScheduler.sync(reminders);
    final plan = ServicePlan(reminders, tracking: await _isTracking());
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
        await _restart(withLocation: withLocation, orElse: 'evaluate');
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

  /// Stops the running service and starts it again with [withLocation]. If
  /// it doesn't stop in time, it is sent [orElse] instead.
  static Future<void> _restart({
    required bool withLocation,
    required String orElse,
  }) async {
    service.invoke('stop');
    for (var i = 0; i < 20 && await service.isRunning(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    if (await service.isRunning()) {
      service.invoke(orElse);
    } else {
      await _start(withLocation: withLocation, reason: 'app');
    }
  }

  /// Whether a session is being recorded, or about to be.
  static Future<bool> _isTracking() async {
    try {
      return await SessionStore().active() != null ||
          await TrackingRequestStore().hasPending(DateTime.now());
    } catch (e) {
      AppLog.log('service', 'could not check for tracking: $e');
      return false;
    }
  }

  static Future<bool> isRunning() => service.isRunning();

  /// The service's tracking events: `status` while recording, then
  /// `finished` with the id of the session that ended.
  static Stream<Map<String, dynamic>?> get onTracking => service.on('tracking');

  /// Has the service record the request saved in [TrackingRequestStore],
  /// starting it, or restarting it with the location type, as needed. Called
  /// from the app, where "while using" location is enough.
  static Future<void> startTracking() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    final withLocation = await locationAccess() != LocationAccess.none;
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final configuredWithLocation = prefs.getBool(locationTypeKey) ?? false;
    if (!await service.isRunning()) {
      // The service picks the request up when it starts.
      await _start(withLocation: withLocation, reason: 'tracking');
    } else if (withLocation && !configuredWithLocation) {
      AppLog.log('service', 'restarting service to track with location');
      await _restart(withLocation: withLocation, orElse: 'startTracking');
    } else {
      service.invoke('startTracking');
    }
  }

  /// Asks the service to end the session it records. False if the service
  /// isn't running, so nothing records it.
  static Future<bool> stopTracking() async {
    if (!await service.isRunning()) return false;
    service.invoke('stopTracking');
    return true;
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
