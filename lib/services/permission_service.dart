import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

import '../engine/service_plan.dart';
import '../models/condition.dart';
import 'notification_service.dart';

/// Requests only the permissions the given condition types need.
class PermissionService {
  static Future<void> requestFor(Set<ConditionType> types) async {
    await NotificationService.instance.requestPermission();

    final needsLocation =
        types.contains(ConditionType.location) ||
        types.contains(ConditionType.wifi); // Android hides SSID without it
    if (needsLocation) {
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        // Geolocator needs no Podfile setup; a second request upgrades
        // "while using" to "always" so geofences fire with the app closed.
        var p = await Geolocator.requestPermission();
        if (p == LocationPermission.whileInUse) {
          p = await Geolocator.requestPermission();
        }
        return;
      }
      final whenInUse = await Permission.locationWhenInUse.request();
      if (whenInUse.isGranted) {
        // Needed so triggers keep working while the app is closed.
        await Permission.locationAlways.request();
      }
    }
  }

  static Future<LocationAccess> locationAccess() async =>
      switch (await Geolocator.checkPermission()) {
        LocationPermission.always => LocationAccess.always,
        LocationPermission.whileInUse => LocationAccess.whileInUse,
        _ => LocationAccess.none,
      };

  static Future<bool> hasBackgroundLocation() async =>
      await locationAccess() == LocationAccess.always;

  static Future<void> openSettings() => openAppSettings();
}
