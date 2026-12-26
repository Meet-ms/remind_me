import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remind_me/models/condition.dart';
import 'package:remind_me/models/reminder.dart';
import 'package:remind_me/models/trigger_record.dart';
import 'package:remind_me/ui/home_view.dart';
import 'package:remind_me/ui/pull_down_panel.dart';
import 'package:remind_me/ui/reminder_card.dart';
import 'package:remind_me/ui/theme/app_theme.dart';
import 'package:remind_me/ui/widgets/circle_button.dart';
import 'package:remind_me/ui/widgets/spark_border.dart';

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
  List<Reminder>? reminders,
  List<TriggerRecord> history = const [],
  DateTime? historyStartedAt,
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
        reminders: reminders ?? _reminders,
        history: history,
        historyStartedAt: historyStartedAt,
        loaded: true,
        clock: () => now ?? _now,
        onCreate: created.add,
        onOpen: (_) {},
        onOpenSession: (_) {},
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

  testWidgets('lists active reminders first, then by latest went off', (
    tester,
  ) async {
    Reminder r(String title, {bool enabled = true, DateTime? went}) => Reminder(
      id: title,
      title: title,
      conditions: const [BatteryCondition()],
      enabled: enabled,
      lastTriggeredAt: went,
    );
    await _pump(
      tester,
      size: const Size(400, 1600),
      reminders: [
        r('Old', enabled: false, went: DateTime(2026, 12, 15)),
        r('Off', enabled: false),
        r('Quiet'),
        r('Recent'),
      ],
      history: [
        TriggerRecord(
          id: 'Recent',
          title: 'Recent',
          delivery: Delivery.notification,
          at: DateTime(2026, 12, 16, 8),
        ),
      ],
    );
    final tops = [
      for (final title in ['Recent', 'Quiet', 'Old', 'Off'])
        tester.getTopLeft(_card(title)).dy,
    ];
    expect([...tops]..sort(), tops);
  });

  testWidgets('the week lists active and missed reminders', (tester) async {
    await _pump(
      tester,
      reminders: [
        ..._reminders,
        Reminder(
          id: '3',
          title: 'Stand-up',
          conditions: const [
            TimeCondition(startMinutes: 9 * 60, endMinutes: 10 * 60),
          ],
        ),
      ],
      historyStartedAt: DateTime(2026, 12, 1),
    );
    await tester.drag(
      find.byKey(PullDownPanel.handleKey),
      const Offset(0, 500),
    );
    await tester.pumpAndSettle();

    // Today: Gym can go off any time; Stand-up's time is over. Gym is listed
    // under today only, not on the days after.
    expect(find.text('Any time').hitTestable(), findsOneWidget);
    expect(find.text('Battery at or below 20%'), findsOneWidget);
    expect(find.text("Didn't go off").hitTestable(), findsWidgets);
    expect(
      find.text(
        'Location, Wi-Fi and battery triggers have no date, so they '
        'appear here only after they go off.',
      ),
      findsNothing,
    );
  });

  testWidgets('the create buttons stand raised on a darker tray', (
    tester,
  ) async {
    await _pump(tester);
    final tray = tester.widget<Container>(find.byKey(createBarKey));
    expect((tray.decoration! as ShapeDecoration).color, AppPalette.light.tray);

    final create = find.ancestor(
      of: find.text('Create'),
      matching: find.byType(TextButton),
    );
    final style = tester.widget<TextButton>(create).style!;
    expect(style.elevation!.resolve({}), raisedElevation);
    expect(style.shadowColor!.resolve({}), AppPalette.light.shadow);

    // Only the spark marks its edge, which is the visible pill, while the
    // touch area stays full height.
    final spark = find.descendant(
      of: create,
      matching: find.byType(SparkBorder),
    );
    expect(tester.widget<SparkBorder>(spark).color, isNull);
    expect(tester.getSize(spark).height, 40);
    expect(tester.getSize(create).height, 48);
    expect(tester.getSize(spark).width, tester.getSize(create).width);

    final shortcuts = tester.widgetList<CircleButton>(
      find.descendant(
        of: find.byKey(createBarKey),
        matching: find.byType(CircleButton),
      ),
    );
    expect(shortcuts, hasLength(ConditionType.values.length));
    expect(
      shortcuts.map((b) => b.shadow),
      everyElement(AppPalette.light.shadow),
    );
    // The header's buttons stay flat.
    expect(
      tester
          .widget<CircleButton>(
            find.widgetWithIcon(CircleButton, Icons.settings_outlined),
          )
          .shadow,
      isNull,
    );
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
    expect(find.text('Fri, Dec 18').hitTestable(), findsOneWidget);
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
