import 'condition.dart';

/// What the app offers to track for some reminders, found from words in
/// their title.
enum ActivityKind {
  workout,
  drive;

  String get label => switch (this) {
    workout => 'Workout',
    drive => 'Drive',
  };
}

/// The place that goes with a reminder's activity: where the workout
/// happens, or where the drive goes.
class ActivityPlan {
  const ActivityPlan({required this.kind, required this.place});

  final ActivityKind kind;
  final LocationCondition place;

  /// The place's name, or a stand-in when it has none.
  String get placeName => place.label.isEmpty ? 'the place' : place.label;

  Map<String, dynamic> toJson() => {'kind': kind.name, 'place': place.toJson()};

  /// Null if [json] isn't a plan this version understands, so a damaged or
  /// newer entry doesn't lose the reminder it belongs to.
  static ActivityPlan? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = ActivityKind.values.asNameMap()[json['kind']];
    final place = json['place'];
    if (kind == null || place is! Map) return null;
    try {
      return ActivityPlan(
        kind: kind,
        place: LocationCondition.fromJson(Map<String, dynamic>.from(place)),
      );
    } catch (_) {
      return null;
    }
  }
}
