import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../engine/wifi_networks.dart';

/// Remembers the Wi-Fi networks the app has seen the device connected to.
/// The OS does not let apps read the saved-networks list, so this history is
/// what the Wi-Fi trigger editor can offer. Stays on the device.
class WifiHistoryStore {
  static const _key = 'wifi_history_v1';

  Future<List<KnownWifi>> load() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final raw = prefs.getString(_key);
    if (raw == null) return [];
    try {
      return [
        for (final item in jsonDecode(raw) as List)
          ?KnownWifi.tryFromJson(item),
      ];
    } catch (_) {
      return [];
    }
  }

  Future<void> _save(List<KnownWifi> list) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode([for (final k in list) k.toJson()]));
  }

  Future<void> record(String ssid) async {
    final history = await load();
    // Ticks run every minute; refreshing the timestamp that often is wasted.
    final latest = history.isEmpty ? null : history.first;
    if (latest != null &&
        latest.ssid.toLowerCase() == ssid.trim().toLowerCase() &&
        DateTime.now().difference(latest.lastSeen) <
            const Duration(minutes: 10)) {
      return;
    }
    await _save(rememberWifi(history, ssid, DateTime.now()));
  }

  Future<void> forget(String ssid) async => _save([
    for (final k in await load())
      if (k.ssid.toLowerCase() != ssid.toLowerCase()) k,
  ]);
}
