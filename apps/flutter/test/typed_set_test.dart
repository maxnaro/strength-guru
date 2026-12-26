import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'phone_harness.dart';

const _wide = Size(1100, 900);

void main() {
  String valueOf(WidgetTester tester, String label) =>
      tester.widget<TextField>(field(label)).controller!.text;

  bool hasFocus(WidgetTester tester, String label) => tester
      .state<EditableTextState>(
        find.descendant(of: field(label), matching: find.byType(EditableText)),
      )
      .widget
      .focusNode
      .hasFocus;

  for (final (name, size, save) in [
    ('phone', phone, 'Save set 2'),
    ('wide screen', _wide, 'Save changes'),
  ]) {
    group('on a $name', () {
      Future<PhoneHarness> openAtSecondSet(WidgetTester tester) async {
        final harness = PhoneHarness(tester);
        await harness.open(size: size);
        await harness.log(1);
        expect(find.text('Set 2 of 4'), findsOneWidget);
        return harness;
      }

      Future<void> receiveSet(PhoneHarness harness, int set) async {
        await harness.logSet(harness.day, 'Dips', set - 1);
        await harness.settle();
      }

      Future<int?> savedReps(PhoneHarness harness, int set) async =>
          (await harness.db.select(harness.db.setEntries).get())
              .singleWhere((entry) => entry.setIndex == set - 1)
              .reps;

      testWidgets('a typed set stays when another device saves it', (
        tester,
      ) async {
        final harness = await openAtSecondSet(tester);
        final route = harness.route;
        await tester.showKeyboard(field('Reps'));
        tester.testTextInput.enterText('7');
        await harness.settle();
        await receiveSet(harness, 2);

        expect(find.text('Edit set 2'), findsOneWidget);
        expect(button(save), findsOneWidget);
        expect(valueOf(tester, 'Reps'), '7');
        expect(hasFocus(tester, 'Reps'), isTrue);
        expect(tester.testTextInput.isVisible, isTrue);
        expect(identical(harness.route, route), isTrue);
        expect(await savedReps(harness, 2), 12);

        await harness.save(save);
        expect(await savedReps(harness, 2), 7);
        expect(find.text('Set 3 of 4'), findsOneWidget);
        await harness.close();
      });

      testWidgets('an untouched form moves on when its set arrives', (
        tester,
      ) async {
        final harness = await openAtSecondSet(tester);
        await tester.showKeyboard(field('Reps'));
        await harness.settle();
        await receiveSet(harness, 2);
        expect(find.text('Set 3 of 4'), findsOneWidget);
        await harness.close();
      });

      testWidgets('logging a typed set moves on and pins nothing', (
        tester,
      ) async {
        final harness = await openAtSecondSet(tester);
        await tester.enterText(field('Reps'), '7');
        await harness.log(2);
        expect(await savedReps(harness, 2), 7);
        expect(find.text('Set 3 of 4'), findsOneWidget);
        await receiveSet(harness, 3);
        expect(find.text('Set 4 of 4'), findsOneWidget);
        await harness.close();
      });

      testWidgets('values typed back to the start still move on', (
        tester,
      ) async {
        final harness = await openAtSecondSet(tester);
        final start = valueOf(tester, 'Reps');
        await tester.enterText(field('Reps'), '7');
        await harness.settle();
        await tester.enterText(field('Reps'), start);
        await harness.log(2);
        expect(find.text('Set 3 of 4'), findsOneWidget);
        await harness.close();
      });

      testWidgets('a typed set is still there after a day change', (
        tester,
      ) async {
        final harness = await openAtSecondSet(tester);
        final day = harness.route.uri;
        await tester.enterText(field('Reps'), '7');
        await harness.settle();
        harness.navigate(Uri.parse('/?w=0&d=3'));
        await harness.settle();
        await receiveSet(harness, 2);
        harness.navigate(day);
        await harness.settle();
        expect(find.text('Edit set 2'), findsOneWidget);
        expect(valueOf(tester, 'Reps'), '7');
        await harness.close();
      });

      testWidgets('cancelling a typed set that arrived moves on', (
        tester,
      ) async {
        final harness = await openAtSecondSet(tester);
        await tester.enterText(field('Reps'), '7');
        await harness.settle();
        await receiveSet(harness, 2);
        await harness.tap(find.text('Cancel'));
        expect(find.text('Set 3 of 4'), findsOneWidget);
        expect(await savedReps(harness, 2), 12);
        await harness.close();
      });

      testWidgets('a typed set never shows as an edit while it is saved', (
        tester,
      ) async {
        final harness = await openAtSecondSet(tester);
        await tester.enterText(field('Reps'), '7');
        await harness.settle();
        final db = harness.db;
        db.mutationDispatcher = (_, _) async {
          db.mutationDispatcher = null;
          await harness.logSet(harness.day, 'Dips', 1);
          return Completer<Object?>().future;
        };
        await harness.log(2);
        expect(find.text('Set 3 of 4'), findsOneWidget);
        await harness.close();
      });

      testWidgets('a set that cannot be saved stays typed', (tester) async {
        final harness = await openAtSecondSet(tester);
        await tester.enterText(field('Reps'), '7');
        await harness.settle();
        harness.db.mutationDispatcher = (_, _) async =>
            throw StateError('full');
        await harness.log(2);
        harness.db.mutationDispatcher = null;
        expect(find.textContaining('full'), findsOneWidget);
        await receiveSet(harness, 2);
        expect(find.text('Edit set 2'), findsOneWidget);
        expect(valueOf(tester, 'Reps'), '7');
        await harness.close();
      });
    });
  }
}
