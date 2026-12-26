import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/track_stats.dart';
import '../models/activity.dart';
import '../models/tracked_session.dart';
import '../services/session_store.dart';
import 'reminder_fields.dart';
import 'theme/app_theme.dart';
import 'widgets/app_scaffold.dart';
import 'widgets/route_map.dart';

/// A finished workout or drive: its figures and its route. Pops with true if
/// it was deleted.
class SessionPage extends StatefulWidget {
  const SessionPage({super.key, required this.id, this.store});

  final String id;
  final SessionStore? store;

  @override
  State<SessionPage> createState() => _SessionPageState();
}

class _SessionPageState extends State<SessionPage> {
  late final _store = widget.store ?? SessionStore();
  TrackedSession? _session;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final session = await _store.load(widget.id);
    if (!mounted) return;
    setState(() {
      _session = session;
      _loaded = true;
    });
  }

  Future<void> _delete() async {
    final session = _session;
    if (session == null) return;
    final kind = session.summary.kind.label.toLowerCase();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete this $kind?'),
        content: const Text('Its figures and route will be removed.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _store.delete(widget.id);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    return AppScaffold(
      title: session?.summary.kind.label ?? 'Session',
      actions: [
        if (session != null)
          IconButton(
            tooltip: 'Delete',
            icon: const Icon(Icons.delete_outline),
            onPressed: _delete,
          ),
      ],
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : session == null
          ? const Center(child: Text('This session is no longer here.'))
          : _details(context, session),
    );
  }

  Widget _details(BuildContext context, TrackedSession session) {
    final theme = Theme.of(context);
    final s = session.summary;
    final route = routeOf(session.points).route;
    final day = DateFormat.MMMEd().format(s.startedAt);
    final times =
        '${DateFormat.Hm().format(s.startedAt)}–'
        '${DateFormat.Hm().format(s.endedAt)}';
    final ending = switch (s.end) {
      SessionEnd.stopped => null,
      SessionEnd.arrived =>
        'Stopped by itself when you arrived'
            '${s.placeName.isEmpty ? '' : ' at ${s.placeName}'}.',
      SessionEnd.timeLimit =>
        'Stopped by itself after '
            '${timeLimitFor(s.kind).inHours} hours.',
      SessionEnd.interrupted =>
        'Cut off when the app or phone was shut down; saved up to then.',
    };
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Row(
          children: [
            Icon(activityIcon(s.kind)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                s.title,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          [day, times, if (s.placeName.isNotEmpty) s.placeName].join(' · '),
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 16),
        StatGrid(
          stats: [
            ('Distance', formatDistance(s.distanceMeters)),
            ('Time', formatDuration(s.duration)),
            if (s.kind == ActivityKind.workout)
              ('Pace', formatPace(s.averageSpeed) ?? '–')
            else ...[
              ('Average', formatSpeed(s.averageSpeed) ?? '–'),
              ('Top speed', formatSpeed(s.maxSpeed) ?? '–'),
            ],
            if (s.steps case final steps?) ('Steps', '$steps'),
          ],
        ),
        if (ending != null) ...[
          const SizedBox(height: 12),
          Text(ending, style: theme.textTheme.bodySmall),
        ],
        const SizedBox(height: 16),
        ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: ColoredBox(
            color: theme.colorScheme.surface,
            child: SizedBox(height: 320, child: RouteMap(route: route)),
          ),
        ),
      ],
    );
  }
}

/// Figures in pastel tiles, two to a row.
class StatGrid extends StatelessWidget {
  const StatGrid({super.key, required this.stats});

  /// Label and value of each figure.
  final List<(String, String)> stats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = AppPalette.of(context);
    final colors = [
      palette.battery,
      palette.time,
      palette.location,
      palette.wifi,
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - 12) / 2;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (var i = 0; i < stats.length; i++)
              Container(
                width: width,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colors[i % colors.length],
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(stats[i].$1, style: theme.textTheme.labelLarge),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        stats[i].$2,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
