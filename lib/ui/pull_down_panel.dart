import 'package:material_ui/material_ui.dart';

/// A sheet in front of [backdrop] that can be pulled down by its handle or
/// [header] to uncover it. [controller] is 0 when the sheet is up and 1 when
/// it is pulled down.
class PullDownPanel extends StatelessWidget {
  const PullDownPanel({
    super.key,
    required this.controller,
    required this.backdrop,
    required this.header,
    required this.body,
    required this.color,
  });

  final AnimationController controller;
  final Widget backdrop;
  final Widget header;
  final Widget body;
  final Color color;

  static const handleKey = ValueKey('panel-handle');
  static const _handleHeight = 28.0;

  /// How much of the sheet stays on screen when pulled down.
  static const _peek = 84.0;

  /// Moves the sheet all the way up or down.
  static TickerFuture settle(
    AnimationController controller, {
    required bool down,
  }) => controller.animateTo(
    down ? 1 : 0,
    duration: const Duration(milliseconds: 250),
    curve: Curves.easeOutCubic,
  );

  @override
  Widget build(BuildContext context) {
    final handle = Semantics(
      button: true,
      label: 'Show or hide the week',
      onTap: () => settle(controller, down: controller.value < 0.5),
      child: GestureDetector(
        key: handleKey,
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: () => settle(controller, down: controller.value < 0.5),
        child: SizedBox(
          height: _handleHeight,
          child: Center(
            child: Container(
              width: 44,
              height: 5,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.outline,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
        ),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        final travel = (height - _peek).clamp(1.0, double.infinity);
        final sheet = Column(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragUpdate: (d) =>
                  controller.value += d.primaryDelta! / travel,
              onVerticalDragEnd: (d) {
                final velocity = d.primaryVelocity ?? 0;
                settle(
                  controller,
                  down: velocity.abs() > 300
                      ? velocity > 0
                      : controller.value > 0.5,
                );
              },
              child: Column(children: [handle, header]),
            ),
            Expanded(
              child: ColoredBox(color: color, child: body),
            ),
          ],
        );

        return AnimatedBuilder(
          animation: controller,
          child: sheet,
          builder: (context, child) => Stack(
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: travel,
                // Not built into view until the sheet starts to move.
                child: Visibility(
                  visible: controller.value > 0,
                  maintainState: true,
                  maintainAnimation: true,
                  maintainSize: true,
                  child: backdrop,
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: controller.value * travel,
                height: height,
                child: child!,
              ),
            ],
          ),
        );
      },
    );
  }
}
