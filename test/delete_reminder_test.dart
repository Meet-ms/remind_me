import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remind_me/models/condition.dart';
import 'package:remind_me/models/reminder.dart';
import 'package:remind_me/ui/home_page.dart';

Reminder _reminder({Delivery delivery = Delivery.notification}) => Reminder(
  id: 'r1',
  title: 'Water plants',
  conditions: const [BatteryCondition()],
  delivery: delivery,
);

Future<bool?> _open(WidgetTester tester, Reminder r, String buttonLabel) async {
  bool? result;
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async =>
              result = await confirmDeleteReminder(context, r),
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(buttonLabel));
  await tester.pumpAndSettle();
  return result;
}

void main() {
  testWidgets('confirming deletes', (tester) async {
    expect(await _open(tester, _reminder(), 'Delete'), isTrue);
  });

  testWidgets('cancelling keeps the reminder', (tester) async {
    expect(await _open(tester, _reminder(), 'Cancel'), isFalse);
  });

  testWidgets('dialog names the reminder and its kind', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => confirmDeleteReminder(
              context,
              _reminder(delivery: Delivery.alarm),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Delete alarm?'), findsOneWidget);
    expect(find.textContaining('Water plants'), findsOneWidget);
  });
}
