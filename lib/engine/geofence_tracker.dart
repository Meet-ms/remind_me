import 'dart:math' as math;

import '../models/condition.dart';
import '../utils/geo.dart';

/// A location fix as reported by the device.
class LocationFix {
  const LocationFix({
    required this.lat,
    required this.lon,
    required this.accuracy,
    required this.time,
  });

  final double lat;
  final double lon;

  /// Horizontal accuracy in meters.
  final double accuracy;
  final DateTime time;
}

/// Longest gap between two fixes that is still treated as one straight
/// stretch of travel when looking for a region crossed in between.
const maxCrossingGap = Duration(minutes: 5);

/// A fix this imprecise says little about a region of [radius]; the cap keeps
/// poor network fixes from flipping small regions.
bool isUsableFix(LocationFix fix, double radius) =>
    fix.accuracy <= radius.clamp(50.0, 200.0);

/// Works out how the inside/outside state of each region changed with
/// [current]. The result maps each [targets] key to the states to apply in
/// order; keys with no change are omitted.
///
/// A region crossed entirely between two fixes (e.g. on a fast train) yields
/// `[true, false]` so that both the arrival and the departure are seen.
Map<String, List<bool>> detectTransitions({
  required Map<String, LocationCondition> targets,
  required Map<String, bool> state,
  required LocationFix? previous,
  required LocationFix current,
}) {
  final changes = <String, List<bool>>{};
  for (final MapEntry(:key, value: c) in targets.entries) {
    if (!isUsableFix(current, c.radiusMeters)) continue;

    final distance = LocationCondition.distanceMeters(
      c.latitude,
      c.longitude,
      current.lat,
      current.lon,
    );
    final was = state[key];
    // A little slack on the way out stops a fix hovering at the edge from
    // toggling the region.
    final exitMargin = (c.radiusMeters * 0.1).clamp(5.0, 25.0);
    final inside = was == true
        ? distance <= c.radiusMeters + exitMargin
        : distance <= c.radiusMeters;

    if (was == null) {
      changes[key] = [inside];
    } else if (was == false &&
        !inside &&
        previous != null &&
        isUsableFix(previous, c.radiusMeters) &&
        current.time.difference(previous.time) <= maxCrossingGap &&
        distanceToSegmentMeters(
              c.latitude,
              c.longitude,
              previous.lat,
              previous.lon,
              current.lat,
              current.lon,
            ) <=
            c.radiusMeters) {
      changes[key] = [true, false];
    } else if (inside != was) {
      changes[key] = [inside];
    }
  }
  return changes;
}

/// How often and how precisely to sample location, driven by how close the
/// nearest region is, so that distant travel costs little battery.
enum TrackingProfile { far, near, close }

/// Metres to a region's edge below which each profile applies. A train at
/// ~30 m/s covers [farEdgeMeters] in about five minutes.
const farEdgeMeters = 10000.0;
const nearEdgeMeters = 2000.0;

TrackingProfile profileFor(double nearestEdgeMeters) {
  if (nearestEdgeMeters > farEdgeMeters) return TrackingProfile.far;
  if (nearestEdgeMeters > nearEdgeMeters) return TrackingProfile.near;
  return TrackingProfile.close;
}

/// Distance from [fix] to the edge of the nearest region (0 when inside).
double nearestEdgeMeters(Iterable<LocationCondition> targets, LocationFix fix) {
  var nearest = double.infinity;
  for (final c in targets) {
    final d =
        LocationCondition.distanceMeters(
          c.latitude,
          c.longitude,
          fix.lat,
          fix.lon,
        ) -
        c.radiusMeters;
    nearest = math.min(nearest, d);
  }
  return math.max(0, nearest);
}
