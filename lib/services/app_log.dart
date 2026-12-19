import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Formats one log line: local time with UTC offset, source isolate, tag and
/// message. Extra lines of a multi-line message are indented so every entry
/// still starts with a timestamp.
String formatLogLine(DateTime time, String source, String tag, String message) {
  final t = time.toLocal();
  final offset = t.timeZoneOffset;
  final sign = offset.isNegative ? '-' : '+';
  final abs = offset.abs();
  final hh = abs.inHours.toString().padLeft(2, '0');
  final mm = (abs.inMinutes % 60).toString().padLeft(2, '0');
  final body = message.trimRight().replaceAll('\n', '\n    ');
  return '${t.toIso8601String()}$sign$hh:$mm [$source] [$tag] $body';
}

/// An append-only log file that keeps at most about two times [maxBytes] on
/// disk: when the current file grows past [maxBytes] it replaces the previous
/// one. Writing never throws.
class LogFile {
  LogFile(this.directory, {this.maxBytes = 1024 * 1024, this.checkEvery = 25});

  final Directory directory;
  final int maxBytes;

  /// The size is checked on the first write and then every this many writes.
  final int checkEvery;

  int _writes = 0;
  Future<void> _queue = Future.value();

  File get current => File(p.join(directory.path, 'remind_me.log'));
  File get previous => File(p.join(directory.path, 'remind_me.1.log'));

  Future<void> write(String line) {
    final done = _queue.then((_) => _append(line)).catchError((Object _) {});
    _queue = done;
    return done;
  }

  Future<void> _append(String line) async {
    await directory.create(recursive: true);
    if (_writes++ % checkEvery == 0) await _rotateIfLarge();
    await current.writeAsString('$line\n', mode: FileMode.append, flush: true);
  }

  Future<void> _rotateIfLarge() async {
    if (!await current.exists() || await current.length() <= maxBytes) return;
    if (await previous.exists()) await previous.delete();
    await current.rename(previous.path);
  }

  /// The whole log, oldest entry first.
  Future<String> readAll() async {
    await _queue;
    final buffer = StringBuffer();
    for (final f in [previous, current]) {
      if (await f.exists()) buffer.write(await f.readAsString());
    }
    return buffer.toString();
  }

  Future<void> clear() async {
    await _queue;
    for (final f in [previous, current]) {
      if (await f.exists()) await f.delete();
    }
  }
}

/// App-wide diagnostic log, kept on the device so problems that only show up
/// in the field (e.g. a missed location trigger) can be traced afterwards.
/// Shared by every isolate (UI, background service, geofence callback);
/// each sets [source] on start so entries show where they came from.
class AppLog {
  static String source = 'ui';

  static Future<LogFile>? _file;

  static Future<LogFile> _open() => _file ??= getApplicationDocumentsDirectory()
      .then((d) => LogFile(Directory(p.join(d.path, 'logs'))));

  static Future<void> _pending = Future.value();

  static void log(String tag, String message) {
    final line = formatLogLine(DateTime.now(), source, tag, message);
    debugPrint(line);
    _pending = _open().then((f) => f.write(line)).catchError((Object _) {});
  }

  /// Completes once everything logged so far is in the file. Await it before
  /// a background isolate ends, or the last lines are lost.
  static Future<void> flush() => _pending;

  static Future<String> read() async => (await _open()).readAll();

  static Future<void> clear() async => (await _open()).clear();

  /// Path of the current log file, for pulling it off a device.
  static Future<String> get path async => (await _open()).current.path;
}
