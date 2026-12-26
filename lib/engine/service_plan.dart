import '../models/reminder.dart';

/// Location permission, as far as the Android monitoring service needs it.
enum LocationAccess {
  none,

  /// "While using the app".
  whileInUse,

  /// "Allow all the time".
  always,
}

/// What `MonitorService.sync` does to bring the service in step.
enum ServiceAction {
  /// Not running, and nothing needs it.
  none,

  /// Not running, but an enabled reminder needs it.
  start,

  /// Running and still needed: re-check the triggers straight away.
  evaluate,

  /// Running without the location type, which it now needs.
  restart,

  /// Running, but no enabled reminder needs it any more.
  stop,
}

/// What the Android monitoring service needs for a set of reminders, and
/// while it records a workout or drive (`tracking`).
class ServicePlan {
  factory ServicePlan(Iterable<Reminder> reminders, {bool tracking = false}) {
    final active = reminders.where((r) => r.enabled && r.needsPolling);
    return ServicePlan._(
      shouldRun: tracking || active.isNotEmpty,
      usesLocation:
          tracking || active.any((r) => r.locationConditions.isNotEmpty),
    );
  }

  const ServicePlan._({required this.shouldRun, required this.usesLocation});

  /// Whether an enabled reminder, or tracking, needs the service. Without
  /// tracking, this also decides whether Android restarts it after a reboot
  /// or an app update.
  final bool shouldRun;

  /// Whether an enabled reminder has a location condition, or tracking
  /// records positions.
  final bool usesLocation;

  /// Whether to start the service with the location type.
  ///
  /// Started from the app, "while using" location is enough. Started in the
  /// background (after a reboot or a geofence event), Android 14+ refuses a
  /// location service without "Allow all the time" and stops the app, so the
  /// type is left out then.
  bool locationType(LocationAccess access, {required bool inBackground}) =>
      shouldRun &&
      usesLocation &&
      (inBackground
          ? access == LocationAccess.always
          : access != LocationAccess.none);

  /// What to do from the app, given whether the service is [running], whether
  /// it was started with the location type ([runningWithLocation]) and
  /// whether it should have it now ([wantsLocationType]).
  ServiceAction syncAction({
    required bool running,
    required bool runningWithLocation,
    required bool wantsLocationType,
  }) {
    if (!running) return shouldRun ? ServiceAction.start : ServiceAction.none;
    if (!shouldRun) return ServiceAction.stop;
    if (wantsLocationType && !runningWithLocation) return ServiceAction.restart;
    return ServiceAction.evaluate;
  }
}
