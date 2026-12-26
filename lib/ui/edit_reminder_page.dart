import 'package:material_ui/material_ui.dart';

import '../models/condition.dart';
import '../models/reminder.dart';
import 'condition_editors.dart';
import 'reminder_fields.dart';
import 'widgets/app_scaffold.dart';

/// Edits an existing reminder on one page. Pops with the edited [Reminder].
///
/// New reminders are created step by step in `NewReminderPage`.
class EditReminderPage extends StatefulWidget {
  const EditReminderPage({super.key, required this.initial});

  final Reminder initial;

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

  @override
  void initState() {
    super.initState();
    final i = widget.initial;
    _title = TextEditingController(text: i.title);
    _note = TextEditingController(text: i.note);
    _conditions = [...i.conditions];
    _combinator = i.combinator;
    _repeat = i.repeat;
    _delivery = i.delivery;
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
    if (c != null) setState(() => _conditions = [..._conditions, c]);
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
        id: i.id,
        title: _title.text.trim(),
        note: _note.text.trim(),
        conditions: _conditions,
        combinator: _combinator,
        repeat: _repeat,
        delivery: _delivery,
        enabled: true,
        lastTriggeredAt: i.lastTriggeredAt,
        // Saving switches the reminder on; an edit of an active one doesn't
        // restart it.
        activeSince: i.enabled ? i.activeSince : DateTime.now(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final kind = _delivery == Delivery.alarm ? 'alarm' : 'reminder';
    return AppScaffold(
      title: 'Edit $kind',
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
            TriggerList(
              conditions: _conditions,
              combinator: _combinator,
              onChanged: (list) => setState(() => _conditions = list),
              onCombinatorChanged: (c) => setState(() => _combinator = c),
            ),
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
              subtitle: Text(repeatHint(_repeat)),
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
            Text(deliveryHint(_delivery), style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}
