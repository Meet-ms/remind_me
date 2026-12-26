import 'package:flutter_test/flutter_test.dart';
import 'package:remind_me/engine/activity_keywords.dart';
import 'package:remind_me/models/activity.dart';

void main() {
  group('finds a workout in', () {
    for (final title in [
      'Go for a workout',
      'Work out',
      'Working out with Sam',
      'Gym',
      'Hit the GYM after work',
      'Exercise',
      'Go running',
      'Morning run',
      'Runs with the club',
      'Jog around the lake',
      'Marathon training',
      'Evening walk',
      'Hike up the hill',
      'Cycling',
      'Ride my bike to the park',
      'Swim 20 lengths',
      'Yoga class',
      'Spin class',
      'Cardio',
    ]) {
      test('"$title"', () => expect(activityFor(title), ActivityKind.workout));
    }
  });

  group('finds a drive in', () {
    for (final title in [
      'Drive to Pune',
      'Driving lesson',
      'Drives grandma home',
      'Road trip',
      'Roadtrip to Goa',
      "I'd drive if it's sunny",
    ]) {
      test('"$title"', () => expect(activityFor(title), ActivityKind.drive));
    }
  });

  group('finds nothing in', () {
    for (final title in [
      '',
      'Buy milk',
      'Back up the Google Drive folder',
      'Format the USB drive',
      'Replace the hard drives',
      'Check the drive belt',
      'Run errands',
      'Run the dishwasher',
      'Run payroll',
      'Run the tests',
      'Running late, call Sam',
      'Running out of milk',
      'Book a walk-in appointment',
      'Start the washing cycle',
      'Gymnastics tickets for the kids',
      'Rerun the report',
      'Workshop at 3',
    ]) {
      test('"$title"', () => expect(activityFor(title), isNull));
    }
  });

  test('the activity named first wins when both are there', () {
    expect(activityFor('Drive to the gym'), ActivityKind.drive);
    expect(activityFor('Gym, then drive home'), ActivityKind.workout);
  });

  test('an excluded phrase does not hide another keyword', () {
    expect(activityFor('Run errands, then gym'), ActivityKind.workout);
    expect(
      activityFor('Copy photos to the USB drive and drive to Mum'),
      ActivityKind.drive,
    );
  });
}
