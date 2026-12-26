import 'dart:async';

import 'package:geolocator/geolocator.dart';

import '../engine/geofence_tracker.dart';
import '../models/condition.dart';
import '../models/reminder.dart';
import 'app_log.dart';
import 'geofence_service.dart';
import 'geofence_state_store.dart';
import 'sensor_service.dart';

/// Watches the device position from the Android foreground service and keeps
/// [GeofenceStateStore] up to date. This backs up the OS geofences, which are
/// batched for battery and can miss a region crossed at train speed.
class LocationMonitor {
  LocationMonitor({required this.onStateChanged, GeofenceStateStore? store})
    : _store = store ?? GeofenceStateStore();

  /// Called after each state change so reminders are evaluated in between
  /// the steps of a crossing (arrival must be seen before departure).
  final Future<void> Function() onStateChanged;
  final GeofenceStateStore _store;

  Map<String, LocationCondition> _targets = {};
  StreamSubscription<Position>? _subscription;
  StreamSubscription<LocationFix>? _borrowed;
  TrackingProfile? _profile;
  LocationFix? _previous;
  Future<void> _queue = Future.value();

  bool get isRunning => _subscription != null || _borrowed != null;

  /// Starts, retargets or stops tracking to match [reminders]. Safe to call
  /// repeatedly; it also restarts a stream that died (e.g. Location was
  /// switched off and on again).
  Future<void> update(List<Reminder> reminders) async {
    // Workout places are left to OS geofences: nobody passes a gym at speed,
    // and tracking them here would keep GPS on all day.
    _targets = GeofenceService.triggerRegions(reminders);
    // Fixes come from a recorded session; its settings stay as they are.
    if (_borrowed != null) return;
    if (_targets.isEmpty) {
      if (_subscription != null) _log('no location reminders; tracking off');
      return stop();
    }
    if (_subscription != null) return;
    final problem = await SensorService.locationProblem();
    if (problem != null) {
      _log('cannot track position: $problem');
      return;
    }
    _log('tracking ${_targets.length} region(s)');
    _start(_profile ?? TrackingProfile.close);
  }

  /// Takes positions from [fixes] instead of its own stream, while a workout
  /// or drive is recorded: Android gives each isolate a single position
  /// stream, with the settings of whoever opened it first. Null goes back to
  /// its own stream at the next [update].
  Future<void> borrow(Stream<LocationFix>? fixes) async {
    await _borrowed?.cancel();
    _borrowed = null;
    if (fixes == null) {
      _previous = null;
      return;
    }
    await _stopOwn();
    _log('positions borrowed from tracking');
    _borrowed = fixes.listen(
      (fix) => _queue = _queue.then((_) => _handle(fix)).catchError(_logError),
      onError: _logError,
    );
  }

  Future<void> stop() async {
    await _borrowed?.cancel();
    _borrowed = null;
    await _stopOwn();
  }

  Future<void> _stopOwn() async {
    final sub = _subscription;
    _subscription = null;
    _profile = null;
    _previous = null;
    await sub?.cancel();
  }

  void _start(TrackingProfile profile) {
    _subscription?.cancel();
    _log('position stream started, profile=${profile.name}');
    _profile = profile;
    _subscription =
        Geolocator.getPositionStream(locationSettings: _settingsFor(profile))
            .listen(
              (p) => _queue = _queue
                  .then(
                    (_) => _handle(
                      LocationFix(
                        lat: p.latitude,
                        lon: p.longitude,
                        accuracy: p.accuracy,
                        time: p.timestamp,
                      ),
                    ),
                  )
                  .catchError(_logError),
              onError: (Object e, StackTrace st) {
                _logError(e, st);
                // Drop the dead stream; the next update() starts a new one.
                _subscription?.cancel();
                _subscription = null;
              },
            );
  }

  static LocationSettings _settingsFor(TrackingProfile profile) =>
      switch (profile) {
        TrackingProfile.far => AndroidSettings(
          accuracy: LocationAccuracy.medium,
          distanceFilter: 300,
          intervalDuration: const Duration(seconds: 30),
        ),
        TrackingProfile.near => AndroidSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 50,
          intervalDuration: const Duration(seconds: 10),
        ),
        TrackingProfile.close => AndroidSettings(
          accuracy: LocationAccuracy.best,
          distanceFilter: 0,
          intervalDuration: const Duration(seconds: 2),
        ),
      };

  Future<void> _handle(LocationFix fix) async {
    if (_targets.isEmpty) return;
    final state = await _store.load();
    final changes = detectTransitions(
      targets: _targets,
      state: state,
      previous: _previous,
      current: fix,
    );
    _previous = fix;
    _logFix(fix, state, changes);

    for (final MapEntry(:key, value: steps) in changes.entries) {
      for (final inside in steps) {
        _log(
          '${_targets[key]?.describe() ?? key}: '
          '${inside ? 'ENTERED' : 'LEFT'}'
          '${steps.length > 1 ? ' (crossed between two fixes)' : ''}',
        );
        await _store.set(key, inside);
        await onStateChanged();
      }
    }

    if (_targets.isEmpty || _subscription == null) return;
    final wanted = profileFor(nearestEdgeMeters(_targets.values, fix));
    if (wanted != _profile) {
      _log('profile ${_profile?.name} -> ${wanted.name}');
      _start(wanted);
    }
  }

  DateTime? _lastFixLog;

  /// Fixes can arrive every couple of seconds, so they are logged at most
  /// every 10 s unless something changed or the fix was unusable.
  void _logFix(
    LocationFix fix,
    Map<String, bool> state,
    Map<String, List<bool>> changes,
  ) {
    final unusable = _targets.values.any(
      (c) => !isUsableFix(fix, c.radiusMeters),
    );
    final last = _lastFixLog;
    final due = last == null || fix.time.difference(last).inSeconds >= 10;
    if (changes.isEmpty && !unusable && !due) return;
    _lastFixLog = fix.time;

    final regions = _targets.entries
        .map((e) {
          final c = e.value;
          final d = LocationCondition.distanceMeters(
            c.latitude,
            c.longitude,
            fix.lat,
            fix.lon,
          );
          final known = state[e.key];
          return '"${c.label.isEmpty ? e.key : c.label}" ${d.round()} m '
              '(r=${c.radiusMeters.round()}, '
              '${known == null
                  ? 'unknown'
                  : known
                  ? 'in'
                  : 'out'})';
        })
        .join('; ');
    _log(
      'fix acc=${fix.accuracy.round()} m${unusable ? ' (too coarse for some regions)' : ''}: $regions',
    );
  }

  void _log(String message) => AppLog.log('location', message);

  void _logError(Object e, StackTrace st) => _log('FAILED: $e\n$st');
}
