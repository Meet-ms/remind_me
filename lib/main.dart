import 'dart:async';

import 'package:alarm/alarm.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'services/alarm_service.dart';
import 'services/app_log.dart';
import 'services/background_service.dart';
import 'services/notification_service.dart';
import 'ui/home_page.dart';
import 'ui/notification_routes.dart';
import 'ui/ring_page.dart';
import 'ui/theme/app_theme.dart';

final navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AppLog.log('app', 'app started on ${defaultTargetPlatform.name}');
  if (defaultTargetPlatform == TargetPlatform.android) {
    await MonitorService.init();
    await AlarmService.ensureInit();
    _showRingPageWhileRinging();
  }
  // Track, Stop and the like on notifications, while the app is running.
  NotificationService.onOpenApp = (tap) {
    final navigator = navigatorKey.currentState;
    if (navigator != null) unawaited(openNotificationTap(navigator, tap));
  };
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Urbanist',
    ], await rootBundle.loadString('assets/fonts/Urbanist-OFL.txt'));
  });
  runApp(const RemindMeApp());
}

/// Opens [RingPage] whenever an alarm starts ringing (including when the app
/// was launched by the alarm's full-screen notification).
void _showRingPageWhileRinging() {
  int? showing;

  void present(AlarmSettings alarm) {
    final nav = navigatorKey.currentState;
    if (nav == null) {
      // Launched by the alarm: the navigator doesn't exist until the first frame.
      WidgetsBinding.instance.addPostFrameCallback((_) => present(alarm));
      return;
    }
    nav.push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => RingPage(alarm: alarm),
      ),
    );
  }

  Alarm.ringing.listen((set) {
    if (showing != null && !set.containsId(showing!)) showing = null;
    if (showing != null || set.alarms.isEmpty) return;
    final alarm = set.alarms.first;
    showing = alarm.id;
    present(alarm);
  });
}

class RemindMeApp extends StatelessWidget {
  const RemindMeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigatorKey,
      title: 'Remind Me',
      theme: appTheme(Brightness.light),
      darkTheme: appTheme(Brightness.dark),
      home: const HomePage(),
    );
  }
}
