import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:native_geofence/native_geofence.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../engine/activity_prompts.dart';
import '../models/condition.dart';
import '../models/reminder.dart';
import 'app_log.dart';
import 'background_service.dart';
import 'evaluation_service.dart';
import 'geofence_state_store.dart';
import 'sensor_service.dart';

const minGeofenceRadius = 10.0;
// Android geofences may fire late or miss below roughly this radius.
const reliableGeofenceRadius = 100.0;

/// Called by the OS when a registered geofence is entered or exited, even if
/// the app is not running. Records the new state and re-evaluates reminders.
/// On Android it also starts the monitoring service if that is not running.
@pragma('vm:entry-point')
Future<void> geofenceTriggered(GeofenceCallbackParams params) async {
  AppLog.source = 'geofence';
  // Plugins this callback reaches, such as the background service, need it
  // in this isolate.
  DartPluginRegistrant.ensureInitialized();
  final inside = params.event != GeofenceEvent.exit;
  AppLog.log(
    'geofence',
    'OS event ${params.event.name} for ${params.geofences.length} region(s): '
        '${params.geofences.map((g) => g.id).join(', ')}',
  );
  final store = GeofenceStateStore();
  for (final g in params.geofences) {
    await store.set(g.id, inside);
  }
  // Started now, while Android still allows it after the event. A service
  // started here evaluates on start, so a pass here too could deliver the
  // same reminder twice.
  if (await MonitorService.startAfterGeofenceEvent()) return;
  try {
    await runEvaluationPass(reason: 'geofence-${params.event.name}');
  } catch (e, st) {
    debugPrint('Evaluation after geofence event failed: $e\n$st');
  }
}

/// Keeps native geofences in step with the enabled location conditions and
/// the workout places that may offer to track.
class GeofenceService {
  static bool _initialized = false;
  static const _configVersionKey = 'geofence_config_version';
  // Bump when the settings used in createGeofence change.
  static const _configVersion = 2;

  /// The places of enabled reminders' location triggers.
  static Map<String, LocationCondition> triggerRegions(
    Iterable<Reminder> reminders,
  ) => {
    for (final r in reminders.where((r) => r.enabled))
      for (final c in r.locationConditions) c.geofenceKey: c,
  };

  /// The regions the OS watches: [triggerRegions] and the workout places
  /// that may offer to track (see [watchesWorkoutPlace]).
  static Map<String, LocationCondition> desired(
    Iterable<Reminder> reminders, {
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    return {
      ...triggerRegions(reminders),
      for (final r in reminders)
        if (watchesWorkoutPlace(r, at))
          r.activity!.place.geofenceKey: r.activity!.place,
    };
  }

  /// Registers missing geofences, removes stale ones. Returns false if
  /// registration failed (usually missing background location permission).
  static Future<bool> sync(List<Reminder> reminders) async {
    final wanted = desired(reminders);
    try {
      final manager = NativeGeofenceManager.instance;
      if (!_initialized) {
        await manager.initialize();
        _initialized = true;
      }
      var registered = (await manager.getRegisteredGeofenceIds()).toSet();
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getInt(_configVersionKey) != _configVersion) {
        // Geofences made by an older version used slower settings.
        for (final id in registered) {
          await manager.removeGeofenceById(id);
        }
        registered = {};
        await prefs.setInt(_configVersionKey, _configVersion);
      }
      final state = await GeofenceStateStore().load();

      for (final id in registered.difference(wanted.keys.toSet())) {
        await manager.removeGeofenceById(id);
        AppLog.log('geofence', 'removed stale region $id');
      }
      for (final entry in wanted.entries) {
        final key = entry.key;
        final c = entry.value;
        // Without recorded state the geofence is re-created so the OS
        // reports the current inside/outside status again.
        if (registered.contains(key) && state.containsKey(key)) continue;
        AppLog.log('geofence', 'registering region: ${c.describe()} ($key)');
        await manager.createGeofence(
          Geofence(
            id: key,
            location: Location(latitude: c.latitude, longitude: c.longitude),
            radiusMeters: c.radiusMeters < minGeofenceRadius
                ? minGeofenceRadius
                : c.radiusMeters,
            triggers: {GeofenceEvent.enter, GeofenceEvent.exit},
            iosSettings: const IosGeofenceSettings(initialTrigger: true),
            androidSettings: const AndroidGeofenceSettings(
              initialTriggers: {GeofenceEvent.enter, GeofenceEvent.exit},
              // Without this Android may delay events by up to 5 minutes.
              notificationResponsiveness: Duration.zero,
            ),
          ),
          geofenceTriggered,
        );
      }
      await GeofenceStateStore().retainOnly(wanted.keys.toSet());
      AppLog.log(
        'geofence',
        'sync ok: ${wanted.length} wanted, ${registered.length} already registered',
      );
      return true;
    } catch (e, st) {
      AppLog.log('geofence', 'sync FAILED: $e\n$st');
      return false;
    }
  }

  /// Fallback for devices that skip the initial geofence trigger: judge the
  /// geofences that still have no state from a single location fix.
  static Future<void> seedUnknown(
    Iterable<Reminder> reminders,
    SensorService sensors,
  ) async {
    final wanted = desired(reminders);
    if (wanted.isEmpty) return;
    final store = GeofenceStateStore();
    final state = await store.load();
    final missing = wanted.entries.where((e) => !state.containsKey(e.key));
    if (missing.isEmpty) return;
    final pos = await sensors.currentPosition();
    if (pos == null) {
      AppLog.log(
        'geofence',
        'seed: ${missing.length} unknown, no fix available',
      );
      return;
    }
    for (final e in missing) {
      final c = e.value;
      final d = LocationCondition.distanceMeters(
        c.latitude,
        c.longitude,
        pos.lat,
        pos.lon,
      );
      final inside = d <= c.radiusMeters;
      AppLog.log(
        'geofence',
        'seed: ${c.describe()} is ${inside ? 'inside' : 'outside'} '
            '(${d.round()} m from centre)',
      );
      await store.setIfMissing(e.key, inside);
    }
  }
}
