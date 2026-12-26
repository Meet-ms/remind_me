import 'package:material_ui/material_ui.dart';

import '../engine/calendar.dart';
import '../engine/history.dart';
import '../engine/reminder_order.dart';
import '../models/condition.dart';
import '../models/reminder.dart';
import '../models/tracked_session.dart';
import '../models/trigger_record.dart';
import 'condition_editors.dart';
import 'pull_down_panel.dart';
import 'reminder_card.dart';
import 'theme/app_theme.dart';
import 'week_calendar.dart';
import 'widgets/app_scaffold.dart';
import 'widgets/circle_button.dart';
import 'widgets/folder_tabs.dart';
import 'widgets/spark_border.dart';

/// What to open the editor with for a new item.
typedef NewItem = ({Delivery delivery, ConditionType? trigger, DateTime? date});

/// The tray holding the Create button and the trigger shortcuts.
@visibleForTesting
const createBarKey = Key('create-bar');

/// The home screen's layout. It only shows what it is given and reports what
/// the user does.
class HomeView extends StatefulWidget {
  const HomeView({
    super.key,
    required this.reminders,
    required this.history,
    this.sessions = const [],
    this.historyStartedAt,
    required this.loaded,
    required this.onCreate,
    required this.onOpen,
    required this.onOpenSession,
    required this.onToggle,
    required this.onDelete,
    required this.onSettings,
    required this.onLog,
    this.banner,
    this.clock = DateTime.now,
  });

  final List<Reminder> reminders;
  final List<TriggerRecord> history;

  /// Workouts and drives tracked, listed on their days.
  final List<SessionSummary> sessions;

  /// When history recording began or was last cleared. Until it is known, no
  /// time is listed as missed.
  final DateTime? historyStartedAt;
  final bool loaded;
  final ValueChanged<NewItem> onCreate;
  final ValueChanged<Reminder> onOpen;
  final ValueChanged<SessionSummary> onOpenSession;
  final void Function(Reminder, bool) onToggle;
  final ValueChanged<Reminder> onDelete;
  final VoidCallback onSettings;
  final VoidCallback onLog;

  /// A warning shown under the title.
  final Widget? banner;
  final DateTime Function() clock;

  @override
  State<HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends State<HomeView>
    with SingleTickerProviderStateMixin {
  late final _pull = AnimationController(vsync: this);
  final _dayKeys = List.generate(7, (_) => GlobalKey());
  var _tab = Delivery.notification;

  /// Null while the current week is shown, so it stays current over midnight.
  DateTime? _weekStart;

  /// The day tapped in the strip, to open the week at instead of today.
  DateTime? _openAt;
  var _wasUp = true;

  @override
  void initState() {
    super.initState();
    _pull.addListener(_onPull);
  }

  @override
  void dispose() {
    _pull.dispose();
    super.dispose();
  }

  void _changeWeek(int by) {
    final current = weekStartOf(widget.clock());
    final shown = _weekStart ?? current;
    final next = DateTime(shown.year, shown.month, shown.day + 7 * by);
    _showWeek(next == current ? null : next);
  }

  void _showWeek(DateTime? weekStart) {
    setState(() => _weekStart = weekStart);
    if (_pull.value > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollTo(widget.clock());
      });
    }
  }

  /// Opens the week at today, or at the tapped day, as the panel comes down.
  void _onPull() {
    final up = _pull.value == 0;
    if (_wasUp && !up) _scrollTo(_openAt ?? widget.clock());
    _wasUp = up;
  }

  /// Brings [day] into view, or the start of the week if it is another week.
  void _scrollTo(DateTime day) {
    final shown = _weekStart ?? weekStartOf(widget.clock());
    final index = weekStartOf(day) == shown ? day.weekday - 1 : 0;
    final target = _dayKeys[index].currentContext;
    if (target != null) Scrollable.ensureVisible(target);
  }

  Future<void> _showDay(DateTime day) async {
    _openAt = day;
    if (_pull.value > 0) _scrollTo(day);
    await PullDownPanel.settle(_pull, down: true);
    _openAt = null;
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final now = widget.clock();
    final weekStart = _weekStart ?? weekStartOf(now);
    final recordedSince = completeSince(
      widget.history,
      widget.historyStartedAt,
      now,
    );
    final entries = [
      for (final day in daysOfWeek(weekStart))
        entriesOn(
          day,
          reminders: widget.reminders,
          history: widget.history,
          now: now,
          recordedSince: recordedSince,
          sessions: widget.sessions,
        ),
    ];

    return GradientBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _Header(onLog: widget.onLog, onSettings: widget.onSettings),
              ?widget.banner,
              WeekSwipe(
                onWeekChange: _changeWeek,
                child: WeekStrip(
                  weekStart: weekStart,
                  entries: entries,
                  today: now,
                  onDayTap: _showDay,
                  onWeekChange: _changeWeek,
                  onToday: () => _showWeek(null),
                ),
              ),
              Expanded(
                child: AnimatedBuilder(
                  animation: _pull,
                  // Back returns to the cards before it leaves the app.
                  builder: (context, child) => PopScope(
                    canPop: _pull.value == 0,
                    onPopInvokedWithResult: (didPop, _) {
                      if (!didPop) PullDownPanel.settle(_pull, down: false);
                    },
                    child: child!,
                  ),
                  child: PullDownPanel(
                    controller: _pull,
                    color: palette.panel,
                    backdrop: WeekSwipe(
                      onWeekChange: _changeWeek,
                      child: WeekAgenda(
                        weekStart: weekStart,
                        entries: entries,
                        today: now,
                        dayKeys: _dayKeys,
                        onAdd: (date) => widget.onCreate((
                          delivery: _tab,
                          trigger: ConditionType.time,
                          date: date,
                        )),
                        onOpen: widget.onOpen,
                        onOpenSession: widget.onOpenSession,
                      ),
                    ),
                    header: FolderTabs(
                      labels: const ['Reminders', 'Alarms'],
                      badges: [
                        for (final d in Delivery.values)
                          widget.reminders
                              .where((r) => r.enabled && r.delivery == d)
                              .length,
                      ],
                      selected: _tab.index,
                      color: palette.panel,
                      onSelected: (i) {
                        setState(() => _tab = Delivery.values[i]);
                        PullDownPanel.settle(_pull, down: false);
                      },
                    ),
                    body: widget.loaded
                        ? _list(context, now)
                        : const Center(child: CircularProgressIndicator()),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _list(BuildContext context, DateTime now) {
    final theme = Theme.of(context);
    final items = listOrder(
      widget.reminders.where((r) => r.delivery == _tab),
      widget.history,
    );
    final isAlarm = _tab == Delivery.alarm;
    final active = items.where((r) => r.enabled).length;

    return ListView.builder(
      key: PageStorageKey(_tab),
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        24 + MediaQuery.paddingOf(context).bottom,
      ),
      itemCount: items.length + 1,
      itemBuilder: (context, i) {
        if (i > 0) {
          final r = items[i - 1];
          return ReminderCard(
            reminder: r,
            now: now,
            onTap: () => widget.onOpen(r),
            onToggle: (v) => widget.onToggle(r, v),
            onDelete: () => widget.onDelete(r),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  isAlarm ? 'Your alarms' : 'Your reminders',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text('$active Active', style: theme.textTheme.titleMedium),
              ],
            ),
            _CreateBar(delivery: _tab, onCreate: widget.onCreate),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'No ${isAlarm ? 'alarms' : 'reminders'} yet. Create one '
                  'triggered by time, location, Wi-Fi or battery.',
                  textAlign: TextAlign.center,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.onLog, required this.onSettings});

  final VoidCallback onLog;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 10,
                ),
                decoration: ShapeDecoration(
                  color: theme.colorScheme.surface,
                  shape: const StadiumBorder(),
                ),
                child: Text(
                  'Remind Me',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
          CircleButton(
            icon: Icons.bug_report_outlined,
            tooltip: 'Diagnostic log',
            onPressed: onLog,
          ),
          CircleButton(
            icon: Icons.settings_outlined,
            tooltip: 'Settings',
            onPressed: onSettings,
          ),
        ],
      ),
    );
  }
}

class _CreateBar extends StatelessWidget {
  const _CreateBar({required this.delivery, required this.onCreate});

  final Delivery delivery;
  final ValueChanged<NewItem> onCreate;

  void _create(ConditionType? trigger) =>
      onCreate((delivery: delivery, trigger: trigger, date: null));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);
    return Container(
      key: createBarKey,
      padding: const EdgeInsets.all(6),
      decoration: ShapeDecoration(
        color: palette.tray,
        shape: const StadiumBorder(),
      ),
      child: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: 6),
              child: TextButton(
                style: TextButton.styleFrom(
                  backgroundColor: theme.colorScheme.surface,
                  foregroundColor: theme.colorScheme.onSurface,
                  shape: const StadiumBorder(),
                  elevation: raisedElevation,
                  shadowColor: palette.shadow,
                  surfaceTintColor: Colors.transparent,
                  // The content below sets the size, so the spark runs
                  // exactly along the edge. The touch area stays 48 high.
                  padding: EdgeInsets.zero,
                  minimumSize: Size.zero,
                ),
                onPressed: () => _create(null),
                child: SparkBorder(
                  sparkColor: palette.spark,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: double.infinity,
                      minHeight: 40,
                    ),
                    child: const Align(
                      heightFactor: 1,
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        // Shrinks rather than cutting the word off on narrow
                        // screens.
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            spacing: 4,
                            children: [
                              Icon(Icons.add, size: 18),
                              Text('Create'),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          for (final type in ConditionType.values)
            CircleButton(
              icon: iconFor(type),
              tooltip: 'New with ${labelFor(type)}',
              color: palette.forTrigger(type),
              size: 40,
              shadow: palette.shadow,
              onPressed: () => _create(type),
            ),
        ],
      ),
    );
  }
}
