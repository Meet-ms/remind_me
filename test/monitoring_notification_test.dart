import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/services/notification_service.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('dexterous.com/flutter/local_notifications');

  test('the monitoring notification is one quiet line', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    final shown = <Map<Object?, Object?>>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'show') shown.add(call.arguments as Map);
      return call.method == 'initialize' ? true : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await NotificationService.instance.showMonitoringNotification(
      '1 reminder active',
    );

    final sent = shown.single;
    expect(sent['id'], NotificationService.serviceNotificationId);
    expect(sent['title'], '1 reminder active');
    expect(sent['body'], isNull);
    final android = sent['platformSpecifics']! as Map;
    expect(android['channelId'], NotificationService.serviceChannelId);
    expect(android['ongoing'], isTrue);
    expect(android['importance'], Importance.low.value);
  });
}
