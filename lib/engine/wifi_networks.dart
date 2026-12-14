/// A Wi-Fi network this app has seen the device connected to.
class KnownWifi {
  const KnownWifi(this.ssid, this.lastSeen);

  final String ssid;
  final DateTime lastSeen;

  Map<String, dynamic> toJson() => {
    'ssid': ssid,
    'lastSeen': lastSeen.toIso8601String(),
  };

  static KnownWifi? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final ssid = json['ssid'];
    final seen = DateTime.tryParse('${json['lastSeen']}');
    if (ssid is! String || ssid.trim().isEmpty || seen == null) return null;
    return KnownWifi(ssid, seen);
  }
}

/// Most networks remembered; the least recently seen are dropped first.
const maxKnownWifi = 30;

bool _sameSsid(String a, String b) => a.toLowerCase() == b.toLowerCase();

/// Returns [history] with [ssid] marked as seen at [now], most recent first.
/// Names match case-insensitively, as SSIDs are compared elsewhere.
List<KnownWifi> rememberWifi(
  List<KnownWifi> history,
  String ssid,
  DateTime now, {
  int max = maxKnownWifi,
}) {
  final name = ssid.trim();
  if (name.isEmpty) return history;
  final result = [
    KnownWifi(name, now),
    ...history.where((k) => !_sameSsid(k.ssid, name)),
  ];
  return result.take(max).toList();
}

/// Network names to offer when setting up a Wi-Fi trigger: the connected
/// network first, then remembered ones (most recent first), then those used
/// by existing reminders. Duplicates and empty names are removed.
List<String> suggestedNetworks({
  required List<KnownWifi> history,
  String? current,
  Iterable<String> configured = const [],
}) {
  final result = <String>[];
  void add(String? name) {
    final n = name?.trim() ?? '';
    if (n.isNotEmpty && !result.any((r) => _sameSsid(r, n))) result.add(n);
  }

  add(current);
  final byRecency = [...history]
    ..sort((a, b) => b.lastSeen.compareTo(a.lastSeen));
  for (final k in byRecency) {
    add(k.ssid);
  }
  configured.forEach(add);
  return result;
}
