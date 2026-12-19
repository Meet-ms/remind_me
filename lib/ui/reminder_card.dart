import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/time_schedule.dart';
import '../models/condition.dart';
import '../models/reminder.dart';
import 'condition_editors.dart';
import 'theme/app_theme.dart';

/// Asks before a reminder is deleted; true if the user confirms.
Future<bool> confirmDeleteReminder(BuildContext context, Reminder r) async {
  final kind = r.delivery == Delivery.alarm ? 'alarm' : 'reminder';
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Delete $kind?'),
      content: Text('"${r.title}" will be removed and will no longer trigger.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// A pastel folder card, coloured by the first trigger.
class ReminderCard extends StatelessWidget {
  const ReminderCard({
    super.key,
    required this.reminder,
    required this.now,
    required this.onTap,
    required this.onToggle,
    required this.onDelete,
  });

  final Reminder reminder;
  final DateTime now;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;
  final VoidCallback onDelete;

  /// The next time a time trigger comes up, if there is one.
  DateTime? get _nextTime {
    final times = reminder.conditions.whereType<TimeCondition>().toList();
    if (!reminder.enabled || times.isEmpty) return null;
    return upcomingStarts(
      reminder.copyWith(conditions: times),
      now,
    ).firstOrNull;
  }

  @override
  Widget build(BuildContext context) {
    final r = reminder;
    final theme = Theme.of(context);
    final first = r.conditions.firstOrNull?.type;
    final color = AppPalette.of(context).forTrigger(first);
    final joiner = r.combinator == Combinator.all ? 'AND' : 'OR';
    final small = theme.textTheme.bodySmall;
    final next = _nextTime;
    const corner = Radius.circular(28);

    return Dismissible(
      key: ValueKey(r.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        margin: const EdgeInsets.only(top: 26, bottom: 4),
        decoration: BoxDecoration(
          color: theme.colorScheme.errorContainer,
          borderRadius: BorderRadius.circular(28),
        ),
        child: Icon(Icons.delete, color: theme.colorScheme.onErrorContainer),
      ),
      onDismissed: (_) => onDelete(),
      confirmDismiss: (_) => confirmDeleteReminder(context, r),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The folder's tab, showing the triggers in use.
            Container(
              height: 26,
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
              decoration: BoxDecoration(
                color: color,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(18),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  for (final type in {for (final c in r.conditions) c.type})
                    Icon(iconFor(type), size: 16),
                ],
              ),
            ),
            Material(
              color: color,
              borderRadius: const BorderRadius.only(
                topRight: corner,
                bottomLeft: corner,
                bottomRight: corner,
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: MediaQuery.textScalerOf(context).scale(52),
                        child: next == null
                            ? Icon(
                                iconFor(first ?? ConditionType.time),
                                size: 32,
                              )
                            : _NextTime(next: next, now: now),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 4,
                          children: [
                            Text(
                              r.title,
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w700,
                                decoration: r.enabled
                                    ? null
                                    : TextDecoration.lineThrough,
                              ),
                            ),
                            if (r.note.isNotEmpty) Text(r.note),
                            for (var i = 0; i < r.conditions.length; i++)
                              Text(
                                i < r.conditions.length - 1
                                    ? '${r.conditions[i].describe()}  $joiner'
                                    : r.conditions[i].describe(),
                                style: small,
                              ),
                            if (r.lastTriggeredAt != null)
                              Text(
                                'Last triggered ${DateFormat.MMMd().add_jm().format(r.lastTriggeredAt!)}',
                                style: small,
                              ),
                            if (!r.repeat) Text('One-time', style: small),
                          ],
                        ),
                      ),
                      Column(
                        children: [
                          Switch(value: r.enabled, onChanged: onToggle),
                          IconButton(
                            tooltip: 'Delete',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () async {
                              if (await confirmDeleteReminder(context, r)) {
                                onDelete();
                              }
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NextTime extends StatelessWidget {
  const _NextTime({required this.next, required this.now});

  final DateTime next;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final day = DateUtils.isSameDay(next, now)
        ? 'Today'
        : next.difference(now).inDays < 6
        ? DateFormat.E().format(next)
        : DateFormat.MMMd().format(next);
    return Column(
      children: [
        FittedBox(
          child: Text(
            DateFormat.Hm().format(next),
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        FittedBox(child: Text(day, style: theme.textTheme.bodySmall)),
      ],
    );
  }
}
