import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/theme/sg_navigation.dart';
import 'package:strength_guru/widgets/day_control.dart';
import 'package:strength_guru/widgets/logging_area.dart';
import 'package:strength_guru/widgets/rest_row.dart';

import 'phone_harness.dart';

const shortMessage = SnackBar(content: Text('Import ready'));
final alert = SnackBar(
  content: const Text('CSV import failed'),
  persist: false,
  showCloseIcon: true,
  action: SnackBarAction(label: 'Review', onPressed: () {}),
);

void main() {
  Rect message(WidgetTester tester) => tester.getRect(
    find
        .descendant(of: find.byType(SnackBar), matching: find.byType(Material))
        .first,
  );

  double topOf(WidgetTester tester, Type type) =>
      tester.getRect(find.byType(type)).top;

  Future<PhoneHarness> open(
    WidgetTester tester, {
    Size size = phone,
    double textScale = 1,
    int week = 0,
    int weekday = 0,
  }) async {
    final harness = PhoneHarness(tester);
    await harness.open(
      size: size,
      textScale: textScale,
      week: week,
      weekday: weekday,
      fullApp: true,
    );
    return harness;
  }

  Future<void> show(PhoneHarness harness, [SnackBar bar = shortMessage]) async {
    harness.messenger.currentState!.showSnackBar(bar);
    await harness.settle();
  }

  for (final (name, messenger) in [
    ('the app', (PhoneHarness harness) => harness.messenger.currentState!),
    (
      'the workout',
      (PhoneHarness harness) =>
          ScaffoldMessenger.of(harness.tester.element(find.byType(DayControl))),
    ),
  ]) {
    testWidgets('a message from $name leaves set logging clear', (
      tester,
    ) async {
      final harness = await open(tester);
      messenger(harness).showSnackBar(shortMessage);
      await harness.settle();
      expect(message(tester).bottom, topOf(tester, RestRow) - 10);
      await harness.log(1);
      expect(find.text('Set 2 of 4'), findsOneWidget);
      expect(message(tester).bottom, topOf(tester, RestRow) - 10);
      await harness.close();
    });
  }

  testWidgets('a message follows a change of tab', (tester) async {
    final harness = await open(tester);
    await show(harness);
    await harness.tap(find.text('Plan'));
    expect(message(tester).bottom, topOf(tester, SGTabBar) - 10);
    await harness.tap(find.text('Workout'));
    expect(message(tester).bottom, topOf(tester, RestRow) - 10);
    await harness.close();
  });

  testWidgets('a message follows a change of day and an opened panel', (
    tester,
  ) async {
    final harness = await open(tester);
    await show(harness);
    await harness.tap(find.byTooltip('Next day'));
    expect(message(tester).bottom, topOf(tester, DayControl) - 10);
    await harness.tap(find.byTooltip('Previous day'));
    expect(message(tester).bottom, topOf(tester, RestRow) - 10);
    await harness.tap(button('Swap Dips'));
    expect(find.byType(DayControl), findsNothing);
    expect(message(tester).bottom, topOf(tester, SGTabBar) - 10);
    await harness.close();
  });

  testWidgets('the last rest day says so above the day control', (
    tester,
  ) async {
    final harness = await open(tester, week: 1, weekday: 4);
    await harness.tap(find.text('Next training day'));
    expect(find.text('No later training day in this plan.'), findsOneWidget);
    expect(message(tester).bottom, topOf(tester, DayControl) - 10);
    await harness.close();
  });

  testWidgets('a message follows the keyboard', (tester) async {
    final harness = await open(tester);
    await show(harness);
    await tester.showKeyboard(field('Reps'));
    await harness.setKeyboard(keyboard);
    expect(find.byType(DayControl), findsNothing);
    expect(message(tester).bottom, topOf(tester, RestRow) - 10);
    expect(message(tester).top, greaterThanOrEqualTo(0));
    await harness.setKeyboard(0);
    expect(message(tester).bottom, topOf(tester, RestRow) - 10);
    await harness.close();
  });

  for (final (height, bar) in [
    (keyboard, shortMessage),
    (keyboard, alert),
    (320.0, shortMessage),
    (320.0, alert),
  ]) {
    testWidgets('a $height px keyboard on a small phone keeps '
        '${bar.action == null ? 'a message' : 'an alert'} clear', (
      tester,
    ) async {
      final harness = await open(tester, size: smallPhone);
      await tester.showKeyboard(field('Reps'));
      await harness.setKeyboard(height);
      await show(harness, bar);
      final shown = message(tester);
      expect(shown.top, greaterThanOrEqualTo(0));
      expect(shown.overlaps(tester.getRect(find.byType(RestRow))), isFalse);
      expect(shown.overlaps(tester.getRect(button('Log set 1'))), isFalse);
      expect(tester.takeException(), isNull);
      await harness.close();
    });
  }

  testWidgets('a message in landscape sits above the day control', (
    tester,
  ) async {
    final harness = await open(tester, size: phone.flipped);
    await show(harness);
    expect(message(tester).bottom, topOf(tester, DayControl) - 10);
    await harness.close();
  });

  testWidgets('a message stays clear at larger text', (tester) async {
    final harness = await open(tester, textScale: 1.3);
    await show(harness);
    expect(
      message(tester).bottom,
      lessThanOrEqualTo(topOf(tester, LoggingArea)),
    );
    expect(message(tester).top, greaterThanOrEqualTo(0));
    await harness.close();
  });

  for (final width in [900.0, 1100.0]) {
    testWidgets('a message stays at the bottom at $width px', (tester) async {
      final harness = await open(tester, size: Size(width, 900));
      await show(harness);
      expect(message(tester).bottom, 890);
      harness.request(Uri(path: '/plan'));
      await harness.settle();
      expect(message(tester).bottom, 890);
      await harness.close();
    });
  }
}
