import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:material_ui/material_ui.dart';

/// A spark of light that runs once around the pill shape of [child] every
/// few seconds, with an outline in [color] if given. [child] must be exactly
/// the pill: inside a button, use it as the button's content, filling it.
///
/// The spark rests between laps so the screen isn't redrawn all the time,
/// and stays away when the system asks for less motion.
class SparkBorder extends StatefulWidget {
  const SparkBorder({
    super.key,
    required this.sparkColor,
    required this.child,
    this.color,
    this.width = 1.5,
    this.lap = const Duration(milliseconds: 2400),
    this.rest = const Duration(seconds: 3),
  });

  /// The outline's colour; none if null, so only the spark marks the edge.
  final Color? color;
  final Color sparkColor;
  final double width;

  /// How long the spark takes to go around once.
  final Duration lap;

  /// The pause between laps.
  final Duration rest;
  final Widget child;

  @override
  State<SparkBorder> createState() => _SparkBorderState();
}

class _SparkBorderState extends State<SparkBorder>
    with SingleTickerProviderStateMixin {
  late final _spark = AnimationController(vsync: this, duration: widget.lap)
    ..addStatusListener(_onStatus);
  Timer? _rest;
  var _still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    if (_still) {
      _rest?.cancel();
      _rest = null;
      _spark.reset();
    } else if (!_spark.isAnimating && _rest == null) {
      _spark.forward(from: 0);
    }
  }

  @override
  void didUpdateWidget(SparkBorder oldWidget) {
    super.didUpdateWidget(oldWidget);
    _spark.duration = widget.lap;
  }

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || _still) return;
    // A timer rather than a longer animation, so nothing is drawn meanwhile.
    _rest = Timer(widget.rest, () {
      _rest = null;
      if (mounted && !_still) _spark.forward(from: 0);
    });
  }

  @override
  void dispose() {
    _rest?.cancel();
    _spark.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      foregroundPainter: SparkPainter(
        progress: _spark,
        color: widget.color,
        sparkColor: widget.sparkColor,
        width: widget.width,
      ),
      child: widget.child,
    );
  }
}

/// Paints the outline of [SparkBorder], if any, and its spark at [progress], from 0
/// (about to start) to 1 (lap done). The spark fades in and out at the ends
/// of a lap, so none shows at 0 or 1.
class SparkPainter extends CustomPainter {
  SparkPainter({
    required this.progress,
    required this.sparkColor,
    required this.width,
    this.color,
  }) : super(repaint: progress);

  final Animation<double> progress;

  /// The outline's colour; none if null.
  final Color? color;
  final Color sparkColor;
  final double width;

  /// The share of the outline the spark's tail covers.
  static const tail = 0.22;
  static const _pieces = 12;

  /// How bright the spark is at [t].
  static double strengthAt(double t) =>
      (math.min(t, 1 - t) / 0.12).clamp(0.0, 1.0);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = (Offset.zero & size).deflate(width / 2);
    final outline = RRect.fromRectAndRadius(
      rect,
      Radius.circular(rect.shortestSide / 2),
    );
    if (color case final color?) {
      canvas.drawRRect(
        outline,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = color,
      );
    }

    final t = progress.value;
    final strength = strengthAt(t);
    if (strength == 0) return;
    final metric = (Path()..addRRect(outline)).computeMetrics().firstOrNull;
    if (metric == null || metric.length == 0) return;
    final length = metric.length;
    final head = length * t;
    final tailLength = length * tail;

    // The tail brightens and thickens towards the head.
    for (var i = 0; i < _pieces; i++) {
      final share = (i + 1) / _pieces;
      final piece = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = width * (1 + share)
        ..color = sparkColor.withValues(alpha: strength * share);
      for (final path in _section(
        metric,
        head - tailLength * (1 - i / _pieces),
        head - tailLength * (1 - share),
      )) {
        canvas.drawPath(path, piece);
      }
    }

    final at = metric.getTangentForOffset(head % length)?.position;
    if (at != null) {
      canvas.drawCircle(
        at,
        width * 2.5,
        Paint()
          ..color = sparkColor.withValues(alpha: strength * 0.7)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, width * 2),
      );
    }
  }

  /// The part of [metric] from [from] to [to], which may run past its start.
  static Iterable<Path> _section(PathMetric metric, double from, double to) {
    final length = metric.length;
    final start = from % length;
    final end = start + (to - from);
    if (end <= length) return [metric.extractPath(start, end)];
    return [
      metric.extractPath(start, length),
      metric.extractPath(0, end - length),
    ];
  }

  @override
  bool shouldRepaint(SparkPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.color != color ||
      oldDelegate.sparkColor != sparkColor ||
      oldDelegate.width != width;
}
