import 'dart:math' as math;

import 'package:maplibre/maplibre.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/tracked_session.dart';
import '../../services/ola_maps.dart';
import '../theme/app_theme.dart';

/// A recorded route on a map, fitted to it, with its start and end marked.
/// The route is drawn on its own until the map is ready, and stays so
/// without one (no API key, offline, or a map that can't be shown).
class RouteMap extends StatefulWidget {
  const RouteMap({super.key, required this.route});

  /// The route's fixes, oldest first.
  final List<TrackPoint> route;

  @override
  State<RouteMap> createState() => _RouteMapState();
}

class _RouteMapState extends State<RouteMap> {
  String? _style;

  /// The map can't be shown.
  bool _noMap = false;

  /// The map's style has loaded, so the map can cover the drawing.
  bool _mapReady = false;

  @override
  void initState() {
    super.initState();
    _loadStyle();
  }

  Future<void> _loadStyle() async {
    if (!OlaMaps.isConfigured) {
      setState(() => _noMap = true);
      return;
    }
    try {
      final style = await OlaMaps.loadStyle();
      if (mounted) setState(() => _style = style);
    } catch (_) {
      if (mounted) setState(() => _noMap = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final route = widget.route;
    if (route.length < 2) {
      return Center(
        child: Text(
          'No route was recorded.',
          style: theme.textTheme.bodyMedium,
        ),
      );
    }
    final line = AppPalette.of(context).spark;
    final points = [for (final p in route) Geographic(lon: p.lon, lat: p.lat)];
    final style = _style;
    return Stack(
      children: [
        CustomPaint(
          painter: _RoutePainter(
            route: route,
            line: line,
            ink: theme.colorScheme.onSurface,
          ),
          child: const SizedBox.expand(),
        ),
        if (style != null && !_noMap) ...[
          // Laid out while hidden, so the map gets ready behind the drawing.
          Opacity(opacity: _mapReady ? 1 : 0, child: _map(style, points, line)),
          if (_mapReady)
            const Positioned(
              left: 8,
              bottom: 4,
              child: Text(
                '© Ola Maps © OpenStreetMap contributors',
                style: TextStyle(fontSize: 10),
              ),
            ),
        ],
      ],
    );
  }

  Widget _map(String style, List<Geographic> points, Color line) {
    final theme = Theme.of(context);
    return MapLibreMap(
      onStyleLoaded: (_) {
        if (mounted) setState(() => _mapReady = true);
      },
      onError: (error) {
        if (error.kind == MapErrorKind.style ||
            error.kind == MapErrorKind.render) {
          if (mounted) setState(() => _noMap = true);
        }
      },
      options: MapOptions(
        style: MapStyle.json(style),
        initCamera: CameraUpdate.points(
          points,
          padding: const EdgeInsets.all(40),
          maxZoom: 17,
        ),
      ),
      layers: [
        PolylineLayer(
          polylines: [Feature(geometry: LineString.from(points))],
          color: .literal(line),
          width: const .literal(5),
        ),
        MarkerLayer(
          points: [Feature(geometry: Point(points.first))],
          icon: .iconData(Icons.trip_origin, color: line),
          iconAllowOverlap: const .literal(true),
        ),
        MarkerLayer(
          points: [Feature(geometry: Point(points.last))],
          icon: .iconData(Icons.location_on, color: theme.colorScheme.error),
          iconAnchor: const .literal(IconAnchor.bottom),
          iconAllowOverlap: const .literal(true),
        ),
      ],
    );
  }
}

/// The route's shape alone, scaled to fit, north up.
class _RoutePainter extends CustomPainter {
  _RoutePainter({required this.route, required this.line, required this.ink});

  final List<TrackPoint> route;
  final Color line;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    if (route.length < 2 || size.isEmpty) return;
    // Longitude degrees shrink away from the equator.
    final scaleX = math.cos(route.first.lat * math.pi / 180);
    final xs = [for (final p in route) p.lon * scaleX];
    final ys = [for (final p in route) -p.lat];
    final minX = xs.reduce(math.min), maxX = xs.reduce(math.max);
    final minY = ys.reduce(math.min), maxY = ys.reduce(math.max);
    const pad = 24.0;
    final w = math.max(maxX - minX, 1e-9);
    final h = math.max(maxY - minY, 1e-9);
    final scale = math.min(
      (size.width - 2 * pad) / w,
      (size.height - 2 * pad) / h,
    );
    final dx = (size.width - w * scale) / 2;
    final dy = (size.height - h * scale) / 2;
    Offset at(int i) =>
        Offset(dx + (xs[i] - minX) * scale, dy + (ys[i] - minY) * scale);

    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < route.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(at(0), 6, Paint()..color = line);
    canvas.drawCircle(at(route.length - 1), 6, Paint()..color = ink);
  }

  @override
  bool shouldRepaint(_RoutePainter old) =>
      old.route != route || old.line != line || old.ink != ink;
}
