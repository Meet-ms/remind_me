import '../models/condition.dart';
import '../models/reminder.dart';

/// One-line summary of the sensor data used for a pass. Wi-Fi names and
/// coordinates are left out; only what is needed to follow the decisions.
String describeSnapshot(SensorSnapshot s, Set<ConditionType> needed) {
  final parts = <String>[];
  if (needed.contains(ConditionType.location)) {
    final inside = s.geofenceInside.values.where((v) => v).length;
    parts.add('regions=${s.geofenceInside.length} (inside=$inside)');
  }
  if (needed.contains(ConditionType.wifi)) {
    final wifi = !s.wifiReadable
        ? 'unreadable'
        : s.wifiSsid == null
        ? 'none'
        : 'connected';
    parts.add('wifi=$wifi');
  }
  if (needed.contains(ConditionType.battery)) {
    parts.add('battery=${s.batteryLevel}% charging=${s.isCharging}');
  }
  return parts.isEmpty ? 'time only' : parts.join(' ');
}

/// Explains what happened to [before] in one evaluation pass, condition by
/// condition, so a missed or unexpected trigger can be traced from the log.
/// [after] is the reminder as returned by the evaluation; [fired] says
/// whether it triggered.
String describeEvaluation(
  Reminder before,
  Reminder after,
  SensorSnapshot snapshot, {
  required bool fired,
}) {
  final head = '"${before.title}" (${before.id})';
  final unknown = before.conditions.where((c) => !c.isKnown(snapshot));
  if (unknown.isNotEmpty) {
    final names = unknown.map((c) => c.type.name).toSet().join(', ');
    return '$head waiting for data: $names';
  }

  final conditions = before.conditions
      .map((c) => '${c.isSatisfied(snapshot) ? 'T' : 'F'} ${c.describe()}')
      .join(' | ');
  final combined = before.evaluate(snapshot);
  final outcome = fired
      ? 'FIRED${after.enabled ? '' : ' (one-time, now disabled)'}'
      : _noFireReason(before.lastState, combined);
  return '$head ${before.combinator.name}: [$conditions] => $combined, '
      'last=${before.lastState} -> ${after.lastState}, $outcome';
}

String _noFireReason(bool? last, bool now) {
  if (last == null) return 'baseline recorded, no fire';
  if (last && now) return 'no fire (still true since last fire)';
  if (!last && !now) return 'no fire (conditions not met)';
  return 'no fire (turned false, re-armed)';
}
