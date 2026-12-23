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

  const pending = Color(0xFF203040);
  const complete = Color(0xFF80A0C0);
  const cellSize = Size(40, 30);
  const halfFill = Duration(milliseconds: 125);
  final border = Border.all(color: const Color(0xFFFFFFFF), width: 2);
  final fill = find.byType(SGDoneFill);

  Widget cell(
    bool? done, {
    bool reduced = false,
    Color waiting = pending,
    Color finished = complete,
  }) => framed(
    RepaintBoundary(
      child: SizedBox.fromSize(
        size: cellSize,
        child: SGDoneFill(
          done: done,
          pending: waiting,
          complete: finished,
          border: border,
          child: const SizedBox.expand(key: ValueKey('mark')),
        ),
      ),
    ),
    reduced: reduced,
  );

  Finder fillSurface() =>
      find.descendant(of: fill, matching: find.byType(CustomPaint));

  List<Invocation> growth(WidgetTester tester) {
    final canvas = TestRecordingCanvas();
    tester.widget<CustomPaint>(fillSurface()).painter!.paint(canvas, cellSize);
    return [for (final call in canvas.invocations) call.invocation];
  }

  Invocation drawn(WidgetTester tester, Symbol member) =>
      growth(tester).singleWhere((call) => call.memberName == member);

  Color colorOf(Invocation call) =>
      (call.positionalArguments.last as Paint).color;

  double radius(WidgetTester tester) =>
      drawn(tester, #drawCircle).positionalArguments[1] as double;

  BoxDecoration resting(WidgetTester tester) =>
      tester
              .widget<DecoratedBox>(
                find.descendant(of: fill, matching: find.byType(DecoratedBox)),
              )
              .decoration
          as BoxDecoration;

  void expectPlain(WidgetTester tester, Color color) {
    expect(growth(tester), isEmpty);
    expect(
      resting(tester),
      BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(SGRadius.btn),
        border: border,
      ),
    );
    expect(tester.binding.hasScheduledFrame, isFalse);
  }

  testWidgets('a logged cell fills from its centre to its corners', (
    tester,
  ) async {
    await tester.pumpWidget(cell(false));
    expectPlain(tester, pending);
    await tester.pumpWidget(cell(true));
    expect(resting(tester).color, isNull);
    expect(resting(tester).border, border);
    final rounded = RRect.fromRectAndRadius(
      Offset.zero & cellSize,
      const Radius.circular(SGRadius.btn),
    );
    final base = drawn(tester, #drawRRect);
    expect(base.positionalArguments.first, rounded);
    expect(colorOf(base), isSameColorAs(pending));
    expect(drawn(tester, #clipRRect).positionalArguments.first, rounded);
    final circle = drawn(tester, #drawCircle);
    expect(circle.positionalArguments.first, cellSize.center(Offset.zero));
    expect(colorOf(circle), isSameColorAs(complete));
    expect(radius(tester), 0);
    await tester.pump();
    await tester.pump(halfFill);
    final corner = cellSize.center(Offset.zero).distance;
    expect(
      radius(tester),
      closeTo(corner * Curves.easeOutCubic.transform(.5), .001),
    );
    await tester.pumpAndSettle();
    expectPlain(tester, complete);
  });

  testWidgets('a filling cell repaints without layout', (tester) async {
    await tester.pumpWidget(cell(false));
    await tester.pumpWidget(cell(true));
    await tester.pump();
    await tester.pump(halfFill, EnginePhase.layout);
    final surface = tester.renderObject(fillSurface());
    expect(surface.debugNeedsPaint, isTrue);
    expect(surface.debugNeedsLayout, isFalse);
    await tester.pumpAndSettle();
  });

  testWidgets('only a newly logged cell fills', (tester) async {
    await tester.pumpWidget(cell(null));
    await tester.pumpWidget(cell(true));
    expectPlain(tester, complete);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(cell(true));
    expectPlain(tester, complete);
    const recoloured = Color(0xFF102010);
    await tester.pumpWidget(cell(true, finished: recoloured));
    expectPlain(tester, recoloured);
    await tester.pumpWidget(cell(false, reduced: true));
    await tester.pumpWidget(cell(true, reduced: true));
    expectPlain(tester, complete);
  });

  testWidgets('a cell unlogged part-way empties at once', (tester) async {
    await tester.pumpWidget(cell(false));
    await tester.pumpWidget(cell(true));
    await tester.pump();
    await tester.pump(halfFill);
    await tester.pumpWidget(cell(false));
    expect(growth(tester), isEmpty);
    expect(resting(tester).color, pending);
    await tester.pump();
    expectPlain(tester, pending);
    await tester.pumpWidget(cell(null));
    await tester.pumpWidget(cell(true));
    expectPlain(tester, complete);
  });

  testWidgets('reducing motion part-way fills at once', (tester) async {
    Widget sized(Widget child, {bool reduced = false}) => framed(
      SizedBox.fromSize(size: cellSize, child: child),
      reduced: reduced,
    );
    SGDoneFill filling(bool done) => SGDoneFill(
      done: done,
      pending: pending,
      complete: complete,
      border: border,
      child: const SizedBox.expand(),
    );
    final logged = filling(true);
    await tester.pumpWidget(sized(filling(false)));
    await tester.pumpWidget(sized(logged));
    await tester.pump();
    await tester.pump(halfFill);
    await tester.pumpWidget(sized(logged, reduced: true));
    await tester.pump();
    expectPlain(tester, complete);
  });

  testWidgets('reducing motion part-way finishes the done mark', (
    tester,
  ) async {
    Widget mark(bool done, {bool reduced = false}) => framed(
      SGDoneMark(done: done, size: 16, color: const Color(0xFFFFFFFF)),
      reduced: reduced,
    );
    double scale() => tester
        .widget<ScaleTransition>(find.byType(ScaleTransition))
        .scale
        .value;
    await tester.pumpWidget(mark(false));
    await tester.pumpWidget(mark(true));
    await tester.pump();
    await tester.pump(halfFill);
    expect(scale(), inExclusiveRange(0, 1));
    await tester.pumpWidget(mark(true, reduced: true));
    expect(scale(), 1);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a done mark unlogged part-way stops at once', (tester) async {
    Widget mark(bool? done) => framed(
      SGDoneMark(done: done, size: 16, color: const Color(0xFFFFFFFF)),
    );
    double scale() => tester
        .widget<ScaleTransition>(find.byType(ScaleTransition))
        .scale
        .value;
    for (final unlogged in [false, null]) {
      await tester.pumpWidget(mark(false));
      await tester.pumpWidget(mark(true));
      await tester.pump();
      await tester.pump(halfFill);
      await tester.pumpWidget(mark(unlogged));
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
    }
    await tester.pumpWidget(mark(true));
    expect(scale(), 1);
    expect(tester.binding.hasScheduledFrame, isFalse);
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

  Future<BuildContext> overlayHost(
    WidgetTester tester, {
    bool reduced = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
          child: child!,
        ),
        home: const Scaffold(body: SizedBox.expand()),
      ),
    );
    return tester.element(find.byType(Scaffold));
  }

  final overlays = <String, void Function(BuildContext context)>{
    'sheet': (context) => showSGSheet<void>(
      context,
      child: const SizedBox(height: 200, child: Text('Overlay')),
    ),
    'dialog': (context) =>
        showSGConfirmation(context, title: 'Overlay', confirmLabel: 'Delete'),
  };

  Animation<double> overlayProgress(WidgetTester tester) =>
      ModalRoute.of(tester.element(find.text('Overlay')))!.animation!;

  const margin = Duration(milliseconds: 10);

  final openingTimes = {'sheet': SGMotion.panel, 'dialog': SGMotion.scroll};

  for (final MapEntry(key: name, value: show) in overlays.entries) {
    testWidgets('a $name opens and closes on the shared timing', (
      tester,
    ) async {
      final context = await overlayHost(tester);
      show(context);
      await tester.pump();
      final progress = overlayProgress(tester);
      await tester.pump(openingTimes[name]! - margin);
      expect(progress.status, AnimationStatus.forward);
      await tester.pump(margin * 2);
      expect(progress.status, AnimationStatus.completed);
      Navigator.of(context).pop();
      await tester.pump();
      await tester.pump(SGMotion.scroll - margin);
      expect(progress.status, AnimationStatus.reverse);
      await tester.pump(margin * 2);
      expect(progress.status, AnimationStatus.dismissed);
      await tester.pumpAndSettle();
      expect(find.text('Overlay'), findsNothing);
    });

    testWidgets('reduced motion shows and hides a $name at once', (
      tester,
    ) async {
      final context = await overlayHost(tester, reduced: true);
      show(context);
      await tester.pump();
      expect(overlayProgress(tester).status, AnimationStatus.completed);
      Navigator.of(context).pop();
      await tester.pump();
      expect(find.text('Overlay'), findsNothing);
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  }

  final halfway = Curves.easeOutCubic.transform(.5);

  testWidgets('a sheet rises and falls along the shared curve', (tester) async {
    final context = await overlayHost(tester);
    overlays['sheet']!(context);
    await tester.pump();
    double top() => tester.getTopLeft(find.text('Overlay')).dy;
    await tester.pump(SGMotion.panel ~/ 2);
    final opening = top();
    await tester.pumpAndSettle();
    final rest = top();
    final height = tester.getSize(find.byType(BottomSheet)).height;
    expect(opening - rest, closeTo(height * (1 - halfway), .5));
    Navigator.of(context).pop();
    await tester.pump();
    await tester.pump(SGMotion.scroll ~/ 2);
    expect(top() - rest, closeTo(height * halfway, .5));
    await tester.pumpAndSettle();
  });

  testWidgets('a dialog fades in and out along the shared curve', (
    tester,
  ) async {
    final context = await overlayHost(tester);
    overlays['dialog']!(context);
    await tester.pump();
    double opacity() => tester
        .widget<FadeTransition>(
          find
              .ancestor(
                of: find.byType(AlertDialog),
                matching: find.byType(FadeTransition),
              )
              .first,
        )
        .opacity
        .value;
    await tester.pump(SGMotion.scroll ~/ 2);
    expect(opacity(), closeTo(halfway, .001));
    await tester.pumpAndSettle();
    Navigator.of(context).pop();
    await tester.pump();
    await tester.pump(SGMotion.scroll ~/ 2);
    expect(opacity(), closeTo(1 - halfway, .001));
    await tester.pumpAndSettle();
  });

  testWidgets('a sheet dragged towards closed follows the finger', (
    tester,
  ) async {
    final context = await overlayHost(tester);
    overlays['sheet']!(context);
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Overlay')),
    );
    await gesture.moveBy(const Offset(0, kTouchSlop + 1));
    await tester.pump();
    final start = tester.getTopLeft(find.text('Overlay')).dy;
    await gesture.moveBy(const Offset(0, 40));
    await tester.pump();
    expect(tester.getTopLeft(find.text('Overlay')).dy, closeTo(start + 40, .5));
    await gesture.up();
    await tester.pumpAndSettle();
  });
}
