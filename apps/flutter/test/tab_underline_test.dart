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

  Rect under(WidgetTester tester, int index) {
    final fitted = find.ancestor(
      of: find.text(names[index]),
      matching: find.byType(FittedBox),
    );
    final label = tester.renderObject<RenderBox>(
      find.ancestor(of: fitted, matching: find.byType(Padding)).first,
    );
    final origin = label.localToGlobal(
      Offset.zero,
      ancestor: tester.renderObject(underline),
    );
    return Rect.fromLTWH(origin.dx, origin.dy, label.size.width, 3);
  }

  Rect between(WidgetTester tester, double position) {
    final rect = Rect.lerp(
      under(tester, position.floor()),
      under(tester, position.ceil()),
      position - position.floor(),
    )!;
    return Rect.fromLTWH(rect.left, rect.top, rect.width, 3);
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

  testWidgets('rests under the selected label without animating', (
    tester,
  ) async {
    usePhone(tester);
    await show(tester, 2);
    expect(tester.binding.transientCallbackCount, 0);
    expect(underline, paintsUnderline(under(tester, 2)));
    tester.view.physicalSize = const Size(600, 852);
    await tester.pump();
    expect(under(tester, 2).top, 0);
    expect(underline, paintsUnderline(under(tester, 2)));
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
    expect(midway.left, greaterThan(under(tester, 0).left));
    expect(midway.left, lessThan(under(tester, 3).left));
    expect(underline, paintsUnderline(midway));
    await show(tester, 1);
    expect(underline, paintsUnderline(midway));
    await tester.pump();
    expect(underline, paintsUnderline(midway));
    await tester.pumpAndSettle();
    expect(underline, paintsUnderline(under(tester, 1)));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('reduced motion moves at once', (tester) async {
    usePhone(tester);
    await show(tester, 0, reduced: true);
    await show(tester, 3, reduced: true);
    expect(tester.binding.transientCallbackCount, 0);
    expect(underline, paintsUnderline(under(tester, 3)));
    await tester.pumpAndSettle();
    await show(tester, 1, reduced: true);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pump();
    expect(underline, paintsUnderline(under(tester, 1)));
  });

  testWidgets('turning on reduced motion finishes a glide', (tester) async {
    usePhone(tester);
    await show(tester, 0);
    await show(tester, 3);
    await tester.pump();
    await tester.pump(halfGlide);
    await show(tester, 3, reduced: true);
    expect(tester.binding.transientCallbackCount, 0);
    expect(underline, paintsUnderline(under(tester, 3)));
  });

  testWidgets('follows the labels through direction, size and text scale', (
    tester,
  ) async {
    usePhone(tester);
    await show(tester, 0, direction: TextDirection.rtl);
    expect(underline, paintsUnderline(under(tester, 0)));
    expect(under(tester, 0).left, greaterThan(393 / 2));
    tester.view.physicalSize = const Size(600, 852);
    await tester.pump();
    expect(underline, paintsUnderline(under(tester, 0)));
    final narrow = under(tester, 0).width;
    await show(tester, 0, direction: TextDirection.rtl, textScale: 1.6);
    await tester.pumpAndSettle();
    expect(under(tester, 0).width, greaterThan(narrow));
    expect(underline, paintsUnderline(under(tester, 0)));
  });
}
