import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/services/workout_layout.dart';
import 'package:strength_guru/theme/sg_motion.dart';
import 'package:strength_guru/theme/tokens.dart';
import 'package:strength_guru/widgets/saved_sets_row.dart';

SetEntry savedSet(
  int index, {
  double? weight = 32,
  int reps = 12,
  int? rir = 2,
  String slotId = 'slot',
  bool done = true,
}) => SetEntry(
  id: '$slotId-$index',
  sessionId: 'session',
  exerciseId: 'press',
  slotId: slotId,
  setIndex: index,
  weight: weight,
  reps: reps,
  rir: rir,
  done: done,
);

List<SetEntry> sets(int count) => [
  for (var i = 0; i < count; i++) savedSet(i, reps: 20 - i),
];

class RowHarness {
  RowHarness(this.tester);

  final WidgetTester tester;
  final edited = <int>[];
  final pages = PageController(initialPage: 1);
  List<SetEntry> entries = [];
  Map<String, SetSync> pending = {};
  int? editingIndex;
  bool perHand = false;
  SavedSetCue? savedSet;
  double width = 393;
  double scale = 1;
  bool reduced = false;

  Future<void> show() {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: reduced,
          ),
          child: child!,
        ),
        home: Scaffold(
          body: PageView(
            controller: pages,
            children: [
              const SizedBox(),
              Align(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: workoutInset(width),
                  ),
                  child: row(),
                ),
              ),
              const SizedBox(),
            ],
          ),
        ),
      ),
    );
  }

  SavedSetsRow row() => SavedSetsRow(
    entries: entries,
    pending: pending,
    editingIndex: editingIndex,
    perHand: perHand,
    savedSet: savedSet,
    onEdit: edited.add,
  );

  Rect get rect => tester.getRect(find.byType(SavedSetsRow));

  Rect cell(int index) => tester.getRect(cellFinder(index));

  Finder cellFinder(int index) => find.byWidgetPredicate(
    (widget) =>
        widget is Semantics &&
        (widget.properties.label?.startsWith('Set ${index + 1},') ?? false),
  );

  bool shows(int index) {
    final cell = this.cell(index);
    return cell.left >= rect.left - .01 && cell.right <= rect.right + .01;
  }
}

void main() {
  setUpAll(() async {
    final manrope = FontLoader('Manrope')
      ..addFont(rootBundle.load('assets/fonts/Manrope.ttf'));
    await manrope.load();
  });

  for (final width in [320.0, 393.0]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('keeps its height and its text at $width px and $scale', (
        tester,
      ) async {
        final harness = RowHarness(tester)
          ..width = width
          ..scale = scale
          ..perHand = true
          ..pending = {
            for (var i = 0; i < 7; i++) 'set:session:slot:$i': SetSync.conflict,
          };
        for (final count in [0, 1, 3, 7]) {
          harness.entries = [
            for (var i = 0; i < count; i++) savedSet(i, weight: 102.5),
          ];
          await harness.show();
          await tester.pumpAndSettle();
          expect(harness.rect.height, moreOrLessEquals(44 * scale));
          expect(harness.rect.width, width - 2 * workoutInset(width));
          for (final element
              in find
                  .descendant(
                    of: find.byType(SavedSetsRow),
                    matching: find.byWidgetPredicate(
                      (widget) => widget is RichText && widget.maxLines != null,
                    ),
                  )
                  .evaluate()) {
            final paragraph = element.renderObject! as RenderParagraph;
            expect(
              paragraph.didExceedMaxLines,
              isFalse,
              reason: '$count: ${paragraph.text.toPlainText()}',
            );
            expect(paragraph.size.height, lessThanOrEqualTo(44 * scale));
          }
          expect(tester.takeException(), isNull);
        }
      });
    }
  }

  testWidgets('says when nothing is saved', (tester) async {
    final harness = RowHarness(tester)..entries = [savedSet(0, done: false)];
    await harness.show();
    expect(find.text('No sets saved yet'), findsOneWidget);
    expect(find.text('Edit'), findsNothing);
  });

  testWidgets('one set fills the row', (tester) async {
    final harness = RowHarness(tester)..entries = [savedSet(0)];
    await harness.show();
    expect(find.text('Set 1'), findsOneWidget);
    expect(find.text('32 kg × 12 · 2 RIR'), findsOneWidget);
    expect(harness.cell(0), harness.rect);
    await tester.tap(find.text('Edit'));
    expect(harness.edited, [0]);
  });

  testWidgets('several sets share the row equally', (tester) async {
    final harness = RowHarness(tester)
      ..entries = [
        savedSet(2, reps: 11),
        savedSet(0),
        savedSet(1, weight: null),
      ];
    await harness.show();
    expect(find.text('32 × 12'), findsOneWidget);
    expect(find.text('12 reps'), findsOneWidget);
    expect(find.text('32 × 11'), findsOneWidget);
    expect(find.text('Edit'), findsNothing);
    final cells = [for (var i = 0; i < 3; i++) harness.cell(i)];
    expect(cells.first.left, moreOrLessEquals(harness.rect.left));
    expect(cells.last.right, moreOrLessEquals(harness.rect.right));
    expect(cells[1].width, moreOrLessEquals(cells[0].width));
    expect(cells[1].left, greaterThan(cells[0].right));
    await tester.tap(find.text('32 × 11'));
    expect(harness.edited, [2]);
  });

  testWidgets('four ordinary sets fit a phone without scrolling', (
    tester,
  ) async {
    final harness = RowHarness(tester)..entries = sets(4);
    await harness.show();
    expect([for (var i = 0; i < 4; i++) harness.shows(i)], everyElement(true));
  });

  testWidgets('many sets start at the newest and never turn the page', (
    tester,
  ) async {
    final harness = RowHarness(tester)..entries = sets(7);
    await harness.show();
    expect(tester.hasRunningAnimations, isFalse);
    expect(harness.shows(6), isTrue);
    expect(harness.shows(0), isFalse);
    expect(harness.cell(6).width, greaterThanOrEqualTo(44));

    for (final distance in [-300.0, 300.0, 300.0, 300.0]) {
      await tester.dragFrom(harness.rect.center, Offset(distance, 0));
      await tester.pumpAndSettle();
      expect(harness.pages.page, 1);
    }
    expect(harness.shows(0), isTrue);
    await tester.tap(find.text('32 × 20'));
    expect(harness.edited, [0]);
  });

  testWidgets('dragging cells that all fit never turns the page', (
    tester,
  ) async {
    final harness = RowHarness(tester)..entries = sets(2);
    await harness.show();
    for (final distance in [-300.0, 300.0]) {
      await tester.dragFrom(harness.rect.center, Offset(distance, 0));
      await tester.pumpAndSettle();
      expect(harness.pages.page, 1);
    }
  });

  for (final reduced in [false, true]) {
    testWidgets('a new set scrolls into view (reduced motion: $reduced)', (
      tester,
    ) async {
      final harness = RowHarness(tester)
        ..reduced = reduced
        ..entries = sets(7);
      await harness.show();
      await tester.dragFrom(harness.rect.center, const Offset(900, 0));
      await tester.pumpAndSettle();
      expect(harness.shows(6), isFalse);
      await harness.show();
      await tester.pumpAndSettle();
      expect(harness.shows(6), isFalse);
      harness.entries = sets(8);
      await harness.show();
      await tester.pump();
      expect(tester.hasRunningAnimations, !reduced);
      await tester.pumpAndSettle();
      expect(harness.shows(7), isTrue);

      harness.entries = [
        for (final i in [1, 2, 3, 4, 5, 6, 7]) savedSet(i),
      ];
      await harness.show();
      await tester.pumpAndSettle();
      harness.entries = sets(8);
      await harness.show();
      await tester.pumpAndSettle();
      expect(harness.shows(0), isTrue);
    });
  }

  testWidgets('another exercise starts at its newest set', (tester) async {
    final harness = RowHarness(tester)..entries = sets(7);
    await harness.show();
    await tester.dragFrom(harness.rect.center, const Offset(900, 0));
    await tester.pumpAndSettle();
    harness.entries = [for (var i = 0; i < 7; i++) savedSet(i, slotId: 'next')];
    await harness.show();
    expect(tester.hasRunningAnimations, isFalse);
    expect(harness.shows(6), isTrue);
  });

  testWidgets('screen readers hear the whole set', (tester) async {
    final semantics = tester.ensureSemantics();
    final harness = RowHarness(tester)
      ..entries = [savedSet(0, reps: 1, rir: null), savedSet(1), savedSet(2)]
      ..editingIndex = 2
      ..pending = {
        'set:session:slot:1': SetSync.queued,
        'set:session:slot:2': SetSync.conflict,
      };
    await harness.show();
    SemanticsNode cell(String label) =>
        tester.getSemantics(find.bySemanticsLabel(label));
    expect(
      cell('Set 1, 32 kilograms, 1 rep. Edit.'),
      isSemantics(isButton: true, isSelected: false, hasTapAction: true),
    );
    expect(
      cell('Set 2, 32 kilograms, 12 reps, 2 RIR, pending. Edit.'),
      isSemantics(isButton: true, isSelected: false),
    );
    expect(
      cell('Set 3, 32 kilograms, 12 reps, 2 RIR, needs review. Edit.'),
      isSemantics(isButton: true, isSelected: true),
    );
    harness
      ..perHand = true
      ..entries = [savedSet(0, weight: 27.5)];
    await harness.show();
    expect(find.text('27.5 kg/hand × 12 · 2 RIR'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        'Set 1, 27.5 kilograms per hand, 12 reps, 2 RIR. Edit.',
      ),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('sync marks differ and do not resize the cells', (tester) async {
    final harness = RowHarness(tester)..entries = sets(4);
    await harness.show();
    final before = [for (var i = 0; i < 4; i++) harness.cell(i)];
    IconData mark(int index) => tester
        .widgetList<Icon>(
          find.descendant(
            of: harness.cellFinder(index),
            matching: find.byType(Icon),
          ),
        )
        .map((icon) => icon.icon!)
        .singleWhere((icon) => icon != SGIcons.check);
    harness.pending = {
      'set:session:slot:0': SetSync.queued,
      'set:session:slot:1': SetSync.conflict,
    };
    await harness.show();
    expect(mark(0), isNot(mark(1)));
    expect([for (var i = 0; i < 4; i++) harness.cell(i)], before);
    harness.entries = sets(1);
    await harness.show();
    expect(mark(0), SetSync.queued.icon);
  });

  testWidgets('saving draws the check on that cell only', (tester) async {
    final harness = RowHarness(tester)..entries = sets(2);
    await harness.show();
    expect(tester.hasRunningAnimations, isFalse);
    double revealed(int index) {
      final clip = tester.widget<ClipRect>(
        find.descendant(
          of: find.descendant(
            of: harness.cellFinder(index),
            matching: find.byType(SGDrawnCheck),
          ),
          matching: find.byType(ClipRect),
        ),
      );
      return clip.clipper!.getClip(const Size(1, 1)).width;
    }

    harness
      ..entries = sets(3)
      ..savedSet = (setIndex: 2, cue: SGCue(), check: SGCue());
    await harness.show();
    await tester.pump(const Duration(milliseconds: 60));
    expect(revealed(2), inExclusiveRange(0, 1));
    expect([revealed(0), revealed(1)], [1, 1]);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(revealed(2), 1);
    await harness.show();
    expect(tester.hasRunningAnimations, isFalse);
  });

  for (final width in [320.0, 360.0, 393.0, 430.0, 600.0, 852.0]) {
    for (final scale in [1.0, 1.3, 1.5, 2.0]) {
      testWidgets('hints at older sets at $width px and $scale', (
        tester,
      ) async {
        final harness = RowHarness(tester)
          ..width = width
          ..scale = scale;
        var scrolled = 0;
        for (var count = 2; count <= 20; count++) {
          harness.entries = [
            for (var i = 0; i < count; i++) savedSet(i, weight: 102.5),
          ];
          await harness.show();
          if (harness.shows(0)) continue;
          scrolled++;
          expect(harness.shows(count - 1), isTrue);
          final slices = [
            for (var i = 0; i < count; i++)
              if (harness.cell(i).left < harness.rect.left - .01)
                harness.cell(i).right - harness.rect.left,
          ];
          expect(slices.last, greaterThanOrEqualTo(12), reason: '$count sets');
          await tester.pumpWidget(const SizedBox());
        }
        expect(scrolled, greaterThan(0));
      });
    }
  }

  for (final reduced in [false, true]) {
    testWidgets('shows the set being edited (reduced motion: $reduced)', (
      tester,
    ) async {
      final harness = RowHarness(tester)
        ..reduced = reduced
        ..entries = sets(8);
      await harness.show();
      final resting = harness.cell(7);
      harness.editingIndex = 7;
      await harness.show();
      await tester.pumpAndSettle();
      expect(harness.cell(7), resting);

      harness.editingIndex = 0;
      await harness.show();
      await tester.pump();
      expect(tester.hasRunningAnimations, !reduced);
      await tester.pumpAndSettle();
      expect(harness.shows(0), isTrue);

      harness.editingIndex = 7;
      await harness.show();
      await tester.pumpAndSettle();
      expect(harness.shows(7), isTrue);
    });
  }

  testWidgets('opens on the set being edited without animating', (
    tester,
  ) async {
    final harness = RowHarness(tester)
      ..entries = sets(8)
      ..editingIndex = 0;
    await harness.show();
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
    expect(harness.shows(0), isTrue);
  });

  double drop(WidgetTester tester, Finder cell) => tester
      .widget<Transform>(
        find
            .descendant(
              of: find.ancestor(of: cell, matching: find.byType(SGCueMotion)),
              matching: find.byType(Transform),
            )
            .first,
      )
      .transform
      .getTranslation()
      .y;

  testWidgets('a highlight stays with its own exercise', (tester) async {
    final harness = RowHarness(tester);
    await harness.show();
    harness
      ..entries = sets(1)
      ..savedSet = (setIndex: 0, cue: SGCue(), check: SGCue());
    await harness.show();
    await tester.pump(const Duration(milliseconds: 40));
    expect(drop(tester, harness.cellFinder(0)), lessThan(0));

    harness
      ..entries = [savedSet(0, slotId: 'next')]
      ..savedSet = null;
    await harness.show();
    expect(drop(tester, harness.cellFinder(0)), 0);
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pumpAndSettle();
  });

  for (final count in [1, 3]) {
    testWidgets('only the saved one of $count settles, and only once', (
      tester,
    ) async {
      final harness = RowHarness(tester)..entries = sets(count - 1);
      await harness.show();
      final cue = (setIndex: count - 1, cue: SGCue(), check: SGCue());
      harness
        ..entries = sets(count)
        ..savedSet = cue;
      await harness.show();
      await tester.pump(const Duration(milliseconds: 40));
      for (var i = 0; i < count; i++) {
        expect(
          drop(tester, harness.cellFinder(i)),
          i == count - 1 ? lessThan(0) : 0,
        );
      }
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      harness
        ..entries = [for (var i = 0; i < count; i++) savedSet(i, slotId: 'b')]
        ..savedSet = null;
      await harness.show();
      harness
        ..entries = sets(count)
        ..savedSet = cue;
      await harness.show();
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.hasRunningAnimations, isFalse);
      for (var i = 0; i < count; i++) {
        expect(drop(tester, harness.cellFinder(i)), 0);
      }
    });
  }
}
