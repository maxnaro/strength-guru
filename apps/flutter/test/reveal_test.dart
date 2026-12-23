import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/main.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/seed/seeder.dart';
import 'package:strength_guru/theme/app_shell.dart';
import 'package:strength_guru/theme/sg_atoms.dart';
import 'package:strength_guru/theme/sg_reveal.dart';
import 'package:strength_guru/theme/tokens.dart';

void main() {
  const background = Color(0xff102030);
  const halfFade = Duration(milliseconds: 75);
  final reveal = find.byType(SGReveal);
  var taps = 0;

  Widget revealing(
    int trigger, {
    bool reduced = false,
    Color color = background,
  }) => Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: MediaQueryData(disableAnimations: reduced),
      child: Center(
        child: SizedBox(
          width: 200,
          height: 100,
          child: SGReveal(
            trigger: trigger,
            background: color,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => taps++,
            ),
          ),
        ),
      ),
    ),
  );

  Finder coverSurface() =>
      find.descendant(of: reveal, matching: find.byType(CustomPaint)).first;

  List<(Rect, Color)> cover(WidgetTester tester) {
    final surface = coverSurface();
    final canvas = TestRecordingCanvas();
    tester
        .widget<CustomPaint>(surface)
        .foregroundPainter!
        .paint(canvas, tester.getSize(surface));
    return [
      for (final call in canvas.invocations)
        if (call.invocation.memberName == #drawRect)
          (
            call.invocation.positionalArguments[0] as Rect,
            (call.invocation.positionalArguments[1] as Paint).color,
          ),
    ];
  }

  void expectCover(WidgetTester tester, Color color, double alpha) {
    final (rect, painted) = cover(tester).single;
    expect(rect, Offset.zero & tester.getSize(reveal));
    expect(painted.withValues(alpha: 1), isSameColorAs(color));
    expect(painted.a, closeTo(alpha, .001));
  }

  double fading(double progress) => 1 - Curves.easeOutCubic.transform(progress);

  testWidgets('first build paints nothing and schedules nothing', (
    tester,
  ) async {
    await tester.pumpWidget(revealing(0));
    expect(cover(tester), isEmpty);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a changed trigger fades the background away once', (
    tester,
  ) async {
    await tester.pumpWidget(revealing(0));
    await tester.pumpWidget(revealing(1));
    expectCover(tester, background, 1);
    await tester.pump();
    await tester.pump(halfFade);
    expectCover(tester, background, fading(.5));
    await tester.pumpWidget(revealing(1));
    expectCover(tester, background, fading(.5));
    await tester.pump(halfFade);
    await tester.pumpAndSettle();
    expect(cover(tester), isEmpty);
    await tester.pumpWidget(revealing(1));
    expect(cover(tester), isEmpty);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('the cover repaints as it fades', (tester) async {
    await tester.pumpWidget(revealing(0));
    await tester.pumpWidget(revealing(1));
    await tester.pump();
    await tester.pump(halfFade, EnginePhase.layout);
    expect(tester.renderObject(coverSurface()).debugNeedsPaint, isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('a new trigger part-way covers fully again', (tester) async {
    await tester.pumpWidget(revealing(0));
    await tester.pumpWidget(revealing(1));
    await tester.pump();
    await tester.pump(halfFade);
    await tester.pumpWidget(revealing(2));
    expectCover(tester, background, 1);
    await tester.pumpAndSettle();
    expect(cover(tester), isEmpty);
  });

  testWidgets('a new background part-way keeps the progress', (tester) async {
    const replacement = Color(0xff405060);
    await tester.pumpWidget(revealing(0));
    await tester.pumpWidget(revealing(1));
    await tester.pump();
    await tester.pump(halfFade);
    await tester.pumpWidget(revealing(1, color: replacement));
    expectCover(tester, replacement, fading(.5));
    await tester.pumpAndSettle();
    expect(cover(tester), isEmpty);
  });

  testWidgets('taps reach the child while it is covered', (tester) async {
    taps = 0;
    await tester.pumpWidget(revealing(0));
    await tester.pumpWidget(revealing(1));
    expectCover(tester, background, 1);
    await tester.tap(reveal);
    expect(taps, 1);
  });

  testWidgets('reduced motion paints nothing and schedules nothing', (
    tester,
  ) async {
    await tester.pumpWidget(revealing(0, reduced: true));
    await tester.pumpWidget(revealing(1, reduced: true));
    expect(cover(tester), isEmpty);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('reducing motion part-way uncovers at once', (tester) async {
    await tester.pumpWidget(revealing(0));
    await tester.pumpWidget(revealing(1));
    await tester.pump(halfFade);
    await tester.pumpWidget(revealing(1, reduced: true));
    expect(cover(tester), isEmpty);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('the app fades between tabs but not within one', (tester) async {
    await tester.binding.setSurfaceSize(const Size(393, 852));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(NativeDatabase.memory());
    await Seeder.seedExerciseLibrary(db);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: const AppShell(home: RootScaffold()),
      ),
    );
    await tester.pumpAndSettle();
    expect(cover(tester), isEmpty);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(RootScaffold)),
    );
    container.read(workoutRequestProvider.notifier).state = Uri.parse(
      '/?w=0&d=1',
    );
    await tester.pump();
    expect(cover(tester), isEmpty);

    await tester.tap(
      find.descendant(of: find.byType(SGTabBar), matching: find.text('Plan')),
    );
    await tester.pump();
    final color = pal(tester.element(reveal)).bg;
    expectCover(tester, color, 1);
    await tester.pump(halfFade);
    expectCover(tester, color, fading(.5));
    await tester.pumpAndSettle();
    expect(cover(tester), isEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await db.close();
  });
}
