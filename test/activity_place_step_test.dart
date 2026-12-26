import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remind_me/models/activity.dart';
import 'package:remind_me/models/condition.dart';
import 'package:remind_me/models/reminder.dart';
import 'package:remind_me/ui/edit_reminder_page.dart';
import 'package:remind_me/ui/new_reminder_page.dart';
import 'package:remind_me/ui/theme/app_theme.dart';

Widget _app(Widget home) => MaterialApp(
  theme: appTheme(Brightness.light),
  home: MediaQuery(
    // Screens change without sliding, so the test needn't wait for it.
    data: const MediaQueryData(disableAnimations: true),
    child: home,
  ),
);

/// Types [title] on the first screen of a new reminder and goes on.
Future<void> _titleThenNext(WidgetTester tester, String title) async {
  await tester.pumpWidget(_app(const NewReminderPage()));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField), title);
  await tester.pump();
  await tester.tap(find.text('Next'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a workout title asks where the workout is, skippably', (
    tester,
  ) async {
    await _titleThenNext(tester, 'Go for a run');
    expect(find.text('Where are you going for your workout?'), findsOneWidget);
    expect(find.text('Choose a place'), findsOneWidget);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.text('Add a note'), findsOneWidget);
  });

  testWidgets('a drive title asks where it goes', (tester) async {
    await _titleThenNext(tester, 'Drive to the airport');
    expect(find.text('Where are you driving to?'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);
  });

  testWidgets('other titles go straight to the note', (tester) async {
    await _titleThenNext(tester, 'Buy milk');
    expect(find.text('Add a note'), findsOneWidget);
    expect(find.textContaining('Where are you'), findsNothing);
  });

  group('editing', () {
    const gym = LocationCondition(latitude: 1, longitude: 2, label: 'Gym');

    Future<Reminder?> open(WidgetTester tester, Reminder initial) async {
      Reminder? result;
      await tester.pumpWidget(
        _app(
          Builder(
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
      return result;
    }

    Reminder reminder(String title, {ActivityPlan? activity}) => Reminder(
      id: '1',
      title: title,
      conditions: const [BatteryCondition()],
      activity: activity,
    );

    testWidgets('shows and keeps the workout place', (tester) async {
      await open(
        tester,
        reminder(
          'Gym',
          activity: const ActivityPlan(kind: ActivityKind.workout, place: gym),
        ),
      );
      expect(find.text('Workout place (optional)'), findsOneWidget);
      expect(find.text('Gym'), findsWidgets);
    });

    testWidgets('a title with no activity has no place, and drops one', (
      tester,
    ) async {
      Reminder? saved;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async => saved = await Navigator.push<Reminder>(
                context,
                MaterialPageRoute(
                  builder: (_) => EditReminderPage(
                    initial: reminder(
                      'Gym',
                      activity: const ActivityPlan(
                        kind: ActivityKind.workout,
                        place: gym,
                      ),
                    ),
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Buy milk');
      await tester.pump();
      expect(find.text('Workout place (optional)'), findsNothing);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(saved?.title, 'Buy milk');
      expect(saved?.activity, isNull);
    });
  });
}
