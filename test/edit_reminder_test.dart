import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remind_me/models/condition.dart';
import 'package:remind_me/models/reminder.dart';
import 'package:remind_me/ui/edit_reminder_page.dart';
import 'package:remind_me/ui/theme/app_theme.dart';

/// Opens the editor on [initial], saves it unchanged and returns the result.
Future<Reminder?> _saveUnchanged(WidgetTester tester, Reminder initial) async {
  Reminder? result;
  await tester.pumpWidget(
    MaterialApp(
      theme: appTheme(Brightness.light),
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => result = await Navigator.push<Reminder>(
            context,
            MaterialPageRoute(
              builder: (_) => EditReminderPage(initial: initial),
            ),
          ),
          child: const Text('Open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Save'));
  await tester.pumpAndSettle();
  return result;
}

void main() {
  final earlier = DateTime(2026, 12, 1);
  Reminder reminder({required bool enabled, DateTime? activeSince}) => Reminder(
    id: '1',
    title: 'Charge phone',
    conditions: const [BatteryCondition()],
    enabled: enabled,
    activeSince: activeSince,
  );

  testWidgets('saving a reminder that is off switches it on from now', (
    tester,
  ) async {
    final before = DateTime.now();
    final saved = await _saveUnchanged(
      tester,
      reminder(enabled: false, activeSince: earlier),
    );
    expect(saved!.enabled, isTrue);
    expect(saved.activeSince!.isBefore(before), isFalse);
  });

  testWidgets('editing an active reminder keeps when it became active', (
    tester,
  ) async {
    final kept = await _saveUnchanged(
      tester,
      reminder(enabled: true, activeSince: earlier),
    );
    expect(kept!.activeSince, earlier);

    final unknown = await _saveUnchanged(tester, reminder(enabled: true));
    expect(unknown!.activeSince, isNull);
  });
}
