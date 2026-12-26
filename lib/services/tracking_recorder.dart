import 'dart:async';

import '../engine/track_stats.dart';
import '../models/activity.dart';
import '../models/condition.dart';
import '../models/tracked_session.dart';
import 'app_log.dart';
import 'session_store.dart';

/// Live figures of the session being recorded.
class TrackingStatus {
  const TrackingStatus({
    required this.kind,
    required this.title,
    required this.placeName,
    required this.startedAt,
    required this.distanceMeters,
    this.steps,
    this.speed,
    this.remainingMeters,
  });

  final ActivityKind kind;
  final String title;
  final String placeName;
  final DateTime startedAt;
  final double distanceMeters;
  final int? steps;

  /// The latest speed, in m/s.
  final double? speed;

  /// How far a drive's destination is in a straight line.
  final double? remainingMeters;

  /// Sent between isolates, so only plain values.
  Map<String, Object?> toMap() => {
    'kind': kind.name,
    'title': title,
    'placeName': placeName,
    'startedAt': startedAt.millisecondsSinceEpoch,
    'distanceMeters': distanceMeters,
    'steps': steps,
    'speed': speed,
    'remainingMeters': remainingMeters,
  };

  static TrackingStatus? fromMap(Object? map) {
    if (map is! Map) return null;
    final kind = ActivityKind.values.asNameMap()[map['kind']];
    final started = map['startedAt'];
    if (kind == null || started is! int) return null;
    return TrackingStatus(
      kind: kind,
      title: map['title'] as String? ?? kind.label,
      placeName: map['placeName'] as String? ?? '',
      startedAt: DateTime.fromMillisecondsSinceEpoch(started),
      distanceMeters: (map['distanceMeters'] as num?)?.toDouble() ?? 0,
      steps: map['steps'] as int?,
      speed: (map['speed'] as num?)?.toDouble(),
      remainingMeters: (map['remainingMeters'] as num?)?.toDouble(),
    );
  }

  /// The figures of [session] as saved, for when the recorder is elsewhere.
  factory TrackingStatus.of(ActiveSession session) => _status(
    session.request,
    session.startedAt,
    routeOf(session.points),
    session.steps,
    session.points.lastOrNull,
  );
}

TrackingStatus _status(
  TrackingRequest request,
  DateTime startedAt,
  RouteBuilder route,
  int? steps,
  TrackPoint? last,
) {
  final place = request.place;
  return TrackingStatus(
    kind: request.kind,
    title: request.title,
    placeName: request.placeName,
    startedAt: startedAt,
    distanceMeters: route.distance,
    steps: steps,
    speed: route.speed,
    remainingMeters:
        request.kind == ActivityKind.drive && place != null && last != null
        ? LocationCondition.distanceMeters(
            place.latitude,
            place.longitude,
            last.lat,
            last.lon,
          )
        : null,
  );
}

/// Records one session at a time from position fixes and, for workouts, the
/// phone's step counter. It saves the session every [saveEvery], so little is
/// lost if the app is stopped, and ends it by itself on a drive's arrival or
/// after the time limit (see [autoEnd]).
class TrackingRecorder {
  TrackingRecorder({
    required this.positions,
    this.steps,
    SessionStore? store,
    this.clock = DateTime.now,
    this.onUpdate,
    this.onFinished,
    this.saveEvery = const Duration(seconds: 15),
  }) : store = store ?? SessionStore();

  /// The fixes to record for a request; subscribed to again if it fails.
  final Stream<TrackPoint> Function(TrackingRequest request) positions;

  /// Steps counted since the phone started, if it counts them.
  final Stream<int> Function()? steps;
  final SessionStore store;
  final DateTime Function() clock;
  final void Function(TrackingStatus status)? onUpdate;
  final void Function(SessionSummary summary)? onFinished;
  final Duration saveEvery;

  final _fixes = StreamController<TrackPoint>.broadcast();

  /// Fixes this much older than the start are left out.
  static const _staleFix = Duration(minutes: 1);

  String? _id;
  TrackingRequest? _request;
  DateTime? _startedAt;
  final List<TrackPoint> _points = [];
  RouteBuilder _route = RouteBuilder();
  int? _steps;
  int? _stepBase;
  bool _hasLeft = false;
  bool _dirty = false;
  StreamSubscription<TrackPoint>? _positionSub;
  StreamSubscription<int>? _stepSub;
  Timer? _timer;
  Future<void> _saving = Future.value();

  /// Every fix received while recording, for others that need positions in
  /// the same isolate (one position stream serves all of them on Android).
  Stream<TrackPoint> get fixes => _fixes.stream;

  bool get isRecording => _request != null;

  TrackingStatus? get status {
    final request = _request;
    final startedAt = _startedAt;
    if (request == null || startedAt == null) return null;
    return _status(request, startedAt, _route, _steps, _points.lastOrNull);
  }

  ActiveSession? get _session {
    final id = _id;
    final request = _request;
    final startedAt = _startedAt;
    if (id == null || request == null || startedAt == null) return null;
    return ActiveSession(
      id: id,
      request: request,
      startedAt: startedAt,
      points: List.of(_points),
      steps: _steps,
      hasLeft: _hasLeft,
    );
  }

  /// Starts recording [request]. Does nothing while a session is recorded.
  Future<void> start(TrackingRequest request) async {
    if (isRecording) return;
    final now = clock();
    _id = '${now.microsecondsSinceEpoch}';
    _request = request;
    _startedAt = now;
    _points.clear();
    _route = RouteBuilder();
    _steps = null;
    _stepBase = null;
    _hasLeft = false;
    await store.saveActive(_session!);
    AppLog.log('tracking', '${request.kind.name} started');
    _listenToPositions();
    final steps = this.steps;
    if (request.kind == ActivityKind.workout && steps != null) {
      try {
        _stepSub = steps().listen(
          _onSteps,
          // Without the permission or a step sensor, there are no steps.
          onError: (Object e) => AppLog.log('tracking', 'no step count: $e'),
          cancelOnError: true,
        );
      } catch (e) {
        AppLog.log('tracking', 'no step count: $e');
      }
    }
    _timer = Timer.periodic(saveEvery, (_) => _tick());
    _emit();
  }

  void _listenToPositions() {
    final request = _request;
    if (request == null) return;
    try {
      _positionSub = positions(request).listen(
        _onFix,
        onError: (Object e) {
          // Location was switched off, for example; retried on the next tick.
          AppLog.log('tracking', 'position updates failed: $e');
          _positionSub?.cancel();
          _positionSub = null;
        },
        onDone: () => _positionSub = null,
      );
    } catch (e) {
      AppLog.log('tracking', 'could not get positions: $e');
    }
  }

  void _onFix(TrackPoint p) {
    final request = _request;
    final startedAt = _startedAt;
    if (request == null || startedAt == null) return;
    // A position the phone kept from before, not where it is now.
    if (p.time.isBefore(startedAt.subtract(_staleFix))) return;
    _fixes.add(p);
    _points.add(p);
    _route.add(p);
    _dirty = true;
    final destination = request.kind == ActivityKind.drive
        ? request.place
        : null;
    if (destination != null && !_hasLeft && isAwayFrom(destination, p)) {
      _hasLeft = true;
    }
    final end = autoEnd(
      kind: request.kind,
      startedAt: startedAt,
      now: clock(),
      point: p,
      destination: destination,
      hasLeft: _hasLeft,
    );
    if (end != null) {
      stop(end);
      return;
    }
    _emit();
  }

  void _onSteps(int sinceBoot) {
    final base = _stepBase ??= sinceBoot;
    // The counter starts again from zero after a restart of the phone.
    if (sinceBoot < base) _stepBase = sinceBoot - (_steps ?? 0);
    _steps = sinceBoot - _stepBase!;
    _dirty = true;
    _emit();
  }

  void _tick() {
    final request = _request;
    final startedAt = _startedAt;
    if (request == null || startedAt == null) return;
    final end = autoEnd(kind: request.kind, startedAt: startedAt, now: clock());
    if (end != null) {
      stop(end);
      return;
    }
    if (_positionSub == null) _listenToPositions();
    _save();
  }

  void _save() {
    final session = _session;
    if (!_dirty || session == null) return;
    _dirty = false;
    _saving = _saving.then((_) async {
      try {
        await store.saveActive(session);
      } catch (e) {
        AppLog.log('tracking', 'could not save the session: $e');
      }
    });
  }

  void _emit() {
    final s = status;
    if (s != null) onUpdate?.call(s);
  }

  /// Ends the session being recorded for [end] and saves it. Returns its
  /// summary, or null if none was being recorded.
  Future<SessionSummary?> stop(SessionEnd end) async {
    final session = _session;
    if (session == null) return null;
    _request = null;
    _timer?.cancel();
    _timer = null;
    await _positionSub?.cancel();
    _positionSub = null;
    await _stepSub?.cancel();
    _stepSub = null;
    await _saving;
    SessionSummary? summary;
    try {
      await store.saveActive(session);
      summary = await store.finishActive(end: end, endedAt: clock());
    } catch (e, st) {
      AppLog.log('tracking', 'could not finish the session: $e\n$st');
    }
    AppLog.log(
      'tracking',
      '${session.request.kind.name} ended (${end.name}): '
          '${summary == null ? 'not saved' : formatDistance(summary.distanceMeters)}',
    );
    if (summary != null) onFinished?.call(summary);
    return summary;
  }
}
