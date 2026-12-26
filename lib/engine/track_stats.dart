import 'dart:math' as math;

import '../models/activity.dart';
import '../models/condition.dart';
import '../models/tracked_session.dart';

/// Fixes less accurate than this, in metres, are left out of routes.
const maxUsableAccuracy = 50.0;

/// A move faster than this between two fixes, in m/s (about 250 km/h), is a
/// GPS jump rather than travel.
const maxPlausibleSpeed = 70.0;

/// Without a speed from the phone, speeds are taken over at least this
/// much of the route: between fixes a second apart they are too uneven.
const speedWindow = Duration(seconds: 10);

/// The shortest move, in metres, that counts as one: GPS wanders a few
/// metres while the phone stands still.
const minMove = 5.0;

/// The longest a session runs before it ends by itself, in case it was
/// forgotten.
Duration timeLimitFor(ActivityKind kind) => switch (kind) {
  ActivityKind.workout => const Duration(hours: 6),
  ActivityKind.drive => const Duration(hours: 12),
};

double _metres(TrackPoint a, TrackPoint b) =>
    LocationCondition.distanceMeters(a.lat, a.lon, b.lat, b.lon);

/// Builds a route from fixes as they come, leaving out those that are too
/// coarse, jumps, and wobble while standing still.
class RouteBuilder {
  final List<TrackPoint> _route = [];

  /// How far along the route each of its fixes is, in metres.
  final List<double> _along = [];
  double _distance = 0;
  double? _maxSpeed;
  double? _speed;

  /// The fixes kept, oldest first.
  List<TrackPoint> get route => List.unmodifiable(_route);

  /// Along the route, in metres.
  double get distance => _distance;

  /// The fastest speed seen, in m/s, or null before the first move.
  double? get maxSpeed => _maxSpeed;

  /// How fast the phone moves now, in m/s, going by the latest fix that
  /// told: 0 while it stands still. Null before it is known.
  double? get speed => _speed;

  /// The last fix left out as a jump, in case the next one shows that the
  /// route, not the fix, was wrong.
  TrackPoint? _jumped;

  /// Adds [p]; returns whether it was kept.
  bool add(TrackPoint p) {
    if (p.accuracy > maxUsableAccuracy || p.accuracy < 0) return false;
    final last = _route.lastOrNull;
    if (last == null) {
      _keep(p);
      return true;
    }
    final seconds = p.time.difference(last.time).inMilliseconds / 1000;
    if (seconds <= 0) return false;
    final metres = _metres(last, p);
    // Two coarse fixes can be this far apart without moving.
    final wobble = math.max(minMove, (last.accuracy + p.accuracy) / 4);
    if (metres < wobble) {
      _speed = 0;
      return false;
    }
    final speed = metres / seconds;
    if (speed > maxPlausibleSpeed) {
      final jumped = _jumped;
      _jumped = p;
      if (jumped == null || !_plausible(jumped, p)) return false;
      // Two fixes in a row agree with each other but not with the route, so
      // the route's end was off: a stale first fix, or a stretch of bad ones.
      // Go on from there without counting the jump.
      if (_route.length == 1) {
        _route.clear();
        _along.clear();
      }
      _keep(jumped);
      _jumped = null;
      return add(p);
    }
    _jumped = null;
    _distance += metres;
    _keep(p);
    // The phone's own reading is the better one, if it agrees roughly with
    // the move. Some phones report 0 when they have none.
    final measured = p.speed;
    final believed =
        measured != null && measured >= speed / 2 && measured <= speed * 2
        ? measured
        : null;
    final overWindow = _windowSpeed();
    _speed = believed ?? overWindow ?? speed;
    final top = believed ?? overWindow;
    if (top != null && top <= maxPlausibleSpeed && top > (_maxSpeed ?? 0)) {
      _maxSpeed = top;
    }
    return true;
  }

  void _keep(TrackPoint p) {
    _route.add(p);
    _along.add(_distance);
  }

  /// The speed over the stretch of route of at least [speedWindow] up to its
  /// last fix, or null while the route is shorter.
  double? _windowSpeed() {
    final last = _route.length - 1;
    for (var i = last - 1; i >= 0; i--) {
      final ms = _route[last].time.difference(_route[i].time).inMilliseconds;
      if (ms >= speedWindow.inMilliseconds) {
        return (_along[last] - _along[i]) / (ms / 1000);
      }
    }
    return null;
  }
}

/// Whether going from [a] to [b] is possible: later, and not too fast.
bool _plausible(TrackPoint a, TrackPoint b) {
  final seconds = b.time.difference(a.time).inMilliseconds / 1000;
  return seconds > 0 && _metres(a, b) / seconds <= maxPlausibleSpeed;
}

/// [points] built into a route (see [RouteBuilder]).
RouteBuilder routeOf(Iterable<TrackPoint> points) {
  final builder = RouteBuilder();
  for (final p in points) {
    builder.add(p);
  }
  return builder;
}

/// Whether [p] is at [destination]: within its radius, by a fix accurate
/// enough to tell.
bool isAt(LocationCondition destination, TrackPoint p) {
  if (p.accuracy > math.max(destination.radiusMeters, maxUsableAccuracy)) {
    return false;
  }
  return LocationCondition.distanceMeters(
        destination.latitude,
        destination.longitude,
        p.lat,
        p.lon,
      ) <=
      destination.radiusMeters;
}

/// Why a session should end by itself at [now], or null: it has run for its
/// [timeLimitFor], or a drive reached its [destination] at [point] after it
/// had been away from it ([hasLeft]).
SessionEnd? autoEnd({
  required ActivityKind kind,
  required DateTime startedAt,
  required DateTime now,
  TrackPoint? point,
  LocationCondition? destination,
  bool hasLeft = false,
}) {
  if (now.difference(startedAt) >= timeLimitFor(kind)) {
    return SessionEnd.timeLimit;
  }
  if (kind == ActivityKind.drive &&
      destination != null &&
      point != null &&
      hasLeft &&
      isAt(destination, point)) {
    return SessionEnd.arrived;
  }
  return null;
}

/// Whether [p] shows the phone away from [destination], so arriving there
/// later can end a drive.
bool isAwayFrom(LocationCondition destination, TrackPoint p) =>
    p.accuracy <= maxUsableAccuracy &&
    LocationCondition.distanceMeters(
          destination.latitude,
          destination.longitude,
          p.lat,
          p.lon,
        ) >
        destination.radiusMeters + p.accuracy;

/// The summary of [session] ended at [endedAt] for [end].
SessionSummary summarize(
  ActiveSession session, {
  required DateTime endedAt,
  required SessionEnd end,
}) {
  final route = routeOf(session.points);
  final request = session.request;
  return SessionSummary(
    id: session.id,
    kind: request.kind,
    reminderId: request.reminderId,
    title: request.title,
    placeName: request.placeName,
    startedAt: session.startedAt,
    endedAt: endedAt.isBefore(session.startedAt) ? session.startedAt : endedAt,
    distanceMeters: route.distance,
    end: end,
    steps: session.steps,
    maxSpeed: route.maxSpeed,
  );
}

/// "5.24 km" or "830 m".
String formatDistance(double metres) => metres.round() >= 1000
    ? '${(metres / 1000).toStringAsFixed(metres >= 100000 ? 0 : 2)} km'
    : '${metres.round()} m';

/// "1:02:05" or "12:05".
String formatDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(h > 0 ? 2 : 1, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

/// Minutes per kilometre, as "5:32 /km", or null without a usable speed.
String? formatPace(double? metresPerSecond) {
  if (metresPerSecond == null || metresPerSecond < 0.3) return null;
  final secondsPerKm = (1000 / metresPerSecond).round();
  final m = secondsPerKm ~/ 60;
  final s = (secondsPerKm % 60).toString().padLeft(2, '0');
  return '$m:$s /km';
}

/// "42 km/h", or null without a speed.
String? formatSpeed(double? metresPerSecond) =>
    metresPerSecond == null ? null : '${(metresPerSecond * 3.6).round()} km/h';
