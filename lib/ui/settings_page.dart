import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

import '../models/reminder.dart';
import '../models/reminder_sound.dart';
import '../services/sound_picker.dart';
import '../services/sound_settings_store.dart';
import '../services/trigger_history_store.dart';
import 'widgets/app_scaffold.dart';

/// App-wide settings.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _store = SoundSettingsStore();
  final Map<Delivery, ReminderSound> _sounds = {};
  Delivery? _picking;

  bool get _isIos => defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    for (final delivery in Delivery.values) {
      final sound = await _store.load(delivery);
      if (!mounted) return;
      setState(() => _sounds[delivery] = sound);
    }
  }

  Future<void> _chooseSound(Delivery delivery) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.music_off_outlined),
              title: const Text('Default sound'),
              onTap: () => Navigator.pop(ctx, 'default'),
            ),
            // iOS does not give apps access to the system ringtones.
            if (!_isIos)
              ListTile(
                leading: const Icon(Icons.notifications_outlined),
                title: const Text('System ringtone…'),
                onTap: () => Navigator.pop(ctx, 'ringtone'),
              ),
            ListTile(
              leading: const Icon(Icons.audio_file_outlined),
              title: const Text('Audio file from device…'),
              subtitle: _isIos
                  ? const Text('WAV, AIFF or CAF, under 30 seconds')
                  : null,
              onTap: () => Navigator.pop(ctx, 'file'),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _picking = delivery);
    try {
      final picked = switch (choice) {
        'ringtone' => await SoundPicker.pickRingtone(
          delivery,
          _sounds[delivery] ?? ReminderSound.defaultSound,
        ),
        'file' => await SoundPicker.pickFile(),
        _ => ReminderSound.defaultSound,
      };
      if (picked == null) return;
      await _store.save(delivery, picked);
      if (mounted) setState(() => _sounds[delivery] = picked);
    } on SoundRejected catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not use that sound.')),
      );
    } finally {
      if (mounted) setState(() => _picking = null);
    }
  }

  Future<void> _clearHistory() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear history?'),
        content: const Text('Past days in the calendar will be emptied.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await TriggerHistoryStore().clear();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('History cleared')));
  }

  Widget _soundTile(Delivery delivery, IconData icon, String title) {
    final sound = _sounds[delivery];
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(sound?.label ?? '…'),
      trailing: _picking == delivery
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.chevron_right),
      onTap: _picking != null || sound == null
          ? null
          : () => _chooseSound(delivery),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppScaffold(
      title: 'Settings',
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text('Sounds', style: theme.textTheme.titleMedium),
          ),
          _soundTile(
            Delivery.notification,
            Icons.notifications_outlined,
            'Notification sound',
          ),
          _soundTile(Delivery.alarm, Icons.alarm, 'Alarm sound'),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              _isIos
                  ? 'Used by all reminders. Alarm reminders are shown as '
                        'notifications and use the alarm sound.'
                  : 'Used by all reminders and alarms.',
              style: theme.textTheme.bodySmall,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text('Calendar', style: theme.textTheme.titleMedium),
          ),
          ListTile(
            leading: const Icon(Icons.history),
            title: const Text('Clear history'),
            subtitle: const Text('Kept on this device for 6 months'),
            onTap: _clearHistory,
          ),
        ],
      ),
    );
  }
}
