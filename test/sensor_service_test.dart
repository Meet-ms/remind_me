import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/services/sensor_service.dart';

void main() {
  group('a missing Wi-Fi name', () {
    bool disconnected({
      required bool ios,
      bool locationOk = true,
      String? bssid,
      bool seenNetworks = false,
    }) => SensorService.missingWifiMeansDisconnected(
      ios: ios,
      locationOk: locationOk,
      bssid: bssid,
      seenNetworks: seenNetworks,
    );

    test('on Android means not connected when location can be used', () {
      expect(disconnected(ios: false), isTrue);
    });

    test('on Android is unknown with location off or not allowed', () {
      // So a "Not connected to …" reminder doesn't go off by mistake.
      expect(disconnected(ios: false, locationOk: false), isFalse);
    });

    test('on Android is unknown when the network is hidden', () {
      expect(disconnected(ios: false, bssid: '02:00:00:00:00:00'), isFalse);
      expect(disconnected(ios: false, bssid: ' 02:00:00:00:00:00 '), isFalse);
      expect(disconnected(ios: false, bssid: 'a4:2b:b0:11:22:33'), isTrue);
    });

    test('on iOS needs location and a name seen before', () {
      expect(disconnected(ios: true, seenNetworks: true), isTrue);
      expect(disconnected(ios: true), isFalse);
      expect(
        disconnected(ios: true, locationOk: false, seenNetworks: true),
        isFalse,
      );
    });
  });
}
