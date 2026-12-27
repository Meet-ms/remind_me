import 'dart:convert';

import 'activity.dart';
import 'condition.dart';

/// How multiple conditions are combined into one trigger.
enum Combinator { all, any }

/// How a fired reminder is presented.
enum Delivery { notification, alarm }

class Reminder {
  Reminder({
    required this.id,
    required this.title,
    this.note = '',
    required this.conditions,
    this.combinator = Combinator.all,
    this.repeat = true,
    this.delivery = Delivery.notification,
    this.enabled = true,
    this.lastState,
    this.lastTriggeredAt,
    this.activeSince,
    this.activity,
  });

  final String id;
  final String title;
  final String note;
  final List<Condition> conditions;
  final Combinator combinator;

  /// If false the reminder disables itself after firing once.
  final bool repeat;
  final Delivery delivery;
  final bool enabled;

  /// Whether the conditions held at the previous evaluation. Null until the
  /// first evaluation, so a reminder never fires for a state that was already
  /// true when it was created. A reminder fires on the false -> true edge.
  final bool? lastState;
  final DateTime? lastTriggeredAt;

  /// When the reminder was created or last switched on, so the calendar
  /// knows from when a time that passed without it going off was missed.
  /// Null for reminders saved before this was recorded.
  final DateTime? activeSince;

  /// The workout or drive the app offers to track for this reminder, set
  /// when its title mentions one and a place was given. Not a trigger.
  final ActivityPlan? activity;

  /// Identifies what the user configured, ignoring runtime state. Reminders
  /// without an [activity] keep the key older versions saved.
  String get definitionKey => jsonEncode({
    'title': title,
    'note': note,
    'conditions': conditions.map((c) => c.toJson()).toList(),
    'combinator': combinator.name,
    'repeat': repeat,
    'delivery': delivery.name,
    if (activity case final a?) 'activity': a.toJson(),
  });

  Iterable<LocationCondition> get locationConditions =>
      conditions.whereType<LocationCondition>();

  /// True if the background service must run: periodic checks for time, Wi-Fi
  /// and battery, and position tracking for location (geofence events alone
  /// can miss a region crossed at speed).
  bool get needsPolling => conditions.isNotEmpty;

  /// True if only the clock decides when this fires, so it can be scheduled
  /// ahead of time.
  bool get isTimeOnly =>
      conditions.isNotEmpty && conditions.every((c) => c is TimeCondition);

  bool evaluate(SensorSnapshot snapshot) {
    if (conditions.isEmpty) return false;
    return combinator == Combinator.all
        ? conditions.every((c) => c.isSatisfied(snapshot))
        : conditions.any((c) => c.isSatisfied(snapshot));
  }

  /// This reminder switched on or off by the user at [now]. Its state is
  /// reset so it doesn't fire for a state that is already true, and switching
  /// it on restarts [activeSince].
  Reminder switched(bool enabled, DateTime now) => Reminder(
    id: id,
    title: title,
    note: note,
    conditions: conditions,
    combinator: combinator,
    repeat: repeat,
    delivery: delivery,
    enabled: enabled,
    lastTriggeredAt: lastTriggeredAt,
    activeSince: enabled && !this.enabled ? now : activeSince,
    activity: activity,
  );

  Reminder copyWith({
    String? title,
    String? note,
    List<Condition>? conditions,
    Combinator? combinator,
    bool? repeat,
    Delivery? delivery,
    bool? enabled,
    bool? lastState,
    DateTime? lastTriggeredAt,
    DateTime? activeSince,
  }) => Reminder(
    id: id,
    title: title ?? this.title,
    note: note ?? this.note,
    conditions: conditions ?? this.conditions,
    combinator: combinator ?? this.combinator,
    repeat: repeat ?? this.repeat,
    delivery: delivery ?? this.delivery,
    enabled: enabled ?? this.enabled,
    lastState: lastState ?? this.lastState,
    lastTriggeredAt: lastTriggeredAt ?? this.lastTriggeredAt,
    activeSince: activeSince ?? this.activeSince,
    activity: activity,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'note': note,
    'conditions': conditions.map((c) => c.toJson()).toList(),
    'combinator': combinator.name,
    'repeat': repeat,
    'delivery': delivery.name,
    'enabled': enabled,
    'lastState': lastState,
    'lastTriggeredAt': lastTriggeredAt?.toIso8601String(),
    'activeSince': activeSince?.toIso8601String(),
    if (activity case final a?) 'activity': a.toJson(),
  };

  factory Reminder.fromJson(Map<String, dynamic> j) => Reminder(
    id: j['id'] as String,
    title: j['title'] as String,
    note: (j['note'] as String?) ?? '',
    conditions: [
      for (final c in j['conditions'] as List)
        switch (Condition.fromJson(Map<String, dynamic>.from(c as Map))) {
          // Saved before the minimum was raised to [minTriggerRadius].
          final LocationCondition place => place.withRadiusAtLeast(
            minTriggerRadius,
          ),
          final other => other,
        },
    ],
    combinator: Combinator.values.byName(j['combinator'] as String),
    repeat: (j['repeat'] as bool?) ?? true,
    delivery:
        Delivery.values.asNameMap()[j['delivery']] ?? Delivery.notification,
    enabled: (j['enabled'] as bool?) ?? true,
    lastState: j['lastState'] as bool?,
    lastTriggeredAt: j['lastTriggeredAt'] == null
        ? null
        : DateTime.parse(j['lastTriggeredAt'] as String),
    activeSince: switch (j['activeSince']) {
      final String s => DateTime.tryParse(s),
      _ => null,
    },
    activity: ActivityPlan.fromJson(j['activity']),
  );
}
