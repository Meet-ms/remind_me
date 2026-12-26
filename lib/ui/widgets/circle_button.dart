import 'package:material_ui/material_ui.dart';

/// How far raised buttons stand off their background.
const raisedElevation = 3.0;

/// The round button of the design, white unless [color] is given.
class CircleButton extends StatelessWidget {
  const CircleButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.color,
    this.size = 44,
    this.shadow,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? color;
  final double size;

  /// Raises the button off its background with a shadow of this colour.
  final Color? shadow;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: size * 0.48),
      style: IconButton.styleFrom(
        backgroundColor: color ?? scheme.surface,
        foregroundColor: scheme.onSurface,
        fixedSize: Size.square(size),
        minimumSize: Size.square(size),
        padding: EdgeInsets.zero,
        elevation: shadow == null ? 0 : raisedElevation,
        shadowColor: shadow,
        surfaceTintColor: Colors.transparent,
      ),
    );
  }
}
