import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/theme/sg_celebration.dart';
import 'package:strength_guru/theme/sg_motion.dart';

void main() {
  late Animation<double> celebration;

  Widget celebrating(bool complete, {bool reduced = false}) => Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: MediaQueryData(disableAnimations: reduced),
      child: SGCelebration(
        complete: complete,
        builder: (context, animation) {
          celebration = animation;
          return const SizedBox();
        },
      ),
    ),
  );

  for (final complete in [false, true]) {
    testWidgets('nothing plays on first build ($complete)', (tester) async {
      await tester.pumpWidget(celebrating(complete));
      expect(celebration.value, 1);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  }

  testWidgets('completing plays once from the start', (tester) async {
    await tester.pumpWidget(celebrating(false));
    await tester.pumpWidget(celebrating(true));
    expect(celebration.value, 0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(celebration.value, closeTo(.5, .01));
    await tester.pumpWidget(celebrating(true));
    expect(celebration.value, closeTo(.5, .01));
    await tester.pumpAndSettle();
    expect(celebration.value, 1);
    expect(SGMotion.celebration, const Duration(milliseconds: 600));
  });

  testWidgets('leaving the completed state ends it at once', (tester) async {
    await tester.pumpWidget(celebrating(false));
    await tester.pumpWidget(celebrating(true));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(celebrating(false));
    expect(celebration.value, 1);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('reduced motion does not play', (tester) async {
    await tester.pumpWidget(celebrating(false, reduced: true));
    await tester.pumpWidget(celebrating(true, reduced: true));
    expect(celebration.value, 1);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('reducing motion part-way finishes at once', (tester) async {
    await tester.pumpWidget(celebrating(false));
    await tester.pumpWidget(celebrating(true));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(celebrating(true, reduced: true));
    expect(celebration.value, 1);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  Future<AnimationController> pumpRipples(
    WidgetTester tester,
    int count,
  ) async {
    final controller = AnimationController(vsync: tester, value: 1);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [
            for (var i = 0; i < count; i++)
              SGRipple(
                animation: controller,
                index: i,
                count: count,
                child: const SizedBox(width: 40, height: 4),
              ),
          ],
        ),
      ),
    );
    return controller;
  }

  List<double> scales(WidgetTester tester) => [
    for (final transform in tester.widgetList<Transform>(
      find.byType(Transform),
    ))
      transform.transform.entry(1, 1),
  ];

  for (final count in [1, 2, 7, 24]) {
    testWidgets('$count ripples peak in order and rest at full size', (
      tester,
    ) async {
      final controller = await pumpRipples(tester, count);
      expect(scales(tester), everyElement(1));
      final peaks = List.filled(count, 1.0);
      final peakTimes = List.filled(count, 0.0);
      for (var step = 0; step <= 200; step++) {
        controller.value = step / 200;
        await tester.pump();
        for (final (i, scale) in scales(tester).indexed) {
          if (scale > peaks[i]) {
            peaks[i] = scale;
            peakTimes[i] = controller.value;
          }
        }
      }
      expect(peaks, everyElement(closeTo(2.5, .02)));
      for (var i = 1; i < count; i++) {
        expect(peakTimes[i], greaterThan(peakTimes[i - 1]));
      }
      expect(scales(tester), everyElement(1));
    });
  }

  testWidgets('a settling line rises and fades in early', (tester) async {
    final controller = AnimationController(vsync: tester);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SGSettle(animation: controller, child: const Text('Done')),
      ),
    );
    double opacity() => tester
        .widget<FadeTransition>(find.byType(FadeTransition))
        .opacity
        .value;
    double rise() => tester
        .widget<Transform>(find.byType(Transform))
        .transform
        .getTranslation()
        .y;
    expect((opacity(), rise()), (0, 8));
    controller.value = .2;
    await tester.pump();
    expect(opacity(), closeTo(SGMotion.curve.transform(.5), .001));
    expect(rise(), closeTo(8 * (1 - SGMotion.curve.transform(.5)), .001));
    controller.value = .4;
    await tester.pump();
    expect((opacity(), rise()), (1, 0));
  });
}
