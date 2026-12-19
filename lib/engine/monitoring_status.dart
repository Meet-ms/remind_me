import '../models/reminder.dart';

/// The line shown in Android's notification while triggers are monitored.
/// Gives counts only, never titles, as it can show on the lock screen.
String monitoringStatus(Iterable<Reminder> reminders) {
  final active = reminders.where((r) => r.enabled && r.needsPolling).toList();
  final count = active.length;
  final status = '$count ${count == 1 ? 'reminder' : 'reminders'} active';
  return active.any((r) => r.locationConditions.isNotEmpty)
      ? '$status · using location'
      : status;
}
