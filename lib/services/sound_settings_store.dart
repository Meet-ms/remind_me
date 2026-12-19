import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/reminder.dart';
import '../models/reminder_sound.dart';
import 'reminder_store.dart';

/// The app-wide notification and alarm sounds. Read by background isolates
/// too, so every read first reloads from disk.
class SoundSettingsStore {
  static const _migratedKey = 'sound_settings_migrated_v1';

  static String _keyFor(Delivery delivery) => '${delivery.name}_sound_v1';

  Future<ReminderSound> load(Delivery delivery) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    await migrate(prefs);
    final raw = prefs.getString(_keyFor(delivery));
    if (raw == null) return ReminderSound.defaultSound;
    try {
      return ReminderSound.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return ReminderSound.defaultSound;
    }
  }

  Future<void> save(Delivery delivery, ReminderSound sound) async {
    final prefs = await SharedPreferences.getInstance();
    await migrate(prefs);
    await prefs.setString(_keyFor(delivery), jsonEncode(sound.toJson()));
  }

  /// Older versions stored a sound on each reminder. Once, takes over the
  /// first custom one of each delivery type. [ReminderStore] calls this before
  /// saving, which would otherwise drop the old sounds.
  static Future<void> migrate(SharedPreferences prefs) async {
    if (prefs.getBool(_migratedKey) ?? false) return;
    // Another isolate may have migrated since this one last read.
    await prefs.reload();
    if (prefs.getBool(_migratedKey) ?? false) return;

    for (final entry in _storedReminders(prefs)) {
      try {
        final json = entry as Map<String, dynamic>;
        final sound = ReminderSound.fromJson(
          json['sound'] as Map<String, dynamic>?,
        );
        if (sound.isDefault) continue;
        final delivery =
            Delivery.values.asNameMap()[json['delivery']] ??
            Delivery.notification;
        final key = _keyFor(delivery);
        if (prefs.getString(key) == null) {
          await prefs.setString(key, jsonEncode(sound.toJson()));
        }
      } catch (_) {
        // A damaged entry must not stop the others.
      }
    }
    await prefs.setBool(_migratedKey, true);
  }

  static List<dynamic> _storedReminders(SharedPreferences prefs) {
    try {
      final raw = prefs.getString(ReminderStore.storageKey);
      return raw == null ? const [] : jsonDecode(raw) as List;
    } catch (_) {
      return const [];
    }
  }
}
