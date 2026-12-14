import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/engine/wifi_networks.dart';

final _t = DateTime(2026, 1, 1, 12);
KnownWifi _k(String ssid, int minutesAgo) =>
    KnownWifi(ssid, _t.subtract(Duration(minutes: minutesAgo)));

void main() {
  group('rememberWifi', () {
    test('puts the network first and refreshes its time', () {
      final result = rememberWifi(
        [_k('Home', 5), _k('Office', 60)],
        'Office',
        _t,
      );
      expect(result.map((k) => k.ssid), ['Office', 'Home']);
      expect(result.first.lastSeen, _t);
    });

    test('treats names case-insensitively and trims them', () {
      final result = rememberWifi([_k('Home', 5)], '  HOME ', _t);
      expect(result.map((k) => k.ssid), ['HOME']);
    });

    test('ignores empty names', () {
      final history = [_k('Home', 5)];
      expect(rememberWifi(history, '  ', _t), history);
    });

    test('drops the oldest beyond the limit', () {
      var history = <KnownWifi>[];
      for (var i = 0; i < 5; i++) {
        history = rememberWifi(history, 'net$i', _t, max: 3);
      }
      expect(history.map((k) => k.ssid), ['net4', 'net3', 'net2']);
    });
  });

  group('suggestedNetworks', () {
    test('lists connected first, then recent, then configured, no repeats', () {
      final result = suggestedNetworks(
        history: [_k('Office', 60), _k('home', 5)],
        current: 'Cafe',
        configured: ['Home', 'Gym', ''],
      );
      expect(result, ['Cafe', 'home', 'Office', 'Gym']);
    });

    test('is empty when nothing is known', () {
      expect(suggestedNetworks(history: []), isEmpty);
    });
  });

  group('KnownWifi json', () {
    test('round trips and skips malformed entries', () {
      final k = KnownWifi.tryFromJson(_k('Home', 0).toJson());
      expect(k?.ssid, 'Home');
      expect(KnownWifi.tryFromJson({'ssid': 'x'}), isNull);
      expect(
        KnownWifi.tryFromJson({'ssid': ' ', 'lastSeen': _t.toIso8601String()}),
        isNull,
      );
      expect(KnownWifi.tryFromJson('nope'), isNull);
    });
  });
}
