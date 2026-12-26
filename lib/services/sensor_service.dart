import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:network_info_plus/network_info_plus.dart';

import '../models/condition.dart';
import '../models/reminder.dart';
import 'geofence_state_store.dart';
import 'wifi_history_store.dart';

/// Reads device state. Only sensors required by [needed] are queried.
/// Location is not polled: it comes from geofence events recorded in
/// [GeofenceStateStore].
class SensorService {
  final _battery = Battery();
  final _network = NetworkInfo();

  static Set<ConditionType> neededTypes(Iterable<Reminder> reminders) => {
    for (final r in reminders.where((r) => r.enabled))
      for (final c in r.conditions) c.type,
  };

  Future<SensorSnapshot> read(Set<ConditionType> needed) async {
    Map<String, bool> geofences = const {};
    String? ssid;
    var wifiReadable = true;
    int? level;
    bool? charging;

    if (needed.contains(ConditionType.location)) {
      geofences = await GeofenceStateStore().load();
    }
    if (needed.contains(ConditionType.wifi)) {
      ssid = await currentWifiName();
      wifiReadable = ssid != null || await _missingWifiMeansDisconnected();
    }

    if (needed.contains(ConditionType.battery)) {
      try {
        level = await _battery.batteryLevel;
        final state = await _battery.batteryState;
        charging = state == BatteryState.charging || state == BatteryState.full;
      } catch (_) {}
    }

    return SensorSnapshot(
      now: DateTime.now(),
      geofenceInside: geofences,
      wifiSsid: ssid,
      wifiReadable: wifiReadable,
      batteryLevel: level,
      isCharging: charging,
    );
  }

  /// The network ID Android reports when it hides which network is connected.
  static const _hiddenBssid = '02:00:00:00:00:00';

  Future<bool> _missingWifiMeansDisconnected() async {
    try {
      final ios = defaultTargetPlatform == TargetPlatform.iOS;
      return missingWifiMeansDisconnected(
        ios: ios,
        locationOk: await locationProblem() == null,
        bssid: ios ? null : await _network.getWifiBSSID(),
        seenNetworks: ios && (await WifiHistoryStore().load()).isNotEmpty,
      );
    } catch (_) {
      return false;
    }
  }

  /// Whether a missing Wi-Fi name means "not connected", rather than a name
  /// the phone hides, which may not look like a disconnection. Both platforms
  /// hide it while the Location switch is off or location isn't allowed
  /// ([locationOk]). iOS also hides it if the build lacks the Wi-Fi
  /// entitlement, the only sign of which is never having seen a name
  /// ([seenNetworks]). Android also hides it from the background with "While
  /// using the app" only, and then reports a placeholder [bssid].
  @visibleForTesting
  static bool missingWifiMeansDisconnected({
    required bool ios,
    required bool locationOk,
    String? bssid,
    bool seenNetworks = false,
  }) {
    if (!locationOk) return false;
    return ios ? seenNetworks : bssid?.trim() != _hiddenBssid;
  }

  static String? _cleanSsid(String? raw) {
    if (raw == null) return null;
    var s = raw.trim();
    if (s.length >= 2 && s.startsWith('"') && s.endsWith('"')) {
      s = s.substring(1, s.length - 1);
    }
    if (s.isEmpty || s == '<unknown ssid>' || s == '0x') return null;
    return s;
  }

  /// Why a location fix is unavailable, or null if one should be obtainable.
  /// Pass [requestPermission] only from the foreground UI.
  static Future<String?> locationProblem({
    bool requestPermission = false,
  }) async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return 'Turn on Location in your phone settings.';
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied && requestPermission) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return 'Location permission is needed. Allow it in app settings.';
    }
    return null;
  }

  /// Returns a fresh fix, trying high accuracy first (can be slow indoors)
  /// and then falling back to a coarser or the last known position.
  Future<({double lat, double lon})?> currentPosition() async {
    for (final accuracy in [LocationAccuracy.high, LocationAccuracy.low]) {
      try {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: LocationSettings(
            accuracy: accuracy,
            timeLimit: const Duration(seconds: 15),
          ),
        );
        return (lat: pos.latitude, lon: pos.longitude);
      } catch (_) {}
    }
    try {
      final last = await Geolocator.getLastKnownPosition();
      if (last != null) return (lat: last.latitude, lon: last.longitude);
    } catch (_) {}
    return null;
  }

  /// The connected network's name, or null. Also remembers it so it can be
  /// offered later in the Wi-Fi trigger editor.
  Future<String?> currentWifiName() async {
    try {
      final name = _cleanSsid(await _network.getWifiName());
      if (name != null) {
        try {
          await WifiHistoryStore().record(name);
        } catch (_) {}
      }
      return name;
    } catch (_) {
      return null;
    }
  }
}
