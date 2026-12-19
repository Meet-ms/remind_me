import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('both platforms show the app as "Remind Me"', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml');
    expect(manifest.readAsStringSync(), contains('android:label="Remind Me"'));

    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    for (final key in ['CFBundleDisplayName', 'CFBundleName']) {
      expect(
        plist,
        matches(RegExp('<key>$key</key>\\s*<string>Remind Me</string>')),
      );
    }
  });
}
