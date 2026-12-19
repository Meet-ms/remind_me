import 'dart:ui';

import 'package:workmanager/workmanager.dart';

import '../models/condition.dart';
import '../models/reminder.dart';
import 'app_log.dart';
import 'evaluation_service.dart';

/// Called by iOS when it grants background time.
@pragma('vm:entry-point')
void iosRefreshDispatcher() {
  Workmanager().executeTask((task, _) async {
    AppLog.source = 'refresh';
    DartPluginRegistrant.ensureInitialized();
    try {
      await runEvaluationPass(reason: 'ios-refresh');
      return true;
    } catch (e, st) {
      AppLog.log('refresh', 'background refresh failed: $e\n$st');
      return false;
    } finally {
      await AppLog.flush();
    }
  });
}

/// Asks iOS for occasional background time to check triggers it does not
/// report by itself (Wi-Fi, battery and mixed reminders). iOS decides when,
/// often hours apart.
class IosRefreshService {
  // Must match BGTaskSchedulerPermittedIdentifiers in Info.plist.
  static const _taskId = 'com.example.remindMe.refresh';
  static const _earliest = Duration(minutes: 15);

  static bool _initialized = false;

  static Future<void> sync(List<Reminder> reminders) async {
    try {
      if (!_initialized) {
        await Workmanager().initialize(iosRefreshDispatcher);
        _initialized = true;
      }
      if (needsRefresh(reminders)) {
        await Workmanager().registerPeriodicTask(
          _taskId,
          _taskId,
          initialDelay: _earliest,
        );
      } else {
        await Workmanager().cancelByUniqueName(_taskId);
      }
    } catch (e, st) {
      AppLog.log('refresh', 'could not set up background refresh: $e\n$st');
    }
  }

  /// Whether any enabled reminder depends on more than the clock or places,
  /// which iOS reports without a refresh.
  static bool needsRefresh(Iterable<Reminder> reminders) => reminders.any(
    (r) =>
        r.enabled &&
        !r.isTimeOnly &&
        !r.conditions.every((c) => c is LocationCondition),
  );
}
