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

/// From when [history] (oldest first, as [mergeHistory] keeps it) holds every
/// delivery: not before [startedAt], when recording began or history was last
/// cleared, nor the retention cutoff, nor, once the oldest records have been
/// dropped for space, the oldest one kept. Null if [startedAt] is unknown.
DateTime? completeSince(
  List<TriggerRecord> history,
  DateTime? startedAt,
  DateTime now,
) {
  if (startedAt == null) return null;
  return [
    startedAt,
    now.subtract(historyRetention),
    if (history.length >= maxHistoryRecords) history.first.at,
  ].reduce((a, b) => a.isAfter(b) ? a : b);
}
