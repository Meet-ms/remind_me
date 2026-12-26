import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

import '../models/condition.dart';
import '../models/reminder.dart';
import 'condition_editors.dart';

/// What [repeat] means for a reminder, for the editors.
String repeatHint(bool repeat) => repeat
    ? 'Fires every time the triggers become true'
    : 'Fires once, then switches off';

/// What [delivery] does on this platform, for the editors.
String deliveryHint(Delivery delivery) => switch (delivery) {
  Delivery.alarm when defaultTargetPlatform == TargetPlatform.iOS =>
    'Shown as a normal notification, because iOS may not let an alarm ring '
        'while the app is closed.',
  Delivery.alarm =>
    'Rings loudly over the lock screen until you tap Done or Snooze.',
  Delivery.notification =>
    'A normal notification with Snooze and Done buttons.',
};

/// A reminder's triggers, one card each, with the choice of how they combine
/// once there are several. Tapping a card edits that trigger.
class TriggerList extends StatelessWidget {
  const TriggerList({
    super.key,
    required this.conditions,
    required this.combinator,
    required this.onChanged,
    required this.onCombinatorChanged,
  });

  final List<Condition> conditions;
  final Combinator combinator;

  /// Called with the whole list after a trigger is edited or removed.
  final ValueChanged<List<Condition>> onChanged;
  final ValueChanged<Combinator> onCombinatorChanged;

  Future<void> _edit(BuildContext context, int index) async {
    final old = conditions[index];
    final c = await showConditionEditor(context, old.type, initial: old);
    if (c != null) onChanged([...conditions]..[index] = c);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (conditions.length > 1) ...[
          SegmentedButton<Combinator>(
            segments: const [
              ButtonSegment(
                value: Combinator.all,
                label: Text('All must match'),
              ),
              ButtonSegment(
                value: Combinator.any,
                label: Text('Any can match'),
              ),
            ],
            selected: {combinator},
            onSelectionChanged: (s) => onCombinatorChanged(s.first),
          ),
          const SizedBox(height: 8),
        ],
        for (var i = 0; i < conditions.length; i++) ...[
          if (i > 0)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(
                  combinator == Combinator.all ? 'AND' : 'OR',
                  style: theme.textTheme.labelSmall,
                ),
              ),
            ),
          Card(
            child: ListTile(
              leading: Icon(iconFor(conditions[i].type)),
              title: Text(conditions[i].describe()),
              onTap: () => _edit(context, i),
              trailing: IconButton(
                tooltip: 'Remove trigger',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => onChanged([...conditions]..removeAt(i)),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
