import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

import '../models/condition.dart';
import '../models/reminder.dart';
import 'condition_editors.dart';
import 'widgets/app_scaffold.dart';

/// Create or edit a reminder. Pops with the resulting [Reminder].
class EditReminderPage extends StatefulWidget {
  const EditReminderPage({
    super.key,
    this.initial,
    this.startWith,
    this.delivery,
    this.date,
  });

  final Reminder? initial;

  /// For a new item: the trigger whose editor opens straight away.
  final ConditionType? startWith;

  /// For a new item: the preselected way of reminding.
  final Delivery? delivery;

  /// For a new item: opens a time trigger filled in with this day.
  final DateTime? date;

  @override
  State<EditReminderPage> createState() => _EditReminderPageState();
}

class _EditReminderPageState extends State<EditReminderPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _title;
  late final TextEditingController _note;
  late List<Condition> _conditions;
  late Combinator _combinator;
  late bool _repeat;
  late Delivery _delivery;

  bool get _isIos => defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    final i = widget.initial;
    _title = TextEditingController(text: i?.title ?? '');
    _note = TextEditingController(text: i?.note ?? '');
    _conditions = [...?i?.conditions];
    _combinator = i?.combinator ?? Combinator.all;
    _repeat = i?.repeat ?? true;
    _delivery = i?.delivery ?? widget.delivery ?? Delivery.notification;
    final first = widget.date != null ? ConditionType.time : widget.startWith;
    if (i == null && first != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startWith(first));
    }
  }

  Future<void> _startWith(ConditionType type) async {
    if (!mounted) return;
    final date = widget.date;
    TimeCondition? prefill;
    if (date != null) {
      final now = DateTime.now();
      final isToday = DateUtils.isSameDay(date, now);
      prefill = TimeCondition(
        startMinutes: isToday ? now.hour * 60 + now.minute : 9 * 60,
        date: date,
      );
    }
    final c = await showConditionEditor(context, type, initial: prefill);
    if (c != null && mounted) setState(() => _conditions.add(c));
  }

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _addCondition() async {
    final type = await showModalBottomSheet<ConditionType>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final t in ConditionType.values)
              ListTile(
                leading: Icon(iconFor(t)),
                title: Text(labelFor(t)),
                onTap: () => Navigator.pop(ctx, t),
              ),
          ],
        ),
      ),
    );
    if (type == null || !mounted) return;
    final c = await showConditionEditor(context, type);
    if (c != null) setState(() => _conditions.add(c));
  }

  Future<void> _editCondition(int index) async {
    final old = _conditions[index];
    final c = await showConditionEditor(context, old.type, initial: old);
    if (c != null) setState(() => _conditions[index] = c);
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    if (_conditions.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add at least one trigger.')),
      );
      return;
    }
    final i = widget.initial;
    Navigator.pop(
      context,
      Reminder(
        id: i?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
        title: _title.text.trim(),
        note: _note.text.trim(),
        conditions: _conditions,
        combinator: _combinator,
        repeat: _repeat,
        delivery: _delivery,
        enabled: true,
        lastTriggeredAt: i?.lastTriggeredAt,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final kind = _delivery == Delivery.alarm ? 'alarm' : 'reminder';
    return AppScaffold(
      title: widget.initial == null ? 'New $kind' : 'Edit $kind',
      actions: [TextButton(onPressed: _save, child: const Text('Save'))],
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _title,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Remind me to…'),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Enter a title' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _note,
              decoration: const InputDecoration(labelText: 'Note (optional)'),
              maxLines: 2,
            ),
            const SizedBox(height: 24),
            Text('Triggers', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            if (_conditions.length > 1) ...[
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
                selected: {_combinator},
                onSelectionChanged: (s) =>
                    setState(() => _combinator = s.first),
              ),
              const SizedBox(height: 8),
            ],
            for (var i = 0; i < _conditions.length; i++) ...[
              if (i > 0)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      _combinator == Combinator.all ? 'AND' : 'OR',
                      style: theme.textTheme.labelSmall,
                    ),
                  ),
                ),
              Card(
                child: ListTile(
                  leading: Icon(iconFor(_conditions[i].type)),
                  title: Text(_conditions[i].describe()),
                  onTap: () => _editCondition(i),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => setState(() => _conditions.removeAt(i)),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _addCondition,
              icon: const Icon(Icons.add),
              label: const Text('Add trigger'),
            ),
            const SizedBox(height: 16),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Repeat'),
              subtitle: Text(
                _repeat
                    ? 'Fires every time the triggers become true'
                    : 'Fires once, then switches off',
              ),
              value: _repeat,
              onChanged: (v) => setState(() => _repeat = v),
            ),
            const Divider(height: 32),
            Text('How to remind you', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            SegmentedButton<Delivery>(
              segments: const [
                ButtonSegment(
                  value: Delivery.notification,
                  icon: Icon(Icons.notifications_outlined),
                  label: Text('Notification'),
                ),
                ButtonSegment(
                  value: Delivery.alarm,
                  icon: Icon(Icons.alarm),
                  label: Text('Alarm'),
                ),
              ],
              selected: {_delivery},
              onSelectionChanged: (s) => setState(() => _delivery = s.first),
            ),
            const SizedBox(height: 4),
            Text(
              _delivery == Delivery.alarm && _isIos
                  ? 'Shown as a normal notification, because iOS may not let '
                        'an alarm ring while the app is closed.'
                  : _delivery == Delivery.alarm
                  ? 'Rings loudly over the lock screen until you tap Done or Snooze.'
                  : 'A normal notification with Snooze and Done buttons.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
