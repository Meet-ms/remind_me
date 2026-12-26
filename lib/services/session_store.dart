import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../engine/track_stats.dart';
import '../models/tracked_session.dart';
import 'app_log.dart';

/// Tracked sessions, kept as files in the app's private documents folder:
/// an index of summaries, one file per finished session with its route, and
/// the session being recorded. The recorder (in the Android service or the
/// iOS app) and the UI may use it from different isolates, so nothing is
/// cached and every file is replaced whole.
class SessionStore {
  SessionStore({Future<Directory> Function()? root})
    : _root = root ?? _defaultRoot;

  final Future<Directory> Function() _root;

  static final _changes = StreamController<void>.broadcast();

  /// Fires when a session is finished or deleted in this isolate, so pages
  /// listing sessions can catch up whichever page changed them.
  static Stream<void> get changes => _changes.stream;

  static Future<Directory> _defaultRoot() async => Directory(
    p.join((await getApplicationDocumentsDirectory()).path, 'sessions'),
  );

  static const _indexFile = 'index.json';
  static const _activeFile = 'active.json';

  /// Prefixed, so no id can name the index or the active session.
  static String _sessionFile(String id) => 'session_$id.json';

  Future<File> _file(String name) async {
    final dir = await _root();
    if (!await dir.exists()) await dir.create(recursive: true);
    return File(p.join(dir.path, name));
  }

  /// Ids become file names, so only plain ones are accepted.
  static bool _validId(String id) =>
      RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(id);

  Future<Object?> _read(String name) async {
    try {
      final file = await _file(name);
      if (!await file.exists()) return null;
      return jsonDecode(await file.readAsString());
    } catch (e) {
      AppLog.log('tracking', 'could not read $name: $e');
      return null;
    }
  }

  /// Writes through a temporary file, so a crash mid-write can't leave a
  /// damaged file behind.
  Future<void> _write(String name, Object json) async {
    final file = await _file(name);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode(json), flush: true);
    await temp.rename(file.path);
  }

  /// Every finished session, newest first.
  Future<List<SessionSummary>> summaries() async {
    final raw = await _read(_indexFile);
    final list = [
      if (raw is List)
        for (final s in raw) ?SessionSummary.fromJson(s),
    ];
    return list..sort((a, b) => b.startedAt.compareTo(a.startedAt));
  }

  Future<TrackedSession?> load(String id) async {
    if (!_validId(id)) return null;
    return TrackedSession.fromJson(await _read(_sessionFile(id)));
  }

  Future<void> delete(String id) async {
    if (!_validId(id)) return;
    final rest = [
      for (final s in await summaries())
        if (s.id != id) s,
    ];
    await _write(_indexFile, [for (final s in rest) s.toJson()]);
    final file = await _file(_sessionFile(id));
    if (await file.exists()) await file.delete();
    _changes.add(null);
  }

  /// The session being recorded, or the one that was when recording stopped
  /// without ending it.
  Future<ActiveSession?> active() async =>
      ActiveSession.fromJson(await _read(_activeFile));

  Future<void> saveActive(ActiveSession session) =>
      _write(_activeFile, session.toJson());

  /// Ends the session being recorded for [end], at [endedAt] or, if not
  /// given, at its last fix. Saves it with its summary and returns that, or
  /// null if none was being recorded.
  Future<SessionSummary?> finishActive({
    required SessionEnd end,
    DateTime? endedAt,
  }) async {
    final session = await active();
    if (session == null) return null;
    if (!_validId(session.id)) {
      await _deleteActive();
      return null;
    }
    final summary = summarize(
      session,
      endedAt: endedAt ?? session.points.lastOrNull?.time ?? session.startedAt,
      end: end,
    );
    await _write(
      _sessionFile(session.id),
      TrackedSession(summary: summary, points: session.points).toJson(),
    );
    final others = [
      for (final s in await summaries())
        if (s.id != session.id) s,
    ];
    await _write(_indexFile, [
      for (final s in [summary, ...others]) s.toJson(),
    ]);
    await _deleteActive();
    _changes.add(null);
    return summary;
  }

  Future<void> _deleteActive() async {
    final file = await _file(_activeFile);
    if (await file.exists()) await file.delete();
  }
}
