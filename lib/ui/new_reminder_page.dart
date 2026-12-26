import 'package:material_ui/material_ui.dart';

import '../engine/activity_keywords.dart';
import '../models/activity.dart';
import '../models/condition.dart';
import '../models/reminder.dart';
import 'condition_editors.dart';
import 'reminder_fields.dart';
import 'theme/app_theme.dart';
import 'widgets/app_scaffold.dart';

/// The screens of [NewReminderPage], in order. [place] is only shown when
/// the title mentions a workout or a drive. Only [place] and [note] can be
/// skipped.
enum _Step { title, place, note, triggers, repeat, delivery }

/// Creates a reminder one field per screen. Pops with the new [Reminder].
///
/// Existing reminders are edited on one page in `EditReminderPage`.
class NewReminderPage extends StatefulWidget {
  const NewReminderPage({
    super.key,
    this.startWith,
    this.delivery = Delivery.notification,
    this.date,
  });

  /// The trigger whose editor opens straight away, before the first screen.
  final ConditionType? startWith;

  /// The preselected way of reminding.
  final Delivery delivery;

  /// Opens a time trigger filled in with this day, before the first screen.
  final DateTime? date;

  @override
  State<NewReminderPage> createState() => _NewReminderPageState();
}

class _NewReminderPageState extends State<NewReminderPage> {
  static const _turn = Duration(milliseconds: 300);

  final _pages = PageController();
  final _title = TextEditingController();
  final _note = TextEditingController();
  final _titleFocus = FocusNode();
  final _noteFocus = FocusNode();
  var _conditions = <Condition>[];
  var _combinator = Combinator.all;
  var _repeat = true;
  late var _delivery = widget.delivery;
  var _step = _Step.title;
  LocationCondition? _place;

  /// The workout or drive the title is about, if any.
  ActivityKind? get _activity => activityFor(_title.text);

  /// The screens shown, in order.
  List<_Step> get _steps => [
    for (final s in _Step.values)
      if (s != _Step.place || _activity != null) s,
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _begin());
  }

  @override
  void dispose() {
    _pages.dispose();
    _title.dispose();
    _note.dispose();
    _titleFocus.dispose();
    _noteFocus.dispose();
    super.dispose();
  }

  /// Opens the shortcut's trigger editor, if there is one, then lets the
  /// user type the title.
  Future<void> _begin() async {
    final date = widget.date;
    final first = date != null ? ConditionType.time : widget.startWith;
    if (first != null) {
      TimeCondition? prefill;
      if (date != null) {
        final now = DateTime.now();
        prefill = TimeCondition(
          startMinutes: DateUtils.isSameDay(date, now)
              ? now.hour * 60 + now.minute
              : 9 * 60,
          date: date,
        );
      }
      await _addCondition(first, initial: prefill);
    }
    if (mounted && _step == _Step.title) _titleFocus.requestFocus();
  }

  Future<void> _addCondition(ConditionType type, {Condition? initial}) async {
    final c = await showConditionEditor(context, type, initial: initial);
    if (c != null && mounted) setState(() => _conditions = [..._conditions, c]);
  }

  bool get _canContinue => switch (_step) {
    _Step.title => _title.text.trim().isNotEmpty,
    _Step.triggers => _conditions.isNotEmpty,
    _Step.place || _Step.note || _Step.repeat || _Step.delivery => true,
  };

  bool get _isLast => _step == _steps.last;

  bool get _canSkip => _step == _Step.place || _step == _Step.note;

  Future<void> _goTo(_Step step) async {
    setState(() => _step = step);
    FocusManager.instance.primaryFocus?.unfocus();
    final page = _steps.indexOf(step);
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(page);
    } else {
      await _pages.animateToPage(
        page,
        duration: _turn,
        curve: Curves.easeOutCubic,
      );
    }
    // The field is only built once its screen slides in.
    if (!mounted || _step != step) return;
    switch (step) {
      case _Step.title:
        _titleFocus.requestFocus();
      case _Step.note:
        _noteFocus.requestFocus();
      case _Step.place || _Step.triggers || _Step.repeat || _Step.delivery:
        break;
    }
  }

  void _next() {
    final steps = _steps;
    final i = steps.indexOf(_step);
    if (_canContinue && i < steps.length - 1) _goTo(steps[i + 1]);
  }

  void _back() {
    final steps = _steps;
    final i = steps.indexOf(_step);
    if (i > 0) _goTo(steps[i - 1]);
  }

  void _skip() {
    switch (_step) {
      case _Step.place:
        setState(() => _place = null);
      case _Step.note:
        _note.clear();
      case _Step.title || _Step.triggers || _Step.repeat || _Step.delivery:
        return;
    }
    _next();
  }

  void _save() {
    // The steps can't be passed without these, but check before saving.
    if (_title.text.trim().isEmpty) {
      _goTo(_Step.title);
      return;
    }
    if (_conditions.isEmpty) {
      _goTo(_Step.triggers);
      return;
    }
    final now = DateTime.now();
    final kind = _activity;
    final place = _place;
    Navigator.pop(
      context,
      Reminder(
        id: now.microsecondsSinceEpoch.toString(),
        title: _title.text.trim(),
        note: _note.text.trim(),
        conditions: _conditions,
        combinator: _combinator,
        repeat: _repeat,
        delivery: _delivery,
        enabled: true,
        activeSince: now,
        // A place chosen before the title changed no longer applies.
        activity: kind != null && place != null
            ? ActivityPlan(kind: kind, place: place)
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final kind = _delivery == Delivery.alarm ? 'alarm' : 'reminder';
    final steps = _steps;
    // The Scaffold hides the keyboard from the screens' own MediaQuery.
    final compact = MediaQuery.viewInsetsOf(context).bottom > 0;
    return PopScope(
      // Back goes to the previous screen before it leaves.
      canPop: _step == _Step.title,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: AppScaffold(
        title: 'New $kind',
        actions: [
          if (_canSkip) TextButton(onPressed: _skip, child: const Text('Skip')),
          if (_isLast)
            FilledButton(onPressed: _save, child: const Text('Save')),
        ],
        body: Column(
          children: [
            _StepProgress(step: steps.indexOf(_step), count: steps.length),
            Expanded(
              child: PageView(
                controller: _pages,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  for (final s in steps) _screen(context, s, compact: compact),
                ],
              ),
            ),
            if (!_isLast)
              _NextBar(
                compact: compact,
                onPressed: _canContinue ? _next : null,
              ),
          ],
        ),
      ),
    );
  }

  Widget _screen(BuildContext context, _Step step, {required bool compact}) {
    final theme = Theme.of(context);
    final isAlarm = _delivery == Delivery.alarm;
    final palette = AppPalette.of(context);
    return switch (step) {
      _Step.title => _StepBody(
        compact: compact,
        heading: 'Remind me to…',
        hint: 'This is what you’ll see when it goes off.',
        children: [
          TextField(
            controller: _title,
            focusNode: _titleFocus,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            style: theme.textTheme.titleLarge,
            decoration: const InputDecoration(hintText: 'Water the plants'),
            onChanged: (_) => setState(() {}),
            onEditingComplete: _next,
          ),
        ],
      ),
      _Step.place => _StepBody(
        compact: compact,
        heading: activityPlaceQuestion(_activity ?? ActivityKind.workout),
        hint: activityPlaceHint(_activity ?? ActivityKind.workout),
        children: [
          ActivityPlaceField(
            kind: _activity ?? ActivityKind.workout,
            place: _place,
            onChanged: (p) => setState(() => _place = p),
          ),
        ],
      ),
      _Step.note => _StepBody(
        compact: compact,
        heading: 'Add a note',
        hint: 'Extra details to show with it, such as a list or an address.',
        children: [
          TextField(
            controller: _note,
            focusNode: _noteFocus,
            textCapitalization: TextCapitalization.sentences,
            keyboardType: TextInputType.multiline,
            minLines: 3,
            maxLines: 8,
            style: theme.textTheme.bodyLarge,
            decoration: const InputDecoration(hintText: 'Note'),
          ),
        ],
      ),
      _Step.triggers => _StepBody(
        compact: compact,
        heading: isAlarm
            ? 'When should it ring?'
            : 'When should it remind you?',
        hint: 'Add one or more triggers. Tap one to change it.',
        children: [
          if (_conditions.isNotEmpty) ...[
            TriggerList(
              conditions: _conditions,
              combinator: _combinator,
              onChanged: (list) => setState(() => _conditions = list),
              onCombinatorChanged: (c) => setState(() => _combinator = c),
            ),
            const SizedBox(height: 24),
            Text(
              'Add another',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
          ],
          _AddTriggerGrid(onAdd: _addCondition),
        ],
      ),
      _Step.repeat => _StepBody(
        compact: compact,
        heading: 'Should it repeat?',
        children: [
          _ChoiceTile(
            icon: Icons.repeat,
            color: palette.battery,
            title: 'Every time',
            subtitle: repeatHint(true),
            selected: _repeat,
            onTap: () => setState(() => _repeat = true),
          ),
          const SizedBox(height: 12),
          _ChoiceTile(
            icon: Icons.looks_one_outlined,
            color: palette.location,
            title: 'Just once',
            subtitle: repeatHint(false),
            selected: !_repeat,
            onTap: () => setState(() => _repeat = false),
          ),
        ],
      ),
      _Step.delivery => _StepBody(
        compact: compact,
        heading: 'How should it remind you?',
        children: [
          _ChoiceTile(
            icon: Icons.notifications_outlined,
            color: palette.time,
            title: 'Notification',
            subtitle: deliveryHint(Delivery.notification),
            selected: _delivery == Delivery.notification,
            onTap: () => setState(() => _delivery = Delivery.notification),
          ),
          const SizedBox(height: 12),
          _ChoiceTile(
            icon: Icons.alarm,
            color: palette.wifi,
            title: 'Alarm',
            subtitle: deliveryHint(Delivery.alarm),
            selected: _delivery == Delivery.alarm,
            onTap: () => setState(() => _delivery = Delivery.alarm),
          ),
        ],
      ),
    };
  }
}

/// How far through the screens the user is.
class _StepProgress extends StatelessWidget {
  const _StepProgress({required this.step, required this.count});

  final int step;
  final int count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Step ${step + 1} of $count',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
        child: Row(
          spacing: 6,
          children: [
            for (var i = 0; i < count; i++)
              Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  height: 4,
                  decoration: ShapeDecoration(
                    color: i <= step
                        ? scheme.primary
                        : scheme.onSurface.withValues(alpha: 0.12),
                    shape: const StadiumBorder(),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One screen: a big question, an optional hint and the field below.
class _StepBody extends StatelessWidget {
  const _StepBody({
    required this.heading,
    this.hint,
    required this.compact,
    required this.children,
  });

  final String heading;
  final String? hint;

  /// Whether the keyboard is open, leaving little room.
  final bool compact;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: EdgeInsets.fromLTRB(24, compact ? 12 : 32, 24, 24),
      children: [
        Text(
          heading,
          style: theme.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        if (hint case final hint?) ...[
          const SizedBox(height: 8),
          Text(
            hint,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        SizedBox(height: compact ? 16 : 28),
        ...children,
      ],
    );
  }
}

class _NextBar extends StatelessWidget {
  const _NextBar({required this.compact, required this.onPressed});

  /// Whether the keyboard is open, leaving little room.
  final bool compact;

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      minimum: EdgeInsets.fromLTRB(24, 8, 24, compact ? 8 : 16),
      child: FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
        onPressed: onPressed,
        child: const Text('Next'),
      ),
    );
  }
}

/// A tile per kind of trigger, two to a row, in the trigger's colour.
class _AddTriggerGrid extends StatelessWidget {
  const _AddTriggerGrid({required this.onAdd});

  final ValueChanged<ConditionType> onAdd;

  @override
  Widget build(BuildContext context) {
    const types = ConditionType.values;
    return Column(
      spacing: 12,
      children: [
        for (var i = 0; i < types.length; i += 2)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                for (final t in types.skip(i).take(2))
                  Expanded(
                    child: _AddTriggerTile(type: t, onTap: () => onAdd(t)),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _AddTriggerTile extends StatelessWidget {
  const _AddTriggerTile({required this.type, required this.onTap});

  final ConditionType type;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: Material(
          color: AppPalette.of(context).forTrigger(type),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: ShapeDecoration(
                          color: theme.colorScheme.surface,
                          shape: const CircleBorder(),
                        ),
                        child: Icon(iconFor(type), size: 20),
                      ),
                      const Spacer(),
                      const Icon(Icons.add, semanticLabel: 'Add'),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    labelFor(type),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One answer of a choice between a few, outlined in ink when picked.
class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        inMutuallyExclusiveGroup: true,
        child: Material(
          color: scheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(
              color: selected ? scheme.primary : scheme.outlineVariant,
              width: selected ? 2 : 1.5,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                spacing: 16,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: ShapeDecoration(
                      color: color,
                      shape: const CircleBorder(),
                    ),
                    child: Icon(icon),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        Text(
                          title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(subtitle, style: theme.textTheme.bodyMedium),
                      ],
                    ),
                  ),
                  Icon(
                    selected ? Icons.check_circle : Icons.circle_outlined,
                    color: selected ? scheme.primary : scheme.outline,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
