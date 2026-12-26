import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/calendar.dart';
import '../engine/track_stats.dart';
import '../models/reminder.dart';
import '../models/tracked_session.dart';
import 'reminder_fields.dart';
import 'theme/app_theme.dart';

/// Monday of the week containing [day].
DateTime weekStartOf(DateTime day) =>
    DateTime(day.year, day.month, day.day - (day.weekday - DateTime.monday));

/// The seven days from [weekStart], in calendar days across clock changes.
List<DateTime> daysOfWeek(DateTime weekStart) => [
  for (var i = 0; i < 7; i++)
    DateTime(weekStart.year, weekStart.month, weekStart.day + i),
];

/// Changes week on a horizontal swipe.
class WeekSwipe extends StatelessWidget {
  const WeekSwipe({super.key, required this.onWeekChange, required this.child});

  /// Called with -1 or 1.
  final ValueChanged<int> onWeekChange;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;
        if (velocity.abs() > 100) onWeekChange(velocity < 0 ? 1 : -1);
      },
      child: child,
    );
  }
}

/// The always visible row of days, with dots for what each one holds.
class WeekStrip extends StatelessWidget {
  const WeekStrip({
    super.key,
    required this.weekStart,
    required this.entries,
    required this.today,
    required this.onDayTap,
    required this.onWeekChange,
    required this.onToday,
  });

  final DateTime weekStart;

  /// One list per day of the week.
  final List<List<CalendarEntry>> entries;
  final DateTime today;
  final ValueChanged<DateTime> onDayTap;

  /// Called with -1 or 1.
  final ValueChanged<int> onWeekChange;
  final VoidCallback onToday;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final days = daysOfWeek(weekStart);
    final format = DateFormat.MMMd();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Previous week',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.chevron_left),
                onPressed: () => onWeekChange(-1),
              ),
              Expanded(
                child: Text(
                  '${format.format(days.first)} – ${format.format(days.last)}',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
              ),
              if (weekStart != weekStartOf(today))
                TextButton(onPressed: onToday, child: const Text('Today')),
              IconButton(
                tooltip: 'Next week',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.chevron_right),
                onPressed: () => onWeekChange(1),
              ),
            ],
          ),
          Row(
            children: [
              for (var i = 0; i < days.length; i++)
                Expanded(
                  child: _DayCell(
                    day: days[i],
                    entries: entries[i],
                    isToday: DateUtils.isSameDay(days[i], today),
                    onTap: () => onDayTap(days[i]),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.entries,
    required this.isToday,
    required this.onTap,
  });

  final DateTime day;
  final List<CalendarEntry> entries;
  final bool isToday;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurface;
    final count = '${entries.length} ${entries.length == 1 ? 'item' : 'items'}';
    return Semantics(
      button: true,
      label: '${DateFormat.MMMMEEEEd().format(day)}, $count',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        key: ValueKey(day),
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 2),
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            color: isToday ? theme.colorScheme.surface : null,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            children: [
              FittedBox(
                child: Text(
                  DateFormat.E().format(day),
                  style: theme.textTheme.labelSmall,
                ),
              ),
              FittedBox(
                child: Text(
                  '${day.day}',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              SizedBox(
                height: 8,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: 2,
                  children: [
                    // Ringed for past, filled for upcoming.
                    for (final e in entries.take(3))
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: e.isPast ? null : ink,
                          border: Border.all(color: ink),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The week's tasks listed by day, revealed by pulling the panel down.
class WeekAgenda extends StatelessWidget {
  const WeekAgenda({
    super.key,
    required this.weekStart,
    required this.entries,
    required this.today,
    required this.dayKeys,
    required this.onAdd,
    required this.onOpen,
    required this.onOpenSession,
  });

  final DateTime weekStart;
  final List<List<CalendarEntry>> entries;
  final DateTime today;

  /// One per day, so the page can scroll a day into view.
  final List<GlobalKey> dayKeys;
  final ValueChanged<DateTime> onAdd;
  final ValueChanged<Reminder> onOpen;
  final ValueChanged<SessionSummary> onOpenSession;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final days = daysOfWeek(weekStart);
    final startOfToday = DateUtils.dateOnly(today);
    final format = DateFormat.MMMEd();
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < days.length; i++)
            Column(
              key: dayKeys[i],
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 40),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          DateUtils.isSameDay(days[i], today)
                              ? 'Today · ${format.format(days[i])}'
                              : format.format(days[i]),
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      // Nothing new can happen on a day that is over.
                      if (!days[i].isBefore(startOfToday))
                        IconButton(
                          tooltip: 'Add for ${format.format(days[i])}',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.add),
                          onPressed: () => onAdd(days[i]),
                        ),
                    ],
                  ),
                ),
                for (final e in entries[i])
                  if (e.session case final session?)
                    _SessionTile(session: session, onOpen: onOpenSession)
                  else
                    _EntryTile(entry: e, onOpen: onOpen),
                if (entries[i].isEmpty)
                  Text('Nothing', style: theme.textTheme.bodySmall),
                const SizedBox(height: 8),
              ],
            ),
        ],
      ),
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({required this.entry, required this.onOpen});

  final CalendarEntry entry;
  final ValueChanged<Reminder> onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);
    final reminder = entry.reminder;
    final isAlarm = entry.delivery == Delivery.alarm;
    final at = entry.at;
    final status = switch (entry.kind) {
      EntryKind.wentOff => 'Went off',
      EntryKind.missed => "Didn't go off",
      EntryKind.anyTime => entry.triggers,
      EntryKind.scheduled when entry.conditional => 'If other triggers match',
      EntryKind.scheduled || EntryKind.tracked => null,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: entry.isPast
            ? theme.colorScheme.surface.withValues(alpha: 0.5)
            : isAlarm
            ? palette.wifi
            : palette.time,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: reminder == null ? null : () => onOpen(reminder),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Text(
                  at == null ? 'Any time' : DateFormat.Hm().format(at),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(entry.title),
                      if (status != null && status.isNotEmpty)
                        Text(status, style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
                Icon(
                  isAlarm ? Icons.alarm : Icons.notifications_outlined,
                  size: 18,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A tracked workout or drive; opens its figures and route.
class _SessionTile extends StatelessWidget {
  const _SessionTile({required this.session, required this.onOpen});

  final SessionSummary session;
  final ValueChanged<SessionSummary> onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);
    final figures = [
      formatDistance(session.distanceMeters),
      formatDuration(session.duration),
      if (session.steps case final steps?) '$steps steps',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: palette.battery,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onOpen(session),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Text(
                  DateFormat.Hm().format(session.startedAt),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(session.title),
                      Text(figures, style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
                Icon(activityIcon(session.kind), size: 18),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
