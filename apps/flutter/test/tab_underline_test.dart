import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/theme/sg_atoms.dart';
import 'package:strength_guru/theme/sg_tab_underline.dart';
import 'package:strength_guru/theme/tokens.dart';

void main() {
  const names = ['Workout', 'Plan', 'Progress', 'Profile'];
  const halfGlide = Duration(milliseconds: 75);
  final underline = find.byType(SGTabUnderline);

  Future<void> show(
    WidgetTester tester,
    int index, {
    TextDirection direction = TextDirection.ltr,
    bool reduced = false,
    double textScale = 1,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: MediaQuery(
        data: MediaQueryData(
          disableAnimations: reduced,
          textScaler: TextScaler.linear(textScale),
        ),
        child: Directionality(
          textDirection: direction,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: SGTabBar(currentIndex: index, onTabChanged: (_) {}),
          ),
        ),
      ),
    ),
  );

  Rect tab(WidgetTester tester, int index) {
    final item = find.ancestor(
      of: find.text(names[index]),
      matching: find.byType(InkWell),
    );
    final origin = tester.getTopLeft(item) - tester.getTopLeft(underline);
    return Rect.fromLTWH(origin.dx, 0, tester.getSize(item).width, 3);
  }

  Rect between(WidgetTester tester, double position) {
    final width = tab(tester, 0).width;
    return Rect.fromLTWH(position * width, 0, width, 3);
  }

  PaintPattern paintsUnderline(Rect rect) => paints
    ..rect(
      rect: rect,
      color: pal(find.byType(SGTabBar).evaluate().single).text,
    );

  void usePhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('spans the selected tab without animating', (tester) async {
    usePhone(tester);
    await show(tester, 2);
    final barWidth = tester.getSize(underline).width;
    for (var index = 0; index < names.length; index++) {
      expect(tab(tester, index).width, barWidth / names.length);
    }
    expect(tester.binding.transientCallbackCount, 0);
    expect(underline, paintsUnderline(tab(tester, 2)));
    tester.view.physicalSize = const Size(600, 852);
    await tester.pump();
    expect(tab(tester, 2).top, 0);
    expect(underline, paintsUnderline(tab(tester, 2)));
  });

  testWidgets('glides to the next tab and continues when interrupted', (
    tester,
  ) async {
    usePhone(tester);
    await show(tester, 0);
    await show(tester, 3);
    await tester.pump();
    await tester.pump(halfGlide);
    final position = 3 * Curves.easeOutCubic.transform(.5);
    final midway = between(tester, position);
    expect(midway.left, greaterThan(tab(tester, 0).left));
    expect(midway.left, lessThan(tab(tester, 3).left));
    expect(underline, paintsUnderline(midway));
    await show(tester, 1);
    expect(underline, paintsUnderline(midway));
    await tester.pump();
    expect(underline, paintsUnderline(midway));
    await tester.pumpAndSettle();
    expect(underline, paintsUnderline(tab(tester, 1)));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('reduced motion moves at once', (tester) async {
    usePhone(tester);
    await show(tester, 0, reduced: true);
    await show(tester, 3, reduced: true);
    expect(tester.binding.transientCallbackCount, 0);
    expect(underline, paintsUnderline(tab(tester, 3)));
    await tester.pumpAndSettle();
    await show(tester, 1, reduced: true);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pump();
    expect(underline, paintsUnderline(tab(tester, 1)));
  });

  testWidgets('turning on reduced motion finishes a glide', (tester) async {
    usePhone(tester);
    await show(tester, 0);
    await show(tester, 3);
    await tester.pump();
    await tester.pump(halfGlide);
    await show(tester, 3, reduced: true);
    expect(tester.binding.transientCallbackCount, 0);
    expect(underline, paintsUnderline(tab(tester, 3)));
  });

  testWidgets('follows the tabs through direction, size and text scale', (
    tester,
  ) async {
    usePhone(tester);
    await show(tester, 0, direction: TextDirection.rtl);
    expect(underline, paintsUnderline(tab(tester, 0)));
    expect(
      tab(tester, 0).left,
      greaterThan(tester.getSize(underline).width / 2),
    );
    tester.view.physicalSize = const Size(600, 852);
    await tester.pump();
    expect(underline, paintsUnderline(tab(tester, 0)));
    await show(tester, 0, direction: TextDirection.rtl, textScale: 1.6);
    await tester.pumpAndSettle();
    expect(underline, paintsUnderline(tab(tester, 0)));
  });
}
