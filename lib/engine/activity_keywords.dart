import '../models/activity.dart';

/// Phrases that contain a keyword but aren't about exercise or driving. They
/// are blanked out before the keywords are looked for.
final _notActivities = [
  // Storage and computers.
  RegExp(
    r'\b(google|hard|usb|flash|thumb|pen|disk|disc|external|shared|network|'
    r'cd|dvd|optical|solid[- ]state|ssd)\s+drives?\b',
  ),
  RegExp(r'\bdrive\s+(shaft|belt|train|letter|space)\b'),
  // Errands and machines that "run".
  RegExp(
    r'\brun(ning)?\s+(errands?|the\s+(dishwasher|washing|washer|dryer|'
    r'machine|numbers|report|tests?|script|scan|meeting|show)|payroll|'
    r'reports?|tests?|scripts?|backups?|updates?|scans?|late|out\s+of|'
    r'low|into|over|for\s+(office|election))\b',
  ),
  RegExp(r'\bwalk[- ]?(in|through)s?\b'),
  RegExp(r'\b(washing|spin|life|wash|rinse|dry)\s+cycles?\b'),
];

/// Words and phrases that mark a workout.
final _workout = [
  RegExp(r'\bwork(ing)?[- ]?outs?\b'),
  RegExp(r'\bgym\b'),
  RegExp(r'\bexercis(e|es|ing)\b'),
  RegExp(r'\b(running|jog|jogs|jogging|sprints?|marathon)\b'),
  RegExp(r'\bruns?\b'),
  RegExp(r'\b(walk|walks|walking|hike|hikes|hiking|trek|trekking)\b'),
  RegExp(r'\b(cycling|bicycle|bike\s+ride|cycle\s+ride|ride\s+(my\s+)?bike)\b'),
  RegExp(r'\b(swim|swims|swimming)\b'),
  RegExp(r'\b(yoga|pilates|zumba|crossfit|cardio|spin\s+class)\b'),
];

/// Words and phrases that mark a drive.
final _drive = [
  RegExp(r'\b(drive|drives|driving)\b'),
  RegExp(r'\broad\s?trips?\b'),
];

/// The activity a reminder's [title] is about, or null. When both kinds are
/// mentioned, the one named first wins, so "Drive to the gym" is a drive and
/// "Gym, then drive home" a workout.
ActivityKind? activityFor(String title) {
  var text = ' ${title.toLowerCase()} ';
  for (final phrase in _notActivities) {
    text = text.replaceAll(phrase, ' ');
  }
  int? first(List<RegExp> patterns) {
    int? best;
    for (final p in patterns) {
      final at = p.firstMatch(text)?.start;
      if (at != null && (best == null || at < best)) best = at;
    }
    return best;
  }

  final workout = first(_workout);
  final drive = first(_drive);
  return switch ((workout, drive)) {
    (null, null) => null,
    (_?, null) => ActivityKind.workout,
    (null, _?) => ActivityKind.drive,
    (final w?, final d?) => w < d ? ActivityKind.workout : ActivityKind.drive,
  };
}
