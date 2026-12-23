import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/theme/sg_atoms.dart';
import 'package:strength_guru/theme/sg_rolling_number.dart';
import 'package:strength_guru/theme/tokens.dart';

void main() {
  const halfRoll = Duration(milliseconds: 75);
  final rolling = find.byType(SGRollingNumber);

  Widget number(num? value, {bool reduced = false, bool rolls = true}) =>
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: Center(
            child: SGRollingNumber(
              value: value,
              text: value?.toString() ?? '—',
              rolls: rolls,
              style: const TextStyle(fontSize: 20),
            ),
          ),
        ),
      );

  double top(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dy;

  Future<void> halfway(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(halfRoll);
  }

  void expectStill(WidgetTester tester, String text) {
    expect(find.byType(Text), findsOneWidget);
    expect(top(tester, text), tester.getTopLeft(rolling).dy);
    expect(tester.binding.transientCallbackCount, 0);
  }

  Clip clip(WidgetTester tester) =>
      tester.widget<ClipRect>(find.byType(ClipRect)).clipBehavior;

  testWidgets('the first number is still and unclipped', (tester) async {
    await tester.pumpWidget(number(7));
    expectStill(tester, '7');
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(clip(tester), Clip.none);
  });

  for (final (name, next, direction) in [
    ('raising rolls up', 8, 1),
    ('lowering rolls down', 6, -1),
  ]) {
    testWidgets(name, (tester) async {
      await tester.pumpWidget(number(7));
      final rest = top(tester, '7');
      final height = tester.getSize(rolling).height;
      await tester.pumpWidget(number(next));
      expect(top(tester, '$next'), rest + direction * height);
      expect(top(tester, '7'), rest);
      await halfway(tester);
      final travelled = Curves.easeOutCubic.transform(.5) * height;
      expect(
        top(tester, '$next'),
        moreOrLessEquals(rest + direction * (height - travelled)),
      );
      expect(top(tester, '7'), moreOrLessEquals(rest - direction * travelled));
      expect(clip(tester), Clip.hardEdge);
      await tester.pumpAndSettle();
      expectStill(tester, '$next');
      expect(clip(tester), Clip.none);
    });
  }

  testWidgets('quick changes end on the last number', (tester) async {
    await tester.pumpWidget(number(7));
    for (final value in [8, 9, 10]) {
      await tester.pumpWidget(number(value));
      await tester.pump(const Duration(milliseconds: 30));
      expect(find.text('${value - 2}'), findsNothing);
    }
    await tester.pumpAndSettle();
    expectStill(tester, '10');
  });

  testWidgets('rebuilding the same number does not restart the roll', (
    tester,
  ) async {
    await tester.pumpWidget(number(7));
    await tester.pumpWidget(number(8));
    await halfway(tester);
    final midway = top(tester, '8');
    await tester.pumpWidget(number(8));
    expect(top(tester, '8'), midway);
    await tester.pump(halfRoll);
    await tester.pump(const Duration(milliseconds: 1));
    expectStill(tester, '8');
  });

  testWidgets('a missing number swaps at once', (tester) async {
    await tester.pumpWidget(number(null));
    await tester.pumpWidget(number(7));
    expectStill(tester, '7');
    await tester.pumpWidget(number(8));
    await halfway(tester);
    await tester.pumpWidget(number(null));
    expectStill(tester, '—');
  });

  testWidgets('a number that does not roll swaps at once', (tester) async {
    await tester.pumpWidget(number(7));
    await tester.pumpWidget(number(8, rolls: false));
    expectStill(tester, '8');
    await tester.pumpWidget(number(9));
    await halfway(tester);
    await tester.pumpWidget(number(12, rolls: false));
    expectStill(tester, '12');
  });

  testWidgets('reduced motion swaps at once', (tester) async {
    await tester.pumpWidget(number(7, reduced: true));
    await tester.pumpWidget(number(8, reduced: true));
    expectStill(tester, '8');
    await tester.pumpWidget(number(9));
    await halfway(tester);
    await tester.pumpWidget(number(9, reduced: true));
    expectStill(tester, '9');
  });

  testWidgets('the outgoing number is silent and takes no space', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(number(100));
    final wide = tester.getSize(find.text('100')).width;
    await tester.pumpWidget(number(9));
    await halfway(tester);
    expect(find.bySemanticsLabel('9'), findsOneWidget);
    expect(find.bySemanticsLabel('100'), findsNothing);
    expect(tester.getSize(rolling), tester.getSize(find.text('9')));
    expect(tester.getSize(find.text('100')).width, wide);
    expect(tester.getCenter(find.text('100')).dx, tester.getCenter(rolling).dx);
    await tester.pumpAndSettle();
    semantics.dispose();
  });

  testWidgets('a wider outgoing number is clipped only above and below', (
    tester,
  ) async {
    await tester.pumpWidget(number(10));
    await tester.pumpWidget(number(9));
    await halfway(tester);
    final clipRect = tester.widget<ClipRect>(find.byType(ClipRect));
    final box = tester.getRect(rolling);
    final visible = clipRect.clipper!.getClip(box.size).shift(box.topLeft);
    final outgoing = tester.getRect(find.text('10'));
    expect(outgoing.width, greaterThan(box.width));
    expect(visible.left, lessThanOrEqualTo(outgoing.left));
    expect(visible.right, greaterThanOrEqualTo(outgoing.right));
    expect(visible.top, box.top);
    expect(visible.height, tester.getSize(find.text('9')).height);
    await tester.pumpAndSettle();
  });

  group('stepper', () {
    late int value;
    late StateSetter update;

    Future<void> showStepper(WidgetTester tester) {
      value = 7;
      return tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                update = setState;
                return SGStepper(
                  value: value,
                  min: 0,
                  max: 20,
                  step: 1,
                  onChanged: (next) => setState(() => value = next.toInt()),
                );
              },
            ),
          ),
        ),
      );
    }

    Future<void> setFromOutside(WidgetTester tester, int next) async {
      update(() => value = next);
      await tester.pump();
    }

    void expectSwapped(WidgetTester tester, String from, String to) {
      expect(find.text(from), findsNothing);
      expect(find.text(to), findsOneWidget);
      expect(tester.getTopLeft(find.text(to)), tester.getTopLeft(rolling));
    }

    testWidgets('rolls a value the user stepped', (tester) async {
      await showStepper(tester);
      await tester.tap(find.byIcon(Icons.add));
      await halfway(tester);
      expect(find.text('7'), findsOneWidget);
      expect(find.text('8'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('7'), findsNothing);
      expect(find.text('8'), findsOneWidget);
    });

    testWidgets('rolls a value the user typed', (tester) async {
      await showStepper(tester);
      await tester.tap(find.text('7'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), '12');
      await tester.tap(find.text('OK'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      expect(
        find.descendant(of: rolling, matching: find.byType(Text)),
        findsNWidgets(2),
      );
      await tester.pumpAndSettle();
    });

    testWidgets('shows an outside change at once', (tester) async {
      await showStepper(tester);
      await setFromOutside(tester, 9);
      expectSwapped(tester, '7', '9');
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('forgets a stepped value once it has arrived', (tester) async {
      await showStepper(tester);
      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();
      await setFromOutside(tester, 3);
      expectSwapped(tester, '8', '3');
      await setFromOutside(tester, 8);
      expectSwapped(tester, '3', '8');
    });
  });
}
