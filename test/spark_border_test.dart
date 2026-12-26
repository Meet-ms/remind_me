import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remind_me/ui/widgets/spark_border.dart';

const _lap = Duration(milliseconds: 2400);
const _rest = Duration(seconds: 3);

/// The lap ends on the first frame after its duration.
const _frame = Duration(milliseconds: 16);

Widget _border({
  bool still = false,
  Color? outline = const Color(0xFF000000),
}) => MediaQuery(
  data: MediaQueryData(disableAnimations: still),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: Center(
      child: SparkBorder(
        color: outline,
        sparkColor: const Color(0xFF00FF00),
        child: const SizedBox(width: 120, height: 48),
      ),
    ),
  ),
);

double _progress(WidgetTester tester) {
  final paint = tester.widget<CustomPaint>(
    find.descendant(
      of: find.byType(SparkBorder),
      matching: find.byType(CustomPaint),
    ),
  );
  return (paint.foregroundPainter! as SparkPainter).progress.value;
}

void main() {
  testWidgets('runs a lap, rests without drawing, then runs again', (
    tester,
  ) async {
    await tester.pumpWidget(_border());
    expect(tester.binding.hasScheduledFrame, isTrue);

    await tester.pump(_lap ~/ 2);
    expect(_progress(tester), closeTo(0.5, 0.01));

    await tester.pump(_lap ~/ 2);
    await tester.pump(_frame);
    expect(tester.binding.hasScheduledFrame, isFalse);

    await tester.pump(_rest);
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pump(_lap ~/ 4);
    expect(_progress(tester), closeTo(0.25, 0.01));
  });

  testWidgets('keeps the outline but no spark with less motion', (
    tester,
  ) async {
    await tester.pumpWidget(_border(still: true));
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(_progress(tester), 0);
    expect(find.byType(SparkBorder), paints..rrect());

    await tester.pump(_lap + _rest);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('without an outline, only the spark marks the edge', (
    tester,
  ) async {
    await tester.pumpWidget(_border(outline: null));
    expect(find.byType(SparkBorder), paintsNothing);

    await tester.pump(_lap ~/ 2);
    expect(find.byType(SparkBorder), paints..path());
    expect(find.byType(SparkBorder), isNot(paints..rrect()));

    await tester.pump(_lap ~/ 2);
    await tester.pump(_frame);
    expect(find.byType(SparkBorder), paintsNothing);
  });

  testWidgets('stops when less motion is asked for mid-lap', (tester) async {
    await tester.pumpWidget(_border());
    await tester.pump(_lap ~/ 2);
    await tester.pumpWidget(_border(still: true));
    expect(_progress(tester), 0);
    await tester.pump(_lap + _rest);
    expect(tester.binding.hasScheduledFrame, isFalse);

    // And starts again when allowed.
    await tester.pumpWidget(_border());
    expect(tester.binding.hasScheduledFrame, isTrue);
  });

  testWidgets('leaves no timer behind when removed while resting', (
    tester,
  ) async {
    await tester.pumpWidget(_border());
    await tester.pump(_lap);
    await tester.pump(_frame);
    await tester.pumpWidget(const SizedBox());
    // The test fails by itself if a timer is still pending.
  });

  group('SparkPainter', () {
    test('shows no spark at the ends of a lap', () {
      expect(SparkPainter.strengthAt(0), 0);
      expect(SparkPainter.strengthAt(1), 0);
      expect(SparkPainter.strengthAt(0.5), 1);
      expect(SparkPainter.strengthAt(0.06), closeTo(0.5, 1e-9));
    });

    test('paints any point of a lap at any size', () {
      for (final size in const [
        Size.zero,
        Size(1, 1),
        Size(3, 48),
        Size(120, 48),
        Size(48, 120),
      ]) {
        for (final t in const [0.0, 0.01, 0.1, 0.5, 0.95, 0.999, 1.0]) {
          final recorder = ui.PictureRecorder();
          SparkPainter(
            progress: AlwaysStoppedAnimation(t),
            color: const Color(0xFF000000),
            sparkColor: const Color(0xFF00FF00),
            width: 1.5,
          ).paint(Canvas(recorder), size);
          recorder.endRecording().dispose();
        }
      }
    });

    test('repaints only for a change', () {
      const progress = AlwaysStoppedAnimation(0.5);
      SparkPainter painter({Color spark = const Color(0xFF00FF00)}) =>
          SparkPainter(
            progress: progress,
            color: const Color(0xFF000000),
            sparkColor: spark,
            width: 1.5,
          );
      expect(painter().shouldRepaint(painter()), isFalse);
      expect(
        painter().shouldRepaint(painter(spark: const Color(0xFFFF0000))),
        isTrue,
      );
    });
  });
}
