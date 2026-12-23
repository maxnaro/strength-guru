import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/theme/sg_atoms.dart';
import 'package:strength_guru/theme/sg_motion.dart';
import 'package:strength_guru/theme/tokens.dart';
import 'package:strength_guru/widgets/workout_action.dart';

void main() {
  late BarFractions painted;

  Widget bars(
    BarFractions fractions, {
    SGCue? growth,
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
          growth: growth,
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

  testWidgets('bars start in place and move from where they are', (
    tester,
  ) async {
    await tester.pumpWidget(bars({'chest': 0}));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(bars({'chest': .8}));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump(const Duration(milliseconds: 60));
    final midway = painted['chest']!;
    expect(midway, inExclusiveRange(0, .8));
    await tester.pumpWidget(bars({'chest': .2}));
    expect(painted['chest'], closeTo(midway, .001));
    await tester.pumpAndSettle();
    expect(painted['chest'], closeTo(.2, .001));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a chart grows once and later weeks appear in place', (
    tester,
  ) async {
    final growth = SGCue();
    await tester.pumpWidget(bars({'chest': .8}, growth: growth));
    expect(painted['chest'], 0);
    await tester.pumpAndSettle();
    expect(painted['chest'], .8);
    await tester.pumpWidget(bars({'chest': .5}, growth: growth));
    expect(painted['chest'], .5);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(bars({'chest': .4}, growth: growth));
    expect(painted['chest'], .4);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('reduced motion shows the final fractions at once', (
    tester,
  ) async {
    await tester.pumpWidget(
      bars({'chest': .8}, growth: SGCue(), reduced: true),
    );
    expect(painted['chest'], .8);
    await tester.pumpWidget(bars({'chest': .3}, reduced: true));
    expect(painted['chest'], .3);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('bars in a hidden tab schedule no frames', (tester) async {
    final growth = SGCue();
    await tester.pumpWidget(
      bars({'chest': .8}, growth: growth, ticking: false),
    );
    expect(painted['chest'], 0);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(bars({'chest': .8}, growth: growth));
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

  Widget framed(Widget child, {bool reduced = false}) => Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: MediaQueryData(disableAnimations: reduced),
      child: Center(child: child),
    ),
  );

  double top(WidgetTester tester) =>
      tester.getTopLeft(find.byKey(const ValueKey('row'))).dy;

  Widget row(SGCue? cue, {bool reduced = false}) => framed(
    SGCueMotion(
      cue: cue,
      child: const SizedBox(key: ValueKey('row'), width: 300, height: 44),
    ),
    reduced: reduced,
  );

  testWidgets('a cue plays once, even when its row is built again', (
    tester,
  ) async {
    final cue = SGCue();
    await tester.pumpWidget(row(cue));
    final start = top(tester);
    await tester.pumpAndSettle();
    final rest = top(tester);
    expect(start, lessThan(rest));
    expect(tester.binding.hasScheduledFrame, isFalse);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(row(cue));
    expect(top(tester), rest);
    expect(tester.binding.hasScheduledFrame, isFalse);

    await tester.pumpWidget(row(SGCue()));
    expect(top(tester), lessThan(rest));
    await tester.pumpAndSettle();
  });

  testWidgets('reduced motion skips cues and disclosures', (tester) async {
    await tester.pumpWidget(row(null, reduced: true));
    final rest = top(tester);
    await tester.pumpWidget(row(SGCue(), reduced: true));
    expect(top(tester), rest);
    expect(tester.binding.hasScheduledFrame, isFalse);

    Widget disclosure(bool open) => framed(
      SGDisclosure(open: open, child: const SizedBox(height: 80)),
      reduced: true,
    );
    await tester.pumpWidget(disclosure(false));
    await tester.pumpWidget(disclosure(true));
    expect(tester.getSize(find.byType(SGDisclosure)).height, 80);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a done mark animates only a change seen after loading', (
    tester,
  ) async {
    Widget mark(bool? done, {bool reduced = false}) => framed(
      SGDoneMark(done: done, size: 16, color: const Color(0xFFFFFFFF)),
      reduced: reduced,
    );
    double scale() => tester
        .widget<ScaleTransition>(find.byType(ScaleTransition))
        .scale
        .value;
    await tester.pumpWidget(mark(null));
    await tester.pumpWidget(mark(true));
    expect(scale(), 1);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(mark(false));
    await tester.pumpWidget(mark(true));
    expect(scale(), 0);
    await tester.pumpAndSettle();
    expect(scale(), 1);
    await tester.pumpWidget(mark(false, reduced: true));
    await tester.pumpWidget(mark(true, reduced: true));
    expect(scale(), 1);
  });

  Widget check(SGCue? cue, {bool reduced = false}) => framed(
    SGDrawnCheck(cue: cue, size: 14, color: const Color(0xFFFFFFFF)),
    reduced: reduced,
  );

  Rect drawnClip(WidgetTester tester) => tester
      .widget<ClipRect>(find.byType(ClipRect))
      .clipper!
      .getClip(const Size.square(14));

  double drawnWidth(WidgetTester tester) => drawnClip(tester).width;

  testWidgets('a saved check draws from left to right and settles', (
    tester,
  ) async {
    await tester.pumpWidget(check(SGCue()));
    expect(drawnWidth(tester), 0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(drawnWidth(tester), inExclusiveRange(0, 14));
    await tester.pumpAndSettle();
    expect(drawnWidth(tester), 14);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a check cue plays once, even when its row is built again', (
    tester,
  ) async {
    final cue = SGCue();
    await tester.pumpWidget(check(null));
    await tester.pumpWidget(check(cue));
    expect(drawnWidth(tester), 0);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(check(cue));
    expect(drawnWidth(tester), 14);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a check without motion shows whole and schedules no frame', (
    tester,
  ) async {
    await tester.pumpWidget(check(null));
    expect(drawnWidth(tester), 14);
    expect(tester.binding.hasScheduledFrame, isFalse);
    final cue = SGCue();
    await tester.pumpWidget(check(cue, reduced: true));
    expect(drawnWidth(tester), 14);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(check(cue));
    expect(drawnWidth(tester), 14);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('reducing motion mid-draw completes the check', (tester) async {
    final cue = SGCue();
    await tester.pumpWidget(check(cue));
    await tester.pumpWidget(check(cue, reduced: true));
    expect(drawnWidth(tester), 14);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a check is drawn the same way in right-to-left layouts', (
    tester,
  ) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.rtl,
        child: Center(
          child: SGDrawnCheck(
            cue: SGCue(),
            size: 14,
            color: const Color(0xFFFFFFFF),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(drawnClip(tester).left, 0);
    expect(drawnWidth(tester), inExclusiveRange(0, 14));
    await tester.pumpAndSettle();
  });

  Widget button({VoidCallback? onTap, bool reduced = false}) => MaterialApp(
    theme: buildTheme(Brightness.dark),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
      child: child!,
    ),
    home: Scaffold(
      body: Center(
        child: SGButton.solid(label: 'Save', onTap: onTap),
      ),
    ),
  );

  double buttonScale(WidgetTester tester) =>
      tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale;

  Future<TestGesture> hold(WidgetTester tester) async {
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Save')),
    );
    await tester.pump(kPressTimeout);
    await tester.pump(const Duration(milliseconds: 100));
    return gesture;
  }

  testWidgets('a shared button shrinks while held and returns', (tester) async {
    await tester.pumpWidget(button(onTap: () {}));
    final gesture = await hold(tester);
    expect(buttonScale(tester), .96);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(buttonScale(tester), 1);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a button disabled while held returns to full size', (
    tester,
  ) async {
    await tester.pumpWidget(button(onTap: () {}));
    final gesture = await hold(tester);
    await tester.pumpWidget(button());
    expect(tester.takeException(), isNull);
    expect(buttonScale(tester), 1);
    await gesture.up();
    await tester.pumpWidget(button(onTap: () {}));
    expect(buttonScale(tester), 1);
    await tester.pumpAndSettle();
  });

  testWidgets('a workout button disabled while held returns to full size', (
    tester,
  ) async {
    Widget action(VoidCallback? onTap) => MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: Scaffold(
        body: Center(
          child: WorkoutAction(
            label: 'Save',
            color: const Color(0xFF000000),
            onTap: onTap,
            child: const Text('Save'),
          ),
        ),
      ),
    );
    await tester.pumpWidget(action(() {}));
    final gesture = await hold(tester);
    await tester.pumpWidget(action(null));
    expect(tester.takeException(), isNull);
    expect(buttonScale(tester), 1);
    await gesture.up();
    await tester.pumpWidget(action(() {}));
    expect(buttonScale(tester), 1);
    await tester.pumpAndSettle();
  });

  testWidgets('reduced motion keeps a held button still', (tester) async {
    await tester.pumpWidget(button(onTap: () {}, reduced: true));
    final gesture = await hold(tester);
    expect(buttonScale(tester), 1);
    await gesture.up();
    await tester.pumpAndSettle();
  });
}
