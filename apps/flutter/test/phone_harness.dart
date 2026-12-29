import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/main.dart';
import 'package:strength_guru/models/meso_import_data.dart';
import 'package:strength_guru/models/workout_route.dart';
import 'package:strength_guru/platform/rest_presence.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/screens/log_screen.dart';
import 'package:strength_guru/services/exercise_note.dart';
import 'package:strength_guru/services/browser_sync.dart';
import 'package:strength_guru/services/guidance_dismissal.dart';
import 'package:strength_guru/services/rest_timer.dart';
import 'package:strength_guru/theme/app_shell.dart';
import 'package:strength_guru/theme/sg_navigation.dart';
import 'package:strength_guru/widgets/workout_exercise_list.dart';

const exercises = {
  'Dips': 4,
  'Barbell Shoulder Press': 2,
  'Cable Chest Flyes': 3,
  'Dumbbell Lateral Raises': 3,
  'Cable Lateral Raises': 3,
  'Cable Rear Delt Flyes': 3,
};
const phone = Size(393, 852);
const smallPhone = Size(320, 640);
const keyboard = 291.0;
const compoundIdle = 'Compound · 3:00 rest after this set';

class FakeSync extends Fake implements BrowserSync {
  @override
  final events = StreamController<void>.broadcast();
  @override
  int conflicts = 0;
  @override
  int pending = 0;
  @override
  bool connected = true;
  @override
  String? message;
  @override
  Future<List<Map<String, dynamic>>> pendingRows() async => [];
}

ImportDay trainingDay(int dayIdx, Map<String, int> sets) => ImportDay(
  dayIdx: dayIdx,
  label: 'Chest & Shoulders',
  exercises: [
    for (final MapEntry(key: name, value: count) in sets.entries)
      ImportExercise(
        name: name,
        muscleGroup: 'chest',
        weekTargets: [
          for (var week = 0; week < 2; week++)
            ImportWeekTarget(
              weekIdx: week,
              reps: List.filled(count, 12),
              rir: List.filled(count, 2),
            ),
        ],
      ),
  ],
);

class PhoneHarness {
  PhoneHarness(this.tester);

  final WidgetTester tester;
  late AppDatabase db;
  late DayKey day;
  late WorkoutRoute route;
  late StateSetter _rebuild;
  BrowserSync? sync;
  RestPresence? presence;
  Stream<String>? note;
  Object? storedRest;
  Duration Function() clockAhead = () => Duration.zero;
  final messenger = GlobalKey<ScaffoldMessengerState>();

  Future<void> open({
    Size size = phone,
    double textScale = 1,
    int week = 0,
    int weekday = 0,
    bool lastWeekLogged = false,
    Iterable<String> finished = const [],
    bool fullApp = false,
  }) async {
    db = AppDatabase(NativeDatabase.memory());
    addTearDown(() => unawaited(db.close()));
    final plan = await db.importMesoFromPlan(
      MesoImportData(
        name: 'Training',
        numWeeks: 2,
        days: [
          trainingDay(0, exercises),
          trainingDay(3, const {'Barbell Row': 2}),
        ],
      ),
    );
    final today = DateUtils.dateOnly(DateTime.now());
    await db
        .update(db.mesocycles)
        .write(
          MesocyclesCompanion(
            startDate: Value(DateUtils.addDaysToDate(today, 1 - today.weekday)),
          ),
        );
    if (lastWeekLogged) await logSet(DayKey(plan.id, 0, 0), 'Dips', 0);
    for (final exercise in finished) {
      for (var set = 0; set < exercises[exercise]!; set++) {
        await logSet(DayKey(plan.id, 0, 0), exercise, set);
      }
    }
    day = DayKey(plan.id, week, weekday);
    route = WorkoutRoute(WorkoutRoute.session(day));
    var dismissed = <String>[];
    resize(size);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dbProvider.overrideWithValue(db),
          syncClientProvider.overrideWithValue(sync),
          if (presence case final presence?)
            restPresenceProvider.overrideWithValue(presence),
          if (note case final note?)
            exerciseNoteProvider.overrideWith((ref, _) => note),
          restClockProvider.overrideWithValue(
            () => tester.binding.clock.now().add(clockAhead()),
          ),
          restTimerStoreProvider.overrideWithValue(
            RestTimerStore(
              readValue: () async => storedRest,
              writeValue: (value) async => storedRest = value,
            ),
          ),
          guidanceDismissalStoreProvider.overrideWithValue(
            GuidanceDismissalStore(
              readValue: () async => dismissed,
              writeValue: (value) async => dismissed = value,
            ),
          ),
        ],
        child: AppShell(
          messengerKey: messenger,
          home: fullApp
              ? const RootScaffold()
              : StatefulBuilder(
                  builder: (context, setState) {
                    _rebuild = setState;
                    return Scaffold(
                      body: LogScreen(route: route, onNavigate: navigate),
                      bottomNavigationBar:
                          MediaQuery.sizeOf(context).width >= 900
                          ? null
                          : SGTabBar(currentIndex: 0, onTabChanged: (_) {}),
                    );
                  },
                ),
        ),
      ),
    );
    if (fullApp) request(route.uri);
    await settle();
  }

  ProviderContainer get container =>
      ProviderScope.containerOf(tester.element(find.byType(AppShell)));

  void request(Uri uri) =>
      container.read(workoutRequestProvider.notifier).state = uri;

  void navigate(Uri uri, {bool replace = false}) =>
      _rebuild(() => route = WorkoutRoute(uri));

  (int, int) get shownDay {
    final shown = route.day(day.mesoId, 2, null)!;
    return (shown.weekIdx, shown.dayIdx);
  }

  void resize(Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
  }

  Future<void> setKeyboard(double height) async {
    tester.view.viewInsets = FakeViewPadding(bottom: height);
    await settle();
  }

  Future<String> slotOf(String exercise, [int weekday = 0]) async {
    final plan = await db.getDayOverride(day.mesoId, 0, weekday);
    final ids = plan!.exerciseIdsCsv.split(',');
    final slots = {
      for (final slot in await db.getSlotsByIds(ids)) slot.id: slot,
    };
    final names = {
      for (final row in await db.select(db.exercises).get()) row.id: row.name,
    };
    return ids.firstWhere((id) => names[slots[id]!.exerciseId] == exercise);
  }

  Future<void> group(List<String> members) async {
    final slots = [for (final name in members) await slotOf(name)];
    await db.setSupersets(day.mesoId, day.dayIdx, [slots]);
    await settle();
  }

  int? get restSeconds => container.read(restTimerProvider).value?.totalSeconds;

  Future<void> logSet(DayKey day, String exercise, int set) async {
    this.day = day;
    final slot = (await db.getSlotsByIds([await slotOf(exercise)])).single;
    final session = await db.getOrCreateSessionLog(
      day.mesoId,
      day.weekIdx,
      day.dayIdx,
    );
    await db.upsertSetEntry(
      sessionId: session.id,
      exerciseId: slot.exerciseId,
      slotId: slot.id,
      setIndex: set,
      weight: 32,
      reps: 12,
      rir: 3,
      done: true,
    );
  }

  Future<void> deleteSet(String exercise, int set) async {
    final slotId = await slotOf(exercise);
    final entry =
        await (db.select(db.setEntries)
              ..where((row) => row.slotId.equals(slotId))
              ..where((row) => row.setIndex.equals(set)))
            .getSingle();
    await db.deleteSetEntry(entry.id);
  }

  Future<void> settle() async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> tap(Finder finder) async {
    await tester.tap(finder);
    await settle();
  }

  Future<void> chooseAction(String exercise, String action) async {
    await tap(exerciseMenu(exercise));
    await tap(find.text(action));
  }

  Future<void> log(int set) => save('Log set $set');

  Future<void> save(String label) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 420)),
    );
    await tap(button(label));
  }

  Future<void> choose(String exercise) => tap(
    find.descendant(
      of: find.byType(WorkoutExerciseList),
      matching: find.text(exercise),
    ),
  );

  Offset get exerciseRow => tester.getTopLeft(
    find.descendant(
      of: find.byType(WorkoutExerciseList),
      matching: find.text('Dips'),
    ),
  );

  Future<void> close() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  }
}

Future<void> loadManrope() => (FontLoader(
  'Manrope',
)..addFont(rootBundle.load('assets/fonts/Manrope.ttf'))).load();

Finder button(String label) => find.bySemanticsLabel(label);
Finder exerciseMenu(String exercise) =>
    find.byTooltip('Exercise actions for $exercise');
Finder savedSet(int number) => find.bySemanticsLabel(RegExp('^Set $number, '));
Finder field(String label) => find.byKey(ValueKey(label));
