import '../models/condition.dart';
import '../models/reminder.dart';
import 'service_plan.dart';

/// The line shown in Android's notification while triggers are monitored.
/// Gives counts only, never titles, as it can show on the lock screen.
///
/// Location reminders track the position, and Android only shows the Wi-Fi
/// name to apps that can use location, so both say "needs location" while
/// [locationUsable] is false. Only location reminders say "using location"
/// otherwise; Wi-Fi reminders don't use the position.
String monitoringStatus(
  Iterable<Reminder> reminders, {
  required bool locationUsable,
}) {
  final active = reminders.where((r) => r.enabled && r.needsPolling).toList();
  final count = active.length;
  final status = '$count ${count == 1 ? 'reminder' : 'reminders'} active';
  final tracksPosition = active.any((r) => r.locationConditions.isNotEmpty);
  final needsLocation =
      tracksPosition ||
      active.any((r) => r.conditions.any((c) => c is WifiCondition));
  if (needsLocation && !locationUsable) return '$status · needs location';
  return tracksPosition ? '$status · using location' : status;
}

/// Whether the monitoring service can use location with the app closed. It
/// needs the phone's Location switch on ([switchedOn]) and the permission.
/// With "While using the app" only, Android lets just a service that runs
/// with the location type ([withLocationType]) use it in the background.
bool monitoringCanUseLocation({
  required bool switchedOn,
  required LocationAccess access,
  required bool withLocationType,
}) =>
    switchedOn &&
    switch (access) {
      LocationAccess.always => true,
      LocationAccess.whileInUse => withLocationType,
      LocationAccess.none => false,
    };
