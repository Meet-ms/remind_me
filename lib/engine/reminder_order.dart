import '../models/reminder.dart';
import '../models/trigger_record.dart';

/// When each reminder last went off, from its own record and from [history],
/// which also holds what iOS delivered with the app closed.
Map<String, DateTime> lastWentOff(
  Iterable<Reminder> reminders,
  Iterable<TriggerRecord> history,
) {
  final latest = <String, DateTime>{
    for (final r in reminders) r.id: ?r.lastTriggeredAt,
  };
  for (final h in history) {
    final known = latest[h.id];
    if (known == null || h.at.isAfter(known)) latest[h.id] = h.at;
  }
  return latest;
}

/// [reminders] in list order: active ones first, then the others; within
/// each, the one that went off most recently first, and those that never
/// went off last, keeping their saved order.
List<Reminder> listOrder(
  Iterable<Reminder> reminders,
  Iterable<TriggerRecord> history,
) {
  final list = reminders.toList();
  final latest = lastWentOff(list, history);
  // Sorting positions keeps ties in saved order; List.sort isn't stable.
  int compare(int i, int j) {
    final a = list[i], b = list[j];
    if (a.enabled != b.enabled) return a.enabled ? -1 : 1;
    final byLatest = switch ((latest[a.id], latest[b.id])) {
      (final x?, final y?) => y.compareTo(x),
      (_?, null) => -1,
      (null, _?) => 1,
      (null, null) => 0,
    };
    return byLatest != 0 ? byLatest : i - j;
  }

  return [
    for (final i in List.generate(list.length, (i) => i)..sort(compare))
      list[i],
  ];
}
