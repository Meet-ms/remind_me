import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:pedometer/pedometer.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/activity.dart';
import '../models/tracked_session.dart';
import 'app_log.dart';
import 'background_service.dart';
import 'notification_service.dart';
import 'sensor_service.dart';
import 'session_store.dart';
import 'tracking_prefs.dart';
import 'tracking_recorder.dart';

bool get _isIos => defaultTargetPlatform == TargetPlatform.iOS;

/// Position settings for recording [kind]: every few metres, and on iOS
/// carrying on in the background with the blue location indicator.
LocationSettings trackingSettings(ActivityKind kind) {
  final drive = kind == ActivityKind.drive;
  if (_isIos) {
    return AppleSettings(
      accuracy: drive
          ? LocationAccuracy.bestForNavigation
          : LocationAccuracy.best,
      activityType: drive
          ? ActivityType.automotiveNavigation
          : ActivityType.fitness,
      distanceFilter: drive ? 10 : 3,
      pauseLocationUpdatesAutomatically: false,
      allowBackgroundLocationUpdates: true,
      showBackgroundLocationIndicator: true,
    );
  }
  return AndroidSettings(
    accuracy: LocationAccuracy.best,
    distanceFilter: drive ? 10 : 3,
    intervalDuration: const Duration(seconds: 2),
  );
}

TrackPoint _pointOf(Position p) => TrackPoint(
  lat: p.latitude,
  lon: p.longitude,
  time: p.timestamp,
  accuracy: p.accuracy,
  // iOS reports -1 when it has no speed.
  speed: p.speed >= 0 ? p.speed : null,
);

/// A recorder reading this phone's GPS and step counter.
TrackingRecorder phoneRecorder({
  void Function(TrackingStatus status)? onUpdate,
  void Function(SessionSummary summary)? onFinished,
}) => TrackingRecorder(
  positions: (request) => Geolocator.getPositionStream(
    locationSettings: trackingSettings(request.kind),
  ).map(_pointOf),
  steps: () => Pedometer.stepCountStream.map((s) => s.steps),
  onUpdate: onUpdate,
  onFinished: onFinished,
);

/// A change in tracking: the live [status] while a session is recorded, or
/// null with the id of the session that just ended ([finishedId]).
typedef TrackingUpdate = ({TrackingStatus? status, String? finishedId});

/// Starts, stops and follows tracking from the app. On Android the
/// monitoring service records, so it carries on with the app closed. On iOS
/// the app records itself, carrying on in the background with location; iOS
/// stops it if the app is swiped away.
class TrackingService {
  static TrackingRecorder? _local;
  static final _localUpdates = StreamController<TrackingUpdate>.broadcast();

  /// Why tracking can't start, or null once it has been asked to start.
  /// Asks for what it needs, so call it from the app in the foreground.
  static Future<String?> start(TrackingRequest request) async {
    final problem = await SensorService.locationProblem(
      requestPermission: true,
    );
    if (problem != null) return problem;
    // Steps are a bonus: tracking goes on without them. iOS asks by itself
    // when the step counter is first used.
    if (request.kind == ActivityKind.workout && !_isIos) {
      try {
        await Permission.activityRecognition.request();
      } catch (e) {
        AppLog.log('tracking', 'could not ask for activity access: $e');
      }
    }
    if (await current() != null) return null;
    if (_isIos) {
      await (_local ??= phoneRecorder(
        onUpdate: (s) => _localUpdates.add((status: s, finishedId: null)),
        onFinished: _localFinished,
      )).start(request);
      return null;
    }
    await TrackingRequestStore().save(request, DateTime.now());
    await MonitorService.startTracking();
    return null;
  }

  static void _localFinished(SessionSummary summary) {
    _localUpdates.add((status: null, finishedId: summary.id));
    // The app may be in the background when a drive arrives.
    if (summary.end != SessionEnd.stopped) {
      unawaited(
        NotificationService.instance
            .showSessionFinished(summary)
            .catchError((Object e) => AppLog.log('tracking', '$e')),
      );
    }
  }

  /// Ends the session being recorded and saves it.
  static Future<void> stop() async {
    if (_isIos) {
      await _local?.stop(SessionEnd.stopped);
      return;
    }
    if (!await MonitorService.stopTracking()) {
      // Nothing records it any more; keep what was saved.
      await SessionStore().finishActive(end: SessionEnd.interrupted);
    }
  }

  /// The session being recorded, or null. On Android its figures may be up
  /// to a few seconds behind; [updates] has the live ones.
  static Future<TrackingStatus?> current() async {
    if (_isIos) return _local?.status;
    final active = await SessionStore().active();
    return active == null ? null : TrackingStatus.of(active);
  }

  static Stream<TrackingUpdate> get updates => _isIos
      ? _localUpdates.stream
      : MonitorService.onTracking.map(
          (m) => (
            status: TrackingStatus.fromMap(m?['status']),
            finishedId: m?['finished'] as String?,
          ),
        );

  /// Ends a session saved as being recorded when nothing records it: the app
  /// or the phone was shut down meanwhile. Returns it, or null. Call it when
  /// the app starts.
  static Future<SessionSummary?> recoverStale() async {
    try {
      final store = SessionStore();
      if (await store.active() == null) return null;
      if (_isIos) {
        if (_local?.isRecording ?? false) return null;
      } else if (await MonitorService.isRunning()) {
        // The service ends a stale session itself when it starts.
        return null;
      }
      final summary = await store.finishActive(end: SessionEnd.interrupted);
      AppLog.log('tracking', 'ended a session that was cut off');
      return summary;
    } catch (e, st) {
      AppLog.log('tracking', 'could not end a cut off session: $e\n$st');
      return null;
    }
  }
}
