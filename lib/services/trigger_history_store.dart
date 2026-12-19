import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../engine/history.dart';
import '../models/trigger_record.dart';
import 'app_log.dart';

/// What was delivered and when, kept on the device. Written by the UI and
/// background isolates, so every read first reloads from disk.
class TriggerHistoryStore {
  static const _key = 'trigger_history_v1';
  static const _clearedKey = 'trigger_history_cleared';

  static Future<void> _lastWrite = Future.value();

  Future<List<TriggerRecord>> load() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    try {
      final raw = prefs.getString(_key);
      if (raw == null) return [];
      return [
        for (final e in jsonDecode(raw) as List)
          TriggerRecord.fromJson(e as Map<String, dynamic>),
      ];
    } catch (_) {
      return [];
    }
  }

  /// Never throws: history must not stop a reminder from being delivered.
  Future<void> add(Iterable<TriggerRecord> records) =>
      _lastWrite = _lastWrite.then((_) async {
        try {
          if (records.isEmpty) return;
          final existing = await load();
          final prefs = await SharedPreferences.getInstance();
          final cleared = prefs.getInt(_clearedKey) ?? 0;
          final merged = mergeHistory(
            existing,
            // iOS deliveries are worked out later, so some may predate a clear.
            records.where((r) => r.at.millisecondsSinceEpoch > cleared),
            DateTime.now(),
          );
          await prefs.setString(
            _key,
            jsonEncode([for (final r in merged) r.toJson()]),
          );
        } catch (e, st) {
          AppLog.log('history', 'could not save history: $e\n$st');
        }
      });

  Future<void> clear() async {
    await _lastWrite;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
    await prefs.setInt(_clearedKey, DateTime.now().millisecondsSinceEpoch);
  }
}
