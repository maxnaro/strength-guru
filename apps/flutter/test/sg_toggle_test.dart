import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/theme/sg_toggle.dart';

void main() {
  for (final reduced in [false, true]) {
    testWidgets('Toggle keeps labels still (reduced motion: $reduced)', (
      tester,
    ) async {
      var selected = 0;
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: StatefulBuilder(
                builder: (context, update) => SGToggle<int>(
                  first: (0, 'Calendar'),
                  second: (1, 'Timeline'),
                  selected: selected,
                  onChanged: (value) => update(() => selected = value),
                ),
              ),
            ),
          ),
        ),
      );
      final label = find.text('Timeline');
      final face = find.descendant(
        of: find.byType(AnimatedSlide),
        matching: find.byType(DecoratedBox),
      );
      final target = tester.getCenter(label);
      final start = tester.getCenter(face);
      expect(start, tester.getCenter(find.text('Calendar')));
      await tester.tap(label);
      await tester.pump();
      expect(selected, 1);
      if (!reduced) {
        await tester.pump(const Duration(milliseconds: 60));
        expect(
          tester.getCenter(face).dx,
          inExclusiveRange(start.dx, target.dx),
        );
        expect(tester.getCenter(label), target);
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.getCenter(face), target);
      expect(tester.hasRunningAnimations, isFalse);
    });
  }
}
