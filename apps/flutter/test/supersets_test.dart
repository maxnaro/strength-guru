import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/models/meso_import_data.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/services/workout_day.dart';
import 'package:strength_guru/theme/app_shell.dart';
import 'package:strength_guru/widgets/day_program_editor.dart';
import 'package:strength_guru/widgets/logging_area.dart';
import 'package:strength_guru/theme/tokens.dart';
import 'package:strength_guru/widgets/plan_preview.dart';
import 'package:strength_guru/widgets/superset_sheet.dart';
import 'package:strength_guru/widgets/workout_exercise_list.dart';
import 'package:strength_guru_core/services/supersets.dart';

import 'phone_harness.dart';

ExerciseSlotWithExercise item(String id) => ExerciseSlotWithExercise(
  ExerciseSlot(id: id, mesocycleId: 'meso', exerciseId: id),
  Exercise(id: id, name: id, group: 'chest'),
);

WorkoutDay workout(
  Map<String, int> sets, {
  Supersets supersets = const [
    ['a', 'b'],
  ],
  List<(String, int)> logged = const [],
  WorkoutSet? at,
}) => WorkoutDay(
  items: [for (final id in sets.keys) item(id)],
  targets: {
    for (final MapEntry(:key, :value) in sets.entries)
      key: WeekTarget(
        mesocycleId: 'meso',
        weekIdx: 0,
        slotId: key,
        reps: List.filled(value, 10),
        rir: List.filled(value, 2),
      ),
  },
  entries: [
    for (final (order, (slot, set)) in logged.indexed)
      SetEntry(
        id: '$slot$set',
        sessionId: 'session',
        exerciseId: slot,
        slotId: slot,
        setIndex: set,
        done: true,
        loggedAt: DateTime(2026, 1, 1, 12, order),
      ),
  ],
  extraSets: const {},
  requested: at,
  supersets: supersets,
);

void main() {
  setUpAll(loadManrope);

  group('rounds', () {
    test('a round moves through the group and rests at its end', () {
      const sets = {'a': 2, 'b': 2, 'c': 1};
      final first = workout(sets);
      expect(first.activeSet, (slotId: 'a', setIndex: 0));
      expect(first.supersetStep, (
        next: (slotId: 'b', setIndex: 0),
        rests: false,
        grouped: true,
      ));
      final second = workout(sets, logged: [('a', 0)]);
      expect(second.activeSet, (slotId: 'b', setIndex: 0));
      expect(second.supersetStep, (
        next: (slotId: 'a', setIndex: 1),
        rests: true,
        grouped: true,
      ));
      final last = workout(sets, logged: [('a', 0), ('b', 0), ('a', 1)]);
      expect(last.activeSet, (slotId: 'b', setIndex: 1));
      expect(last.supersetStep, (next: null, rests: true, grouped: true));
      final after = workout(
        sets,
        logged: [('a', 0), ('b', 0), ('a', 1), ('b', 1)],
      );
      expect(after.activeSet, (slotId: 'c', setIndex: 0));
      expect(after.supersetStep, isNull);
    });

    test('an exercise with sets left continues alone', () {
      final day = workout(const {'a': 1, 'b': 3}, logged: [('a', 0), ('b', 0)]);
      expect(day.activeSet, (slotId: 'b', setIndex: 1));
      expect(day.supersetStep, (
        next: (slotId: 'b', setIndex: 2),
        rests: true,
        grouped: false,
      ));
    });

    test('the first exercise can be the one with sets left', () {
      final day = workout(const {'a': 2, 'b': 1}, logged: [('a', 0), ('b', 0)]);
      expect(day.supersetStep, (next: null, rests: true, grouped: false));
    });

    test('three exercises go round in order', () {
      const groups = [
        ['a', 'b', 'c'],
      ];
      const sets = {'a': 1, 'b': 2, 'c': 2};
      WorkoutSet? after(List<(String, int)> logged) =>
          workout(sets, supersets: groups, logged: logged).activeSet;
      expect(after([('a', 0), ('b', 0)]), (slotId: 'c', setIndex: 0));
      expect(after([('a', 0), ('b', 0), ('c', 0)]), (slotId: 'b', setIndex: 1));
    });

    test('grouping after some sets keeps alternating', () {
      final day = workout(
        const {'a': 4, 'b': 2},
        logged: [('a', 0), ('a', 1)],
        at: (slotId: 'a', setIndex: 2),
      );
      expect(day.supersetStep, (
        next: (slotId: 'b', setIndex: 0),
        rests: false,
        grouped: true,
      ));
    });

    test('grouped exercises sit together and are labelled', () {
      final day = workout(
        const {'a': 1, 'b': 1, 'c': 1},
        supersets: const [
          ['c', 'a'],
        ],
      );
      expect(day.items.map((item) => item.slot.id), ['b', 'c', 'a']);
      expect(day.supersetLabels, {'c': 'A1', 'a': 'A2'});
    });

    test('a repeated slot stays in the workout', () {
      final day = WorkoutDay(
        items: [item('a'), item('b'), item('a'), item('c')],
        targets: const {},
        entries: const [],
        extraSets: const {},
        requested: null,
        supersets: const [
          ['c', 'a'],
        ],
      );
      expect(day.items.map((item) => item.slot.id), ['b', 'a', 'c', 'a']);
    });
  });

  test('a burst of sets is stored in the order it was logged', () {
    final now = DateTime(2026, 1, 1, 12, 0, 0, 500);
    DateTime? latest;
    for (var i = 0; i < 12; i++) {
      final next = nextLogTime(latest, now);
      if (latest != null) {
        expect(next.difference(latest).inSeconds, greaterThanOrEqualTo(1));
      }
      latest = next;
    }
    final later = now.add(const Duration(minutes: 1));
    expect(nextLogTime(latest, later), later);
  });

  group('phone workout', () {
    const dips = 'Dips', press = 'Barbell Shoulder Press';
    const flyes = 'Cable Chest Flyes', raises = 'Cable Lateral Raises';

    Future<PhoneHarness> open(
      WidgetTester tester,
      List<String> grouped, {
      Size size = phone,
      double textScale = 1,
    }) async {
      final harness = PhoneHarness(tester);
      await harness.open(size: size, textScale: textScale);
      await harness.group(grouped);
      return harness;
    }

    List<String> listed(WidgetTester tester) => [
      for (final text
          in find
              .descendant(
                of: find.byType(WorkoutExerciseList),
                matching: find.byType(Text),
              )
              .evaluate())
        if ((text.widget as Text).data case final name?
            when exercises.containsKey(name))
          name,
    ];

    testWidgets('sets alternate and rest starts after the last exercise', (
      tester,
    ) async {
      final harness = await open(tester, [flyes, press]);
      await harness.choose(flyes);
      final logButton = tester.getRect(button('Log set 1'));
      expect(find.text('Next: A2 $press, no rest'), findsOneWidget);
      await harness.log(1);
      expect(exerciseMenu(press), findsOneWidget);
      expect(button('Skip rest'), findsNothing);
      expect(tester.getRect(button('Log set 1')), logButton);
      expect(find.text(compoundIdle), findsOneWidget);
      await harness.log(1);
      expect(exerciseMenu(flyes), findsOneWidget);
      expect(button('Skip rest'), findsOneWidget);
      expect(harness.restSeconds, 180);
      await harness.log(2);
      expect(button('Skip rest'), findsNothing);
      await harness.log(2);
      expect(harness.restSeconds, 180);
      await harness.log(3);
      expect(harness.restSeconds, 90);
      expect(exerciseMenu(dips), findsOneWidget);
      await harness.close();
    });

    testWidgets('an exercise can be grouped for one workout and ungrouped', (
      tester,
    ) async {
      final harness = PhoneHarness(tester);
      await harness.open();
      await harness.log(1);
      final planned = listed(tester);
      await harness.chooseAction(dips, 'Superset with…');
      await harness.tap(find.text(raises).last);
      expect(listed(tester).take(2), [dips, raises]);
      expect(find.text('A1'), findsOneWidget);
      expect(find.text('Set 2 of 4'), findsOneWidget);
      expect(savedSet(1), findsOneWidget);
      expect(
        await harness.db.getSetting(supersetsKey(harness.day.mesoId, 0)),
        isNull,
      );
      await harness.chooseAction(dips, 'Undo superset');
      expect(find.text('A1'), findsNothing);
      expect(listed(tester), planned);
      expect(savedSet(1), findsOneWidget);
      expect(await harness.db.select(harness.db.settings).get(), isEmpty);
      await harness.close();
    });

    testWidgets('cancelling an edit returns to the round', (tester) async {
      final harness = await open(tester, [dips, press]);
      await harness.log(1);
      await harness.log(1);
      expect(exerciseMenu(dips), findsOneWidget);
      await harness.log(2);
      await harness.choose(dips);
      await harness.tap(savedSet(1));
      await harness.tap(button('Cancel'));
      expect(exerciseMenu(press), findsOneWidget);
      expect(find.text('Set 2 of 2'), findsOneWidget);
      await harness.close();
    });

    testWidgets('undoing a change follows the plan again', (tester) async {
      final harness = PhoneHarness(tester);
      await harness.open();
      final slots = [
        for (final name in [dips, press, flyes, raises])
          await harness.slotOf(name),
      ];
      await harness.db.setSupersets(harness.day.mesoId, 0, [
        slots.sublist(0, 2),
        slots.sublist(2),
      ]);
      await harness.settle();
      await harness.chooseAction(dips, 'Superset with…');
      await harness.tap(find.text('Dumbbell Lateral Raises').last);
      await harness.chooseAction(dips, 'Undo superset');
      expect(
        await harness.db.getSetting(
          workoutSupersetsKey(harness.day.mesoId, 0, 0),
        ),
        isNull,
      );
      await harness.close();
    });

    testWidgets('undo ends a rejoined pair after a swap', (tester) async {
      final harness = await open(tester, [dips, press]);
      await harness.chooseAction(dips, 'Swap $dips');
      await harness.tap(find.text('Barbell Row').first);
      await harness.chooseAction('Barbell Row', 'Undo superset');
      expect(find.text('A1'), findsNothing);
      await harness.chooseAction('Barbell Row', 'Superset with…');
      await harness.tap(find.text(press).last);
      expect(find.text('A1'), findsOneWidget);
      await harness.chooseAction('Barbell Row', 'Undo superset');
      expect(find.text('A1'), findsNothing);
      await harness.close();
    });

    testWidgets('editing a finished exercise returns to the round', (
      tester,
    ) async {
      final harness = await open(tester, [press, dips]);
      await harness.choose(press);
      for (final set in [1, 1, 2, 2]) {
        await harness.log(set);
      }
      await harness.choose(press);
      await harness.tap(savedSet(1));
      await harness.tap(button('Cancel'));
      expect(exerciseMenu(dips), findsOneWidget);
      expect(find.text('Set 3 of 4'), findsOneWidget);
      await harness.close();
    });

    testWidgets('correcting a set keeps the time it was logged', (
      tester,
    ) async {
      final harness = await open(tester, [dips, press]);
      await harness.log(1);
      final loggedAt = DateTime(2026, 1, 1, 12);
      await harness.db
          .update(harness.db.setEntries)
          .write(SetEntriesCompanion(loggedAt: Value(loggedAt)));
      await harness.settle();
      await harness.choose(dips);
      await harness.tap(savedSet(1));
      await harness.save('Save set 1');
      final entry = await harness.db.select(harness.db.setEntries).getSingle();
      expect(entry.loggedAt, loggedAt);
      expect(exerciseMenu(press), findsOneWidget);
      await harness.close();
    });

    testWidgets('sets logged in the same second stay in order', (tester) async {
      final harness = await open(tester, [press, dips]);
      await harness.choose(press);
      final last = DateTime.now().add(const Duration(seconds: 3));
      await harness.log(1);
      await harness.db
          .update(harness.db.setEntries)
          .write(SetEntriesCompanion(loggedAt: Value(last)));
      await harness.settle();
      await harness.log(1);
      final entries = await harness.db.select(harness.db.setEntries).get();
      final times = [for (final entry in entries) entry.loggedAt!]..sort();
      expect(times.last.isAfter(times.first), isTrue);
      expect(
        entries.firstWhere((entry) => entry.loggedAt == times.last).slotId,
        await harness.slotOf(dips),
      );
      await harness.close();
    });

    for (final size in [phone, const Size(1200, 1000)]) {
      testWidgets('a note cannot be edited before it loads at $size', (
        tester,
      ) async {
        final stored = StreamController<String>();
        addTearDown(stored.close);
        final harness = PhoneHarness(tester)..note = stored.stream;
        await harness.open(size: size);
        Future<void> openMenu() => harness.tap(
          size == phone
              ? exerciseMenu(dips)
              : find.byType(PopupMenuButton<VoidCallback>).first,
        );
        await openMenu();
        expect(find.text('Swap $dips'), findsOneWidget);
        expect(find.text('Add note'), findsNothing);
        await tester.tapAt(const Offset(5, 5));
        stored.add('Seat 4');
        await harness.settle();
        await openMenu();
        expect(find.text('Edit note'), findsOneWidget);
        await harness.close();
      });
    }

    testWidgets('a note is saved and shown while logging', (tester) async {
      final harness = PhoneHarness(tester);
      await harness.open(size: smallPhone);
      final area = tester.getRect(find.byType(LoggingArea));
      await harness.chooseAction(dips, 'Add note');
      await tester.enterText(find.byType(TextField).last, 'Seat 4, narrow');
      await harness.tap(find.text('Save note'));
      expect(find.text('Seat 4, narrow'), findsOneWidget);
      expect(tester.getRect(find.byType(LoggingArea)), area);
      await harness.log(1);
      expect(find.text('Seat 4, narrow'), findsOneWidget);
      await harness.chooseAction(dips, 'Edit note');
      await tester.enterText(find.byType(TextField).last, ' ');
      await harness.tap(find.text('Save note'));
      expect(find.text('Seat 4, narrow'), findsNothing);
      expect(tester.takeException(), isNull);
      await harness.close();
    });

    for (final (size, scale) in [(smallPhone, 1.0), (phone, 2.0)]) {
      testWidgets('groups and notes fit $size at ${scale}x', (tester) async {
        final harness = await open(
          tester,
          [dips, press],
          size: size,
          textScale: scale,
        );
        final slot = (await harness.db.getSlotsByIds([
          await harness.slotOf(dips),
        ])).single;
        await harness.db.setSetting(
          exerciseNoteKey(slot.exerciseId),
          'Seat 4, narrow grip, elbows tucked',
        );
        await harness.settle();
        expect(find.textContaining('Seat 4'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await harness.close();
      });
    }
  });

  group('plan', () {
    late AppDatabase db;
    late Mesocycle meso;

    Future<List<String>> slots(int week) async =>
        (await db.getDayOverride(meso.id, week, 0))!.exerciseIdsCsv.split(',');
    Future<Supersets> planned() async =>
        decodeSupersets(await db.getSetting(supersetsKey(meso.id, 0)));

    Future<void> showEditor(WidgetTester tester, {bool isOpen = true}) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [dbProvider.overrideWithValue(db)],
          child: AppShell(
            home: Scaffold(
              body: SingleChildScrollView(
                child: isOpen ? DayProgramEditor(meso: meso, dayIdx: 0) : null,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> openEditor(
      WidgetTester tester, {
      List<ImportExercise>? exercises,
      Future<void> Function()? supersets,
    }) async {
      final day = trainingDay(0, const {'Dips': 2, 'Rows': 2, 'Curls': 2});
      db = AppDatabase(NativeDatabase.memory());
      addTearDown(() => unawaited(db.close()));
      meso = await db.importMesoFromPlan(
        MesoImportData(
          name: 'Block',
          numWeeks: 2,
          days: [
            exercises == null
                ? day
                : ImportDay(dayIdx: 0, label: day.label, exercises: exercises),
          ],
        ),
      );
      await supersets?.call();
      tester.view.physicalSize = const Size(393, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await showEditor(tester);
    }

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    testWidgets('a reopened day editor shows what changed meanwhile', (
      tester,
    ) async {
      await openEditor(tester);
      expect(find.text('Curls'), findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(Scaffold)),
      );
      await showEditor(tester, isOpen: false);
      final [dips, rows, _] = await slots(0);
      await db.setSupersets(
        meso.id,
        0,
        [
          [dips, rows],
        ],
        newSchedule: [dips, rows],
      );
      refreshSchedule(container);
      await tester.pumpAndSettle();
      await showEditor(tester);
      expect(find.text('Curls'), findsNothing);
      expect(find.text('A2'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('neighbours are joined and separated in the day editor', (
      tester,
    ) async {
      await openEditor(tester);
      await tap(tester, find.byTooltip('Superset Dips with Rows'));
      await tap(tester, find.byTooltip('Superset Rows with Curls'));
      expect(find.text('A3'), findsOneWidget);
      await tap(tester, find.byTooltip('Separate Dips from Rows'));
      expect(find.text('A3'), findsNothing);
      await tap(tester, find.text('Save changes'));
      await tap(tester, find.text('Overwrite'));
      expect(await planned(), [(await slots(1)).sublist(1)]);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('reordering joins or leaves a group by position', (
      tester,
    ) async {
      await openEditor(tester);
      Future<void> move(int from, int to) async {
        tester
            .widget<ReorderableListView>(find.byType(ReorderableListView))
            .onReorder!(from, to);
        await tester.pumpAndSettle();
      }

      await tap(tester, find.byTooltip('Superset Dips with Rows'));
      await move(2, 1);
      expect(find.byTooltip('Separate Dips from Curls'), findsOneWidget);
      expect(find.byTooltip('Separate Curls from Rows'), findsOneWidget);
      await tap(tester, find.byTooltip('Separate Curls from Rows'));
      expect(find.text('A2'), findsOneWidget);
      expect(find.text('A3'), findsNothing);
      await move(0, 3);
      expect(find.text('A1'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('removing an exercise ends its pair', (tester) async {
      await openEditor(tester);
      await tap(tester, find.byTooltip('Superset Dips with Rows'));
      await tap(tester, find.byTooltip('Remove Dips'));
      expect(find.text('A1'), findsNothing);
      await tap(tester, find.text('Save changes'));
      await tap(tester, find.text('Overwrite'));
      expect(await planned(), isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('saving keeps a repeated slot', (tester) async {
      final dips = trainingDay(0, const {'Dips': 2}).exercises.single;
      final rows = trainingDay(0, const {'Rows': 2}).exercises.single;
      await openEditor(tester, exercises: [dips, rows, dips]);
      await tap(tester, find.text('Save changes'));
      await tap(tester, find.text('Overwrite'));
      final saved = await slots(0);
      expect(saved, hasLength(3));
      expect(saved[2], saved[0]);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('saving keeps a superset on a moved repeated slot', (
      tester,
    ) async {
      final [dips, rows, curls] = trainingDay(0, const {
        'Dips': 2,
        'Rows': 2,
        'Curls': 2,
      }).exercises;
      late Supersets expected;
      await openEditor(
        tester,
        exercises: [dips, rows, dips, curls],
        supersets: () async {
          final [dipsId, _, _, curlsId] = await slots(0);
          expected = [
            [curlsId, dipsId],
          ];
          await db.setSupersets(meso.id, 0, expected);
        },
      );
      await tap(tester, find.text('Save changes'));
      await tap(tester, find.text('Overwrite'));
      expect(await planned(), expected);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('a repeated slot is saved in one group only', (tester) async {
      final [dips, rows, curls] = trainingDay(0, const {
        'Dips': 2,
        'Rows': 2,
        'Curls': 2,
      }).exercises;
      await openEditor(tester, exercises: [dips, rows, curls, dips]);
      await tap(tester, find.byTooltip('Superset Dips with Rows'));
      await tap(tester, find.byTooltip('Superset Curls with Dips'));
      await tap(tester, find.text('Save changes'));
      await tap(tester, find.text('Overwrite'));
      expect(await planned(), [(await slots(0)).sublist(0, 2)]);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('saving a superset drops duplicate slot ids', (tester) async {
      final dips = trainingDay(0, const {'Dips': 2}).exercises.single;
      final rows = trainingDay(0, const {'Rows': 2}).exercises.single;
      await openEditor(tester, exercises: [dips, rows, dips]);
      await tap(tester, find.byTooltip('Superset Dips with Rows'));
      await tap(tester, find.byTooltip('Superset Rows with Dips'));
      await tap(tester, find.text('Save changes'));
      await tap(tester, find.text('Overwrite'));
      final saved = await slots(0);
      expect(saved, hasLength(3));
      expect(await planned(), [
        [saved[0], saved[1]],
      ]);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets('does not offer Reset to default without confirmation', (
      tester,
    ) async {
      await openEditor(tester);
      expect(find.text('Reset to default'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  });

  testWidgets('a swapped exercise keeps its place in the group', (
    tester,
  ) async {
    final harness = PhoneHarness(tester);
    await harness.open();
    await harness.group(['Dips', 'Barbell Shoulder Press']);
    await harness.chooseAction('Dips', 'Swap Dips');
    await harness.tap(find.text('Barbell Row').first);
    expect(exerciseMenu('Barbell Row'), findsOneWidget);
    expect(
      find.text('Next: A2 Barbell Shoulder Press, no rest'),
      findsOneWidget,
    );
    await harness.close();
  });

  testWidgets('a swap for one session can later cover the rest of the plan', (
    tester,
  ) async {
    final harness = PhoneHarness(tester);
    await harness.open();
    final original = await harness.slotOf('Dips');
    Future<List<String>> schedule(int week) async =>
        (await harness.db.getDayOverride(
          harness.day.mesoId,
          week,
          0,
        ))!.exerciseIdsCsv.split(',');

    await harness.chooseAction('Dips', 'Swap Dips');
    await harness.tap(find.text('This session'));
    await harness.tap(find.text('Barbell Row').first);
    expect(await schedule(0), isNot(contains(original)));
    expect(await schedule(1), contains(original));

    await harness.chooseAction('Barbell Row', 'Swap Barbell Row');
    await harness.tap(find.text('Rest of plan'));
    await harness.tap(find.text('Dips').first);
    expect(await schedule(1), isNot(contains(original)));
    expect((await schedule(1)).first, (await schedule(0)).first);
    await harness.close();
  });

  testWidgets('the wide layout shows groups, notes and the next exercise', (
    tester,
  ) async {
    final harness = PhoneHarness(tester);
    await harness.open(size: const Size(1200, 1000));
    await harness.group(['Dips', 'Cable Lateral Raises']);
    final slot = (await harness.db.getSlotsByIds([
      await harness.slotOf('Dips'),
    ])).single;
    await harness.db.setSetting(exerciseNoteKey(slot.exerciseId), 'Seat 4');
    await harness.settle();
    expect(find.text('A1 · CHEST'), findsOneWidget);
    expect(find.text('Seat 4'), findsOneWidget);
    expect(find.text('Next: A2 Cable Lateral Raises, no rest'), findsOneWidget);
    await harness.save('Log set 1');
    expect(find.text('A2 · CHEST'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await harness.close();
  });

  testWidgets('the picker tells repeated exercises apart', (tester) async {
    final items = [item('a'), item('b'), item('b2')];
    final repeated = ExerciseSlotWithExercise(items[2].slot, items[1].exercise);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: SupersetSheet(
            exerciseName: 'a',
            items: [items[0], items[1], repeated],
            choices: [items[1], repeated],
            onChoose: (_) {},
          ),
        ),
      ),
    );
    expect(find.text('Exercise 2 in this workout'), findsOneWidget);
    expect(find.text('Exercise 3 in this workout'), findsOneWidget);
  });

  testWidgets('a shared plan preview labels its groups', (tester) async {
    final day = trainingDay(0, const {'Dips': 2, 'Curls': 2, 'Rows': 2});
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: SingleChildScrollView(
            child: PlanSessions(
              MesoImportData(
                name: 'Block',
                numWeeks: 1,
                days: [
                  ImportDay(
                    dayIdx: 0,
                    label: '',
                    exercises: day.exercises,
                    supersets: const [
                      [(name: 'Rows', slot: 0), (name: 'Dips', slot: 0)],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expect(
      find.textContaining(
        RegExp(r'^Curls: 2 × 12.*\nA1 Rows: 2 × 12.*\nA2 Dips: 2 × 12'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a shared plan preview keeps repeated exercises', (tester) async {
    final day = trainingDay(0, const {'Dips': 2});
    final repeated = day.exercises.single;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: SingleChildScrollView(
            child: PlanSessions(
              MesoImportData(
                name: 'Block',
                numWeeks: 1,
                days: [
                  ImportDay(
                    dayIdx: 0,
                    label: '',
                    exercises: [repeated, repeated],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expect(
      find.textContaining(RegExp(r'^Dips: 2 × 12.*\nDips: 2 × 12')),
      findsOneWidget,
    );
  });

  testWidgets('a shared plan preview keeps entries named with a hash', (
    tester,
  ) async {
    final base = trainingDay(0, const {'Dips': 2}).exercises.single;
    final numbered = ImportExercise(
      name: 'Dips #2',
      muscleGroup: base.muscleGroup,
      weekTargets: base.weekTargets,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: SingleChildScrollView(
            child: PlanSessions(
              MesoImportData(
                name: 'Block',
                numWeeks: 1,
                days: [
                  ImportDay(
                    dayIdx: 0,
                    label: '',
                    exercises: [numbered, base, base],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expect(
      find.textContaining(
        RegExp(r'^Dips #2: 2 × 12.*\nDips: 2 × 12.*\nDips: 2 × 12'),
      ),
      findsOneWidget,
    );
  });
}
