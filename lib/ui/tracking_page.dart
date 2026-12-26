import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

import '../engine/track_stats.dart';
import '../models/activity.dart';
import '../models/tracked_session.dart';
import '../services/permission_service.dart';
import '../services/session_store.dart';
import '../services/tracking_recorder.dart';
import '../services/tracking_service.dart';
import 'reminder_fields.dart';
import 'session_page.dart';
import 'widgets/app_scaffold.dart';

/// The workout or drive being tracked, with its live figures and a Stop
/// button. Given a [request], it offers to start it, or starts it straight
/// away with [autoStart] (the notification's Track button). With [stopOnOpen]
/// (the notification's Stop button) it stops what is being tracked. When the
/// session ends, its [SessionPage] takes this page's place.
class TrackingPage extends StatefulWidget {
  const TrackingPage({
    super.key,
    this.request,
    this.autoStart = false,
    this.stopOnOpen = false,
  });

  final TrackingRequest? request;
  final bool autoStart;
  final bool stopOnOpen;

  @override
  State<TrackingPage> createState() => _TrackingPageState();
}

enum _Phase { loading, offer, starting, live, stopping, idle, failed }

class _TrackingPageState extends State<TrackingPage> {
  /// How long to wait for the recorder before telling it didn't start.
  static const _startTimeout = Duration(seconds: 20);

  var _phase = _Phase.loading;
  TrackingStatus? _status;
  String? _problem;
  StreamSubscription<TrackingUpdate>? _updates;
  Timer? _clock;
  Timer? _timeout;

  bool get _isIos => defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    _updates = TrackingService.updates.listen(_onUpdate);
    // Redraws the elapsed time.
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_phase == _Phase.live && mounted) setState(() {});
    });
    _load();
  }

  @override
  void dispose() {
    _updates?.cancel();
    _clock?.cancel();
    _timeout?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final current = await TrackingService.current();
    if (!mounted) return;
    if (current != null) {
      setState(() {
        _status = current;
        _phase = _Phase.live;
      });
      if (widget.stopOnOpen) await _stopNow();
    } else if (widget.request == null) {
      setState(() => _phase = _Phase.idle);
    } else if (widget.autoStart) {
      await _start();
    } else {
      setState(() => _phase = _Phase.offer);
    }
  }

  void _onUpdate(TrackingUpdate update) {
    if (!mounted) return;
    final finished = update.finishedId;
    if (finished != null) {
      _timeout?.cancel();
      Navigator.pushReplacement(
        context,
        MaterialPageRoute<bool>(builder: (_) => SessionPage(id: finished)),
      );
      return;
    }
    if (update.status case final status?) {
      _timeout?.cancel();
      setState(() {
        _status = status;
        if (_phase != _Phase.stopping) _phase = _Phase.live;
      });
    }
  }

  Future<void> _start() async {
    final request = widget.request;
    if (request == null) return;
    setState(() {
      _phase = _Phase.starting;
      _problem = null;
    });
    final problem = await TrackingService.start(request);
    if (!mounted) return;
    if (problem != null) {
      setState(() {
        _phase = _Phase.failed;
        _problem = problem;
      });
      return;
    }
    // On iOS it starts here and now; Android's service may take a moment.
    final current = await TrackingService.current();
    if (!mounted) return;
    if (current != null) {
      setState(() {
        _status = current;
        _phase = _Phase.live;
      });
      return;
    }
    _timeout = Timer(_startTimeout, () async {
      final current = await TrackingService.current();
      if (!mounted || _phase != _Phase.starting) return;
      setState(() {
        if (current != null) {
          _status = current;
          _phase = _Phase.live;
        } else {
          _phase = _Phase.failed;
          _problem =
              'Tracking didn’t start. Check that location is on, '
              'then try again.';
        }
      });
    });
  }

  Future<void> _stop() async {
    final kind = (_status?.kind ?? ActivityKind.workout).label.toLowerCase();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Stop tracking your $kind?'),
        content: const Text('What was recorded so far is saved.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep going'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Stop'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _stopNow();
  }

  Future<void> _stopNow() async {
    setState(() => _phase = _Phase.stopping);
    await TrackingService.stop();
    // The end is reported through the updates. If that is missed, look for
    // it after a while.
    _timeout = Timer(const Duration(seconds: 10), _afterStopTimeout);
  }

  Future<void> _afterStopTimeout() async {
    final current = await TrackingService.current();
    if (!mounted || _phase != _Phase.stopping) return;
    if (current != null) {
      setState(() {
        _status = current;
        _phase = _Phase.live;
      });
      return;
    }
    final latest = (await SessionStore().summaries()).firstOrNull;
    if (!mounted) return;
    if (latest == null) {
      await Navigator.maybePop(context);
    } else {
      await Navigator.pushReplacement(
        context,
        MaterialPageRoute<bool>(builder: (_) => SessionPage(id: latest.id)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final kind = _status?.kind ?? widget.request?.kind ?? ActivityKind.workout;
    return AppScaffold(
      title: 'Track ${kind.label.toLowerCase()}',
      body: SafeArea(
        top: false,
        child: switch (_phase) {
          _Phase.loading ||
          _Phase.starting => const Center(child: CircularProgressIndicator()),
          _Phase.offer => _offer(context, widget.request!),
          _Phase.live || _Phase.stopping => _live(context),
          _Phase.idle => _message(context, 'Nothing is being tracked now.'),
          _Phase.failed => _failed(context),
        },
      ),
    );
  }

  Widget _offer(BuildContext context, TrackingRequest request) {
    final theme = Theme.of(context);
    final workout = request.kind == ActivityKind.workout;
    final place = request.placeName;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Spacer(),
          Icon(activityIcon(request.kind), size: 64),
          const SizedBox(height: 16),
          Text(
            workout ? 'Track your workout?' : 'Track your drive?',
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            [
              request.title,
              if (place.isNotEmpty) workout ? 'at $place' : 'to $place',
            ].join(' · '),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge,
          ),
          const SizedBox(height: 8),
          Text(
            workout
                ? 'Records time, distance, route and steps.'
                : 'Records time, distance, speed and route, and stops when '
                      'you arrive.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium,
          ),
          const Spacer(),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
            ),
            onPressed: _start,
            child: const Text('Start'),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => Navigator.maybePop(context),
            child: const Text('Not now'),
          ),
        ],
      ),
    );
  }

  Widget _live(BuildContext context) {
    final theme = Theme.of(context);
    final status = _status!;
    final elapsed = DateTime.now().difference(status.startedAt);
    final workout = status.kind == ActivityKind.workout;
    final stopping = _phase == _Phase.stopping;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      children: [
        Text(
          status.title,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        if (status.placeName.isNotEmpty)
          Text(
            workout ? 'At ${status.placeName}' : 'To ${status.placeName}',
            style: theme.textTheme.bodyMedium,
          ),
        const SizedBox(height: 24),
        Center(
          child: Text(
            formatDuration(elapsed.isNegative ? Duration.zero : elapsed),
            style: theme.textTheme.displayMedium?.copyWith(
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(height: 24),
        StatGrid(
          stats: [
            ('Distance', formatDistance(status.distanceMeters)),
            if (workout)
              (
                'Pace',
                formatPace(
                      elapsed.inSeconds > 0
                          ? status.distanceMeters / elapsed.inSeconds
                          : null,
                    ) ??
                    '–',
              )
            else
              ('Speed', formatSpeed(status.speed) ?? '–'),
            if (workout) ('Steps', status.steps?.toString() ?? '–'),
            if (status.remainingMeters case final left?)
              ('To go', formatDistance(left)),
          ],
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            backgroundColor: theme.colorScheme.error,
            foregroundColor: theme.colorScheme.onError,
          ),
          onPressed: stopping ? null : _stop,
          icon: stopping
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.stop),
          label: Text(stopping ? 'Saving…' : 'Stop'),
        ),
        const SizedBox(height: 12),
        Text(
          _isIos
              ? 'Tracking carries on in the background, shown by the location '
                    'icon. Swiping Remind Me away stops it.'
              : 'Tracking carries on with the app closed. Stop it here or '
                    'from its notification.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _failed(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _problem ?? 'Tracking didn’t start.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          if (widget.request != null)
            FilledButton(onPressed: _start, child: const Text('Try again')),
          const TextButton(
            onPressed: PermissionService.openSettings,
            child: Text('Open settings'),
          ),
        ],
      ),
    );
  }

  Widget _message(BuildContext context, String text) => Center(
    child: Padding(padding: const EdgeInsets.all(24), child: Text(text)),
  );
}
