import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

import '../models/condition.dart';
import '../models/reminder.dart';
import '../models/trigger_record.dart';
import '../services/background_service.dart';
import '../services/app_log.dart';
import '../services/evaluation_service.dart';
import '../services/geofence_service.dart';
import '../services/ios_time_scheduler.dart';
import '../services/notification_service.dart';
import '../services/permission_service.dart';
import '../services/reminder_store.dart';
import '../services/sensor_service.dart';
import '../services/trigger_history_store.dart';
import 'edit_reminder_page.dart';
import 'home_view.dart';
import 'log_page.dart';
import 'new_reminder_page.dart';
import 'settings_page.dart';

export 'reminder_card.dart' show confirmDeleteReminder;

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  final _store = ReminderStore();
  List<Reminder> _reminders = [];
  List<TriggerRecord> _history = [];
  DateTime? _historyStartedAt;
  bool _loaded = false;
  bool _missingBackgroundLocation = false;
  StreamSubscription<Object?>? _serviceSub;
  Future<void> _lastSync = Future.value();

  bool get _isIos => defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _serviceSub = MonitorService.onUpdated.listen((_) => _reload());
    _reload().then((_) => _syncRuntime(_reminders));
    // Builds the list of known networks offered by the Wi-Fi trigger editor.
    unawaited(SensorService().currentWifiName());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _serviceSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Nothing polls on iOS, so check triggers (and permissions changed in
      // the settings) whenever the app is opened.
      _reload().then((_) async {
        if (_isIos) await _syncRuntime(await _store.load(), quiet: true);
      });
      unawaited(SensorService().currentWifiName());
    }
  }

  Future<void> _reload() async {
    final list = await _store.load();
    final needsLocation = list.any(
      (r) =>
          r.enabled &&
          r.conditions.any(
            (c) =>
                c.type == ConditionType.location ||
                // iOS hides the network name in the background without it.
                (_isIos && c.type == ConditionType.wifi),
          ),
    );
    final missing =
        needsLocation && !await PermissionService.hasBackgroundLocation();
    // So the calendar doesn't list what iOS delivered as missed.
    if (_isIos) await IosTimeScheduler.recordDeliveries();
    final historyStore = TriggerHistoryStore();
    final history = await historyStore.load();
    final historyStartedAt = await historyStore.startedAt();
    if (!mounted) return;
    setState(() {
      _reminders = list;
      _history = history;
      _historyStartedAt = historyStartedAt;
      _loaded = true;
      _missingBackgroundLocation = missing;
    });
  }

  Future<void> _persist(List<Reminder> list) async {
    await _store.save(list);
    await _reload();
    await _syncRuntime(list);
  }

  /// Brings geofences, the polling service and notification channels in step
  /// with the saved reminders, then evaluates once so new reminders get a
  /// baseline. Calls run one at a time.
  Future<void> _syncRuntime(List<Reminder> list, {bool quiet = false}) {
    final sync = _lastSync.then((_) => _doSync(list, quiet));
    _lastSync = sync.then<void>((_) {}, onError: (_) {});
    return sync;
  }

  Future<void> _doSync(List<Reminder> list, bool quiet) async {
    final geofencesOk = await GeofenceService.sync(list);
    await MonitorService.sync(list);
    await NotificationService.instance.pruneChannels();
    if (!mounted) return;
    final usesLocation = list.any(
      (r) => r.enabled && r.locationConditions.isNotEmpty,
    );
    if (!quiet && !geofencesOk && usesLocation) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not register location triggers. Allow location “all the time”.',
          ),
        ),
      );
    }
    unawaited(runEvaluationPass(reason: 'ui-sync').then((_) => _reload()));
  }

  Future<void> _create(NewItem item) => _edit(
    NewReminderPage(
      startWith: item.trigger,
      delivery: item.delivery,
      date: item.date,
    ),
  );

  Future<void> _addOrEdit(Reminder existing) =>
      _edit(EditReminderPage(initial: existing));

  /// Opens [page], a [NewReminderPage] or an [EditReminderPage], and saves
  /// the reminder it returns.
  Future<void> _edit(Widget page) async {
    final result = await Navigator.push<Reminder>(
      context,
      MaterialPageRoute(builder: (_) => page),
    );
    if (result == null) return;
    await PermissionService.requestFor({
      for (final c in result.conditions) c.type,
    });
    final current = await _store.load();
    final idx = current.indexWhere((r) => r.id == result.id);
    if (idx >= 0) {
      await dismissDelivery(current[idx]);
      current[idx] = result;
    } else {
      current.insert(0, result);
    }
    await _persist(current);
  }

  Future<void> _toggle(Reminder r, bool enabled) async {
    if (enabled) {
      await PermissionService.requestFor({
        for (final c in r.conditions) c.type,
      });
    } else {
      await dismissDelivery(r);
    }
    final current = await _store.load();
    final idx = current.indexWhere((x) => x.id == r.id);
    if (idx < 0) return;
    current[idx] = r.switched(enabled, DateTime.now());
    await _persist(current);
  }

  Future<void> _delete(Reminder r) async {
    AppLog.log('ui', 'deleted reminder "${r.title}" (${r.id})');
    await dismissDelivery(r);
    final current = await _store.load();
    current.removeWhere((x) => x.id == r.id);
    await _persist(current);
  }

  Future<void> _openSettings() async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
    );
    // A new sound needs new channels and rescheduled notifications.
    await _reload();
    final list = await _store.load();
    if (mounted) await _syncRuntime(list, quiet: true);
  }

  Future<void> _openLog() => Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => const LogPage()),
  );

  @override
  Widget build(BuildContext context) {
    return HomeView(
      reminders: _reminders,
      history: _history,
      historyStartedAt: _historyStartedAt,
      loaded: _loaded,
      onCreate: _create,
      onOpen: _addOrEdit,
      onToggle: _toggle,
      onDelete: _delete,
      onSettings: _openSettings,
      onLog: _openLog,
      banner: _missingBackgroundLocation
          ? MaterialBanner(
              backgroundColor: Colors.transparent,
              content: Text(
                _isIos
                    ? 'Location and Wi-Fi reminders need “Always” location access to work when the app is closed.'
                    : 'Location reminders need “Allow all the time” location access to work when the app is closed.',
              ),
              actions: const [
                TextButton(
                  onPressed: PermissionService.openSettings,
                  child: Text('Open settings'),
                ),
              ],
            )
          : null,
    );
  }
}
