import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/tracked_session.dart';

/// When each workout reminder last offered to track, so arriving again
/// doesn't ask twice. Written from background isolates too, so every read
/// reloads from disk.
class ActivityPromptStore {
  static const _key = 'activity_prompts_v1';

  Future<Map<String, DateTime>> load() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    try {
      final raw = jsonDecode(prefs.getString(_key) ?? '{}') as Map;
      return {
        for (final MapEntry(:key, :value) in raw.entries)
          if (value is int) '$key': DateTime.fromMillisecondsSinceEpoch(value),
      };
    } catch (_) {
      return {};
    }
  }

  /// Records that [ids] offered at [at], forgetting reminders not in
  /// [existing] (deleted since).
  Future<void> record(
    Iterable<String> ids,
    DateTime at, {
    required Set<String> existing,
  }) async {
    final all = {...await load()};
    for (final id in ids) {
      all[id] = at;
    }
    all.removeWhere((id, _) => !existing.contains(id));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode({
        for (final MapEntry(:key, :value) in all.entries)
          key: value.millisecondsSinceEpoch,
      }),
    );
  }
}

/// A request to start tracking, handed from the app to the Android
/// monitoring service through the saved settings, so it isn't lost while the
/// service is still starting.
class TrackingRequestStore {
  static const _key = 'tracking_request_v1';

  /// Requests older than this are dropped rather than started late.
  static const maxAge = Duration(minutes: 2);

  Future<void> save(TrackingRequest request, DateTime at) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode({
        'request': request.toJson(),
        'at': at.millisecondsSinceEpoch,
      }),
    );
  }

  /// The waiting request, if one was made in the last [maxAge], and removes
  /// it.
  Future<TrackingRequest?> take(DateTime now) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final raw = prefs.getString(_key);
    if (raw == null) return null;
    await prefs.remove(_key);
    try {
      final j = jsonDecode(raw) as Map;
      final at = DateTime.fromMillisecondsSinceEpoch(j['at'] as int);
      if (now.difference(at) > maxAge) return null;
      return TrackingRequest.fromJson(j['request']);
    } catch (_) {
      return null;
    }
  }

  /// Whether a request is waiting, without removing it.
  Future<bool> hasPending(DateTime now) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final raw = prefs.getString(_key);
    if (raw == null) return false;
    try {
      final at = DateTime.fromMillisecondsSinceEpoch(
        (jsonDecode(raw) as Map)['at'] as int,
      );
      return now.difference(at) <= maxAge;
    } catch (_) {
      return false;
    }
  }
}
