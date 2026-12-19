import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/reminder.dart';
import '../models/reminder_sound.dart';
import '../utils/stable_hash.dart';

/// A chosen file that can't be used; [message] tells the user why.
class SoundRejected implements Exception {
  const SoundRejected(this.message);

  final String message;
}

/// File types iOS accepts for notification sounds.
const iosSoundExtensions = ['wav', 'aif', 'aiff', 'caf'];

/// Why iOS would not play the file [name] as a notification sound, or null if
/// it would. [seconds] is its length, null if iOS can't decode it.
String? iosSoundProblem(String name, double? seconds) {
  final extension = p.extension(name).toLowerCase().replaceFirst('.', '');
  if (!iosSoundExtensions.contains(extension)) {
    return 'Choose a WAV, AIFF or CAF file.';
  }
  if (seconds == null) {
    return 'iOS can’t play this file as a notification sound.';
  }
  if (seconds >= 30) return 'Choose a sound shorter than 30 seconds.';
  return null;
}

/// Lets the user choose a system ringtone or an audio file, and prepares it
/// for delivery. On Android that is a `content://` URI for notification
/// channels and a local file for the alarm player; on iOS a file in
/// `Library/Sounds`.
class SoundPicker {
  static const _channel = MethodChannel('remind_me/sound');

  static Future<Directory> _soundsDir() async {
    final base = await getApplicationSupportDirectory();
    return Directory(p.join(base.path, 'sounds')).create(recursive: true);
  }

  static Future<ReminderSound?> pickRingtone(
    Delivery delivery,
    ReminderSound current,
  ) async {
    final res = await _channel.invokeMapMethod<String, String>('pickRingtone', {
      'type': delivery == Delivery.alarm ? 'alarm' : 'notification',
      'existing': current.kind == SoundKind.ringtone ? current.uri : null,
    });
    if (res == null) return null;
    final uri = res['uri']!;
    final dir = await _soundsDir();
    final dest = p.join(dir.path, 'ringtone_${stableHash(uri)}.snd');
    await _channel.invokeMethod('copyUriToFile', {'uri': uri, 'dest': dest});
    return ReminderSound(
      kind: SoundKind.ringtone,
      uri: uri,
      path: dest,
      name: res['name'] ?? 'Ringtone',
    );
  }

  static Future<ReminderSound?> pickFile() async {
    if (defaultTargetPlatform == TargetPlatform.iOS) return _pickIosFile();
    final file = await FilePicker.pickFile(type: FileType.audio);
    final source = file?.path;
    if (file == null || source == null) return null;

    final dir = await _soundsDir();
    final dest = p.join(
      dir.path,
      '${stableHash(source)}_${DateTime.now().millisecondsSinceEpoch}${p.extension(file.name)}',
    );
    await File(source).copy(dest);
    final uri = await _channel.invokeMethod<String>(
      'registerNotificationSound',
      {'path': dest, 'name': p.basenameWithoutExtension(file.name)},
    );
    return ReminderSound(
      kind: SoundKind.file,
      uri: uri,
      path: dest,
      name: file.name,
    );
  }

  static Future<ReminderSound?> _pickIosFile() async {
    // FileType.audio would open the music library instead of the files.
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: iosSoundExtensions,
    );
    final source = file?.path;
    if (file == null || source == null) return null;

    final seconds = await _channel.invokeMethod<double>('soundDuration', {
      'path': source,
    });
    final problem = iosSoundProblem(file.name, seconds);
    if (problem != null) throw SoundRejected(problem);

    final library = await getLibraryDirectory();
    final dir = await Directory(p.join(library.path, 'Sounds'))
        .create(recursive: true);
    // Only the name is used later: the app's folder moves on updates.
    final name =
        'remindme_${DateTime.now().millisecondsSinceEpoch}'
        '${p.extension(file.name).toLowerCase()}';
    final dest = p.join(dir.path, name);
    await File(source).copy(dest);
    return ReminderSound(
      kind: SoundKind.file,
      uri: name,
      path: dest,
      name: file.name,
    );
  }
}
