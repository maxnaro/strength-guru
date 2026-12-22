import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/theme/sg_motion.dart';
import 'package:strength_guru/theme/tokens.dart';

void main() {
  late BarFractions painted;

  Widget bars(
    BarFractions fractions, {
    BarFractions? shown,
    bool reduced = false,
    bool ticking = true,
  }) => Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: MediaQueryData(disableAnimations: reduced),
      child: TickerMode(
        enabled: ticking,
        child: SGBarMotion(
          fractions: fractions,
          shown: shown,
          builder: (context, fraction) => Column(
            children: [
              for (final key in fractions.keys)
                AnimatedBuilder(
                  animation: fraction(key),
                  builder: (_, _) {
                    painted[key] = fraction(key).value;
                    return const SizedBox();
                  },
                ),
            ],
          ),
        ),
      ),
    ),
  );

  setUp(() => painted = {});

  testWidgets('bars grow from zero, then move from where they are', (
    tester,
  ) async {
    await tester.pumpWidget(bars({'chest': .8}));
    expect(painted['chest'], 0);
    await tester.pump(const Duration(milliseconds: 100));
    final midway = painted['chest']!;
    expect(midway, inExclusiveRange(0, .8));

    await tester.pumpWidget(bars({'chest': .2, 'back': .5}));
    expect(painted['chest'], closeTo(midway, .001));
    expect(painted['back'], 0);
    await tester.pumpAndSettle();
    expect(painted, {'chest': closeTo(.2, .001), 'back': closeTo(.5, .001)});
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a rebuilt chart continues from the fractions it last showed', (
    tester,
  ) async {
    final shown = <Object, double>{};
    await tester.pumpWidget(bars({'chest': .8}, shown: shown));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(bars({'chest': .8}, shown: shown));
    expect(painted['chest'], .8);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(bars({'chest': .4}, shown: shown));
    expect(painted['chest'], .8);
    await tester.pumpAndSettle();
    expect(painted['chest'], .4);
  });

  testWidgets('reduced motion shows the final fractions at once', (
    tester,
  ) async {
    await tester.pumpWidget(bars({'chest': .8}, reduced: true));
    expect(painted['chest'], .8);
    await tester.pumpWidget(bars({'chest': .3}, reduced: true));
    expect(painted['chest'], .3);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('bars in a hidden tab schedule no frames', (tester) async {
    await tester.pumpWidget(bars({'chest': .8}, ticking: false));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(bars({'chest': .8}));
    await tester.pumpAndSettle();
    expect(painted['chest'], .8);
  });

  for (final reduced in [false, true]) {
    testWidgets('pushed pages slide over the previous one ($reduced)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          theme: buildTheme(Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
            child: child!,
          ),
          home: const Scaffold(body: Text('First')),
        ),
      );
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Second')),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      final left = tester.getTopLeft(find.byType(Scaffold).last).dx;
      expect(left, reduced ? 0 : inExclusiveRange(0, 393));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byType(Scaffold).last).dx, 0);
      expect(find.text('First'), findsNothing);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  }
}
