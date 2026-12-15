import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/widgets/set_row_active.dart';

void main() {
  for (final reduced in [false, true]) {
    testWidgets('Switching sets keeps one editor (reduced: $reduced)', (
      tester,
    ) async {
      int? chosen;
      var automatic = 0;
      late StateSetter refresh;
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: StatefulBuilder(
              builder: (context, update) {
                refresh = update;
                return Column(
                  children: [
                    for (var i = 0; i < 2; i++)
                      SetRowTransition(
                        animate: chosen != null,
                        highlight: i == (chosen ?? automatic)
                            ? Colors.blue
                            : null,
                        child: i == (chosen ?? automatic)
                            ? const SizedBox(
                                width: 300,
                                height: 192,
                                child: Text('Editor'),
                              )
                            : GestureDetector(
                                onTap: () => update(() => chosen = i),
                                child: SizedBox(
                                  width: 300,
                                  height: 40,
                                  child: Text('Set $i'),
                                ),
                              ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      );
      final rows = find.byType(SetRowTransition);
      double height(int i) => tester.getSize(rows.at(i)).height;
      double alpha() =>
          (tester.widget<DecoratedBox>(find.byType(DecoratedBox)).decoration
                  as BoxDecoration)
              .color!
              .a;
      expect(height(0), 200);
      expect(alpha(), 1);
      await tester.tap(find.text('Set 1'));
      await tester.pump();
      expect(find.text('Editor'), findsOneWidget);
      if (!reduced) {
        await tester.pump(const Duration(milliseconds: 60));
        expect(height(0), inExclusiveRange(40, 200));
        expect(height(1), inExclusiveRange(40, 200));
        expect(height(0) + height(1), closeTo(240, 0.01));
        expect(alpha(), inExclusiveRange(0, 1));
        await tester.tap(find.text('Set 0'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 180));
      }
      expect(find.text('Editor'), findsOneWidget);
      expect(height(chosen!), 200);
      expect(height(1 - chosen!), 40);
      expect(alpha(), 1);
      expect(tester.hasRunningAnimations, isFalse);
      refresh(() {
        automatic = 1 - chosen!;
        chosen = null;
      });
      await tester.pump();
      expect(height(automatic), 200);
      expect(height(1 - automatic), 40);
      expect(tester.hasRunningAnimations, isFalse);
    });
  }
}
