import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remind_me/models/condition.dart';
import 'package:remind_me/models/reminder.dart';
import 'package:remind_me/ui/home_view.dart';
import 'package:remind_me/ui/pull_down_panel.dart';
import 'package:remind_me/ui/reminder_card.dart';
import 'package:remind_me/ui/theme/app_theme.dart';

/// A Wednesday.
final _now = DateTime(2026, 12, 16, 12);

final _reminders = [
  Reminder(
    id: '1',
    title: 'Pay rent',
    conditions: const [TimeCondition(startMinutes: 18 * 60)],
  ),
  Reminder(
    id: '2',
    title: 'Gym',
    delivery: Delivery.alarm,
    conditions: const [BatteryCondition()],
  ),
];

/// The title on a card, not in the week behind.
Finder _card(String title) =>
    find.descendant(of: find.byType(ReminderCard), matching: find.text(title));

Future<List<NewItem>> _pump(
  WidgetTester tester, {
  Size size = const Size(400, 800),
  double textScale = 1,
  DateTime? now,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final created = <NewItem>[];
  await tester.pumpWidget(
    MaterialApp(
      theme: appTheme(Brightness.light),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: HomeView(
        reminders: _reminders,
        history: const [],
        loaded: true,
        clock: () => now ?? _now,
        onCreate: created.add,
        onOpen: (_) {},
        onToggle: (_, _) {},
        onDelete: (_) {},
        onSettings: () {},
        onLog: () {},
      ),
    ),
  );
  return created;
}

void main() {
  testWidgets('each tab lists its own kind', (tester) async {
    await _pump(tester);
    expect(_card('Pay rent'), findsOneWidget);
    expect(_card('Gym'), findsNothing);
    expect(find.text('1 Active'), findsOneWidget);

    await tester.tap(find.text('Alarms'));
    await tester.pumpAndSettle();
    expect(_card('Gym'), findsOneWidget);
    expect(_card('Pay rent'), findsNothing);
  });

  testWidgets('create buttons pass the trigger and the tab', (tester) async {
    final created = await _pump(tester);
    await tester.tap(find.byTooltip('New with Location'));
    await tester.tap(find.text('Alarms'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create'));
    expect(created, [
      (
        delivery: Delivery.notification,
        trigger: ConditionType.location,
        date: null,
      ),
      (delivery: Delivery.alarm, trigger: null, date: null),
    ]);
  });

  testWidgets('pulling the panel down shows the week', (tester) async {
    final created = await _pump(tester);
    expect(find.textContaining('Today ·').hitTestable(), findsNothing);
    final upAt = tester.getTopLeft(find.text('Reminders')).dy;

    await tester.drag(
      find.byKey(PullDownPanel.handleKey),
      const Offset(0, 500),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Today ·').hitTestable(), findsOneWidget);
    expect(tester.getTopLeft(find.text('Reminders')).dy, greaterThan(upAt));

    await tester.tap(find.byTooltip('Add for Thu, Dec 17'));
    expect(created.single.date, DateTime(2026, 12, 17));
    expect(find.byTooltip('Add for Tue, Dec 15'), findsNothing);

    await tester.tap(find.byKey(PullDownPanel.handleKey));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Reminders')).dy, upAt);
  });

  testWidgets('tapping a day pulls the panel down', (tester) async {
    await _pump(tester);
    await tester.tap(find.byKey(ValueKey(DateTime(2026, 12, 18))));
    await tester.pumpAndSettle();
    expect(find.textContaining('Today ·').hitTestable(), findsOneWidget);
  });

  testWidgets('pulling down late in the week opens at today', (tester) async {
    await _pump(
      tester,
      size: const Size(320, 640),
      now: DateTime(2026, 12, 19),
    );
    final today = find.textContaining('Today ·').hitTestable();

    await tester.drag(
      find.byKey(PullDownPanel.handleKey),
      const Offset(0, 500),
    );
    await tester.pumpAndSettle();
    expect(today, findsOneWidget);

    // And again after looking at another week.
    await tester.tap(find.byTooltip('Next week'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Today'));
    await tester.pumpAndSettle();
    expect(today, findsOneWidget);
  });

  testWidgets('swiping changes week and Today returns', (tester) async {
    await _pump(tester);
    expect(find.text('Dec 14 – Dec 20'), findsOneWidget);

    await tester.fling(
      find.text('Dec 14 – Dec 20'),
      const Offset(-200, 0),
      1000,
    );
    await tester.pumpAndSettle();
    expect(find.text('Dec 21 – Dec 27'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Today'));
    await tester.pump();
    expect(find.text('Dec 14 – Dec 20'), findsOneWidget);

    await tester.tap(find.byTooltip('Previous week'));
    await tester.pump();
    expect(find.text('Dec 7 – Dec 13'), findsOneWidget);
  });

  testWidgets('fits a small screen with large text', (tester) async {
    await _pump(tester, size: const Size(320, 640), textScale: 2);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Next week'));
    await tester.drag(
      find.byKey(PullDownPanel.handleKey),
      const Offset(0, 500),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
