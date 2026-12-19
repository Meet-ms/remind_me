import '../models/trigger_record.dart';

const historyRetention = Duration(days: 183);
const maxHistoryRecords = 500;

/// [existing] plus [added], oldest first, without repeats of the same reminder
/// in the same minute, trimmed to [historyRetention] and [maxHistoryRecords].
List<TriggerRecord> mergeHistory(
  Iterable<TriggerRecord> existing,
  Iterable<TriggerRecord> added,
  DateTime now,
) {
  final cutoff = now.subtract(historyRetention);
  final unique = {
    for (final r in [...existing, ...added])
      if (r.at.isAfter(cutoff))
        '${r.id}:${r.at.millisecondsSinceEpoch ~/ 60000}': r,
  };
  final sorted = unique.values.toList()..sort((a, b) => a.at.compareTo(b.at));
  return sorted.length <= maxHistoryRecords
      ? sorted
      : sorted.sublist(sorted.length - maxHistoryRecords);
}
