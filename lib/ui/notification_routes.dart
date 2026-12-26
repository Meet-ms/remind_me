import 'package:material_ui/material_ui.dart';

import '../services/notification_service.dart';
import 'session_page.dart';
import 'tracking_page.dart';

/// Opens on [navigator] the page that the notification tap [tap] leads to.
Future<void> openNotificationTap(
  NavigatorState navigator,
  NotificationTap tap,
) async {
  final page = switch (tap) {
    TrackTap(:final request, :final confirmed) => TrackingPage(
      request: request,
      autoStart: confirmed,
    ),
    OpenTrackingTap() => const TrackingPage(),
    StopTrackingTap() => const TrackingPage(stopOnOpen: true),
    OpenSessionTap(:final id) => SessionPage(id: id),
  };
  await navigator.push(MaterialPageRoute<Object?>(builder: (_) => page));
}
