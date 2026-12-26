import 'activity.dart';
import 'condition.dart';

/// One position fix of a tracked session.
class TrackPoint {
  const TrackPoint({
    required this.lat,
    required this.lon,
    required this.time,
    required this.accuracy,
    this.speed,
  });

  final double lat;
  final double lon;
  final DateTime time;

  /// How far off the fix may be, in metres.
  final double accuracy;

  /// Speed the phone measured, in m/s, if it gave one.
  final double? speed;

  /// Kept short, as a session can hold thousands of points.
  List<Object?> toJson() => [
    lat,
    lon,
    time.millisecondsSinceEpoch,
    accuracy,
    speed,
  ];

  /// Null if [json] isn't a point.
  static TrackPoint? fromJson(Object? json) {
    if (json is! List || json.length < 4) return null;
    final [lat, lon, ms, accuracy, ...rest] = json;
    if (lat is! num || lon is! num || ms is! int || accuracy is! num) {
      return null;
    }
    final speed = rest.firstOrNull;
    return TrackPoint(
      lat: lat.toDouble(),
      lon: lon.toDouble(),
      time: DateTime.fromMillisecondsSinceEpoch(ms),
      accuracy: accuracy.toDouble(),
      speed: speed is num ? speed.toDouble() : null,
    );
  }
}

/// Why a session ended.
enum SessionEnd {
  /// The user stopped it.
  stopped,

  /// A drive reached its destination.
  arrived,

  /// It ran for the longest time a session may take.
  timeLimit,

  /// Tracking stopped without ending it: the app or phone was shut down.
  interrupted,
}

/// What to track: asked for from a reminder's notification.
class TrackingRequest {
  const TrackingRequest({
    required this.kind,
    required this.reminderId,
    required this.title,
    this.place,
  });

  /// The request for [reminderId] titled [title] with [plan].
  TrackingRequest.forPlan(
    ActivityPlan plan, {
    required String reminderId,
    required String title,
  }) : this(
         kind: plan.kind,
         reminderId: reminderId,
         title: title,
         place: plan.place,
       );

  final ActivityKind kind;
  final String reminderId;

  /// The reminder's title.
  final String title;

  /// The workout place, or the drive's destination.
  final LocationCondition? place;

  String get placeName => switch (place?.label) {
    null => '',
    final l when l.isEmpty => 'the place',
    final l => l,
  };

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'reminderId': reminderId,
    'title': title,
    if (place case final p?) 'place': p.toJson(),
  };

  /// Null if [json] isn't a request this version understands.
  static TrackingRequest? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = ActivityKind.values.asNameMap()[json['kind']];
    final id = json['reminderId'];
    final title = json['title'];
    if (kind == null || id is! String || title is! String) return null;
    LocationCondition? place;
    if (json['place'] case final Map p) {
      try {
        place = LocationCondition.fromJson(Map<String, dynamic>.from(p));
      } catch (_) {}
    }
    return TrackingRequest(
      kind: kind,
      reminderId: id,
      title: title,
      place: place,
    );
  }
}

/// A session being recorded, as saved while it runs.
class ActiveSession {
  const ActiveSession({
    required this.id,
    required this.request,
    required this.startedAt,
    this.points = const [],
    this.steps,
    this.hasLeft = false,
  });

  final String id;
  final TrackingRequest request;
  final DateTime startedAt;
  final List<TrackPoint> points;

  /// Steps since the start, if the phone counts them.
  final int? steps;

  /// Whether a drive has been away from its destination, so starting there
  /// doesn't end it at once.
  final bool hasLeft;

  ActiveSession copyWith({
    List<TrackPoint>? points,
    int? steps,
    bool? hasLeft,
  }) => ActiveSession(
    id: id,
    request: request,
    startedAt: startedAt,
    points: points ?? this.points,
    steps: steps ?? this.steps,
    hasLeft: hasLeft ?? this.hasLeft,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'request': request.toJson(),
    'startedAt': startedAt.millisecondsSinceEpoch,
    'points': [for (final p in points) p.toJson()],
    'steps': steps,
    'hasLeft': hasLeft,
  };

  static ActiveSession? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final request = TrackingRequest.fromJson(json['request']);
    final started = json['startedAt'];
    if (id is! String || request == null || started is! int) return null;
    return ActiveSession(
      id: id,
      request: request,
      startedAt: DateTime.fromMillisecondsSinceEpoch(started),
      points: [
        for (final p in json['points'] as List? ?? const [])
          ?TrackPoint.fromJson(p),
      ],
      steps: json['steps'] as int?,
      hasLeft: json['hasLeft'] == true,
    );
  }
}

/// A finished session without its route, for lists and the calendar.
class SessionSummary {
  const SessionSummary({
    required this.id,
    required this.kind,
    required this.reminderId,
    required this.title,
    required this.placeName,
    required this.startedAt,
    required this.endedAt,
    required this.distanceMeters,
    required this.end,
    this.steps,
    this.maxSpeed,
  });

  final String id;
  final ActivityKind kind;
  final String reminderId;
  final String title;

  /// The workout place or the destination; empty if none was set.
  final String placeName;
  final DateTime startedAt;
  final DateTime endedAt;
  final double distanceMeters;
  final SessionEnd end;
  final int? steps;

  /// In m/s.
  final double? maxSpeed;

  Duration get duration => endedAt.difference(startedAt);

  /// In m/s, or null for a session too short to tell.
  double? get averageSpeed {
    final seconds = duration.inMilliseconds / 1000;
    return seconds < 1 ? null : distanceMeters / seconds;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'reminderId': reminderId,
    'title': title,
    'placeName': placeName,
    'startedAt': startedAt.millisecondsSinceEpoch,
    'endedAt': endedAt.millisecondsSinceEpoch,
    'distanceMeters': distanceMeters,
    'end': end.name,
    'steps': steps,
    'maxSpeed': maxSpeed,
  };

  static SessionSummary? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = ActivityKind.values.asNameMap()[json['kind']];
    final started = json['startedAt'];
    final ended = json['endedAt'];
    final distance = json['distanceMeters'];
    if (json['id'] is! String ||
        kind == null ||
        started is! int ||
        ended is! int ||
        distance is! num) {
      return null;
    }
    return SessionSummary(
      id: json['id'] as String,
      kind: kind,
      reminderId: json['reminderId'] as String? ?? '',
      title: json['title'] as String? ?? kind.label,
      placeName: json['placeName'] as String? ?? '',
      startedAt: DateTime.fromMillisecondsSinceEpoch(started),
      endedAt: DateTime.fromMillisecondsSinceEpoch(ended),
      distanceMeters: distance.toDouble(),
      end: SessionEnd.values.asNameMap()[json['end']] ?? SessionEnd.stopped,
      steps: json['steps'] as int?,
      maxSpeed: (json['maxSpeed'] as num?)?.toDouble(),
    );
  }
}

/// A finished session with its route.
class TrackedSession {
  const TrackedSession({required this.summary, required this.points});

  final SessionSummary summary;
  final List<TrackPoint> points;

  Map<String, dynamic> toJson() => {
    ...summary.toJson(),
    'points': [for (final p in points) p.toJson()],
  };

  static TrackedSession? fromJson(Object? json) {
    final summary = SessionSummary.fromJson(json);
    if (summary == null || json is! Map) return null;
    return TrackedSession(
      summary: summary,
      points: [
        for (final p in json['points'] as List? ?? const [])
          ?TrackPoint.fromJson(p),
      ],
    );
  }
}
