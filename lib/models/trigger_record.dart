import 'reminder.dart';

/// One delivery of a reminder or alarm, kept for the calendar.
class TriggerRecord {
  const TriggerRecord({
    required this.id,
    required this.title,
    required this.delivery,
    required this.at,
  });

  /// The id of the reminder, which may since have been deleted.
  final String id;
  final String title;
  final Delivery delivery;
  final DateTime at;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'delivery': delivery.name,
    'at': at.millisecondsSinceEpoch,
  };

  factory TriggerRecord.fromJson(Map<String, dynamic> j) => TriggerRecord(
    id: j['id'] as String,
    title: j['title'] as String,
    delivery:
        Delivery.values.asNameMap()[j['delivery']] ?? Delivery.notification,
    at: DateTime.fromMillisecondsSinceEpoch(j['at'] as int),
  );
}
