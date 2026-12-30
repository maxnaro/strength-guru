import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/models/meso_import_data.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/screens/meso_import_screen.dart';
import 'package:strength_guru/services/llm_service.dart';
import 'package:strength_guru_core/models/plan_advisory.dart';

class _FakeLlmService extends Fake implements LlmService {
  @override
  bool get runsInBackground => false;

  @override
  Future<void> completeImport(MesoImportData data) async {}
}

void main() {
  test('server result preserves skipped-day warnings for import review', () {
    final data = MesoImportData.fromJson({
      'name': 'Partial import',
      'numWeeks': 4,
      'days': [],
      'skippedDayLabels': ['Lower B'],
    });
    expect(data.skippedDayLabels, ['Lower B']);
  });
  group('ImportWeekTarget round-trip', () {
    test('toJson → fromJson preserves values', () {
      const original = ImportWeekTarget(
        weekIdx: 1,
        reps: [8, 8, 8],
        rir: [2, 2, 2],
      );
      final json = original.toJson();
      final restored = ImportWeekTarget.fromJson(json);
      expect(restored.weekIdx, original.weekIdx);
      expect(restored.reps, original.reps);
      expect(restored.rir, original.rir);
    });
  });

  group('ImportExercise round-trip', () {
    test('toJson → fromJson preserves values', () {
      final original = ImportExercise(
        name: 'Bench Press',
        muscleGroup: 'chest',
        weekTargets: [
          const ImportWeekTarget(weekIdx: 0, reps: [8, 8], rir: [2, 2]),
          const ImportWeekTarget(weekIdx: 1, reps: [8, 8], rir: [1, 1]),
        ],
      );
      final json = original.toJson();
      final restored = ImportExercise.fromJson(json);
      expect(restored.name, original.name);
      expect(restored.muscleGroup, original.muscleGroup);
      expect(restored.weekTargets.length, 2);
      expect(restored.weekTargets[1].rir, [1, 1]);
    });
  });

  group('ImportDay round-trip', () {
    test('toJson → fromJson preserves values', () {
      final original = ImportDay(
        dayIdx: 0,
        label: 'DAY 1',
        exercises: [
          ImportExercise(
            name: 'Squat',
            muscleGroup: 'legs',
            weekTargets: [
              const ImportWeekTarget(
                weekIdx: 0,
                reps: [5, 5, 5, 5],
                rir: [2, 2, 2, 2],
              ),
            ],
          ),
        ],
      );
      final json = original.toJson();
      final restored = ImportDay.fromJson(json);
      expect(restored.dayIdx, 0);
      expect(restored.label, 'DAY 1');
      expect(restored.exercises.first.name, 'Squat');
    });
  });

  group('MesoImportData round-trip', () {
    test('toJson → fromJson preserves full structure', () {
      final original = MesoImportData(
        name: 'Test Block',
        numWeeks: 3,
        days: [
          ImportDay(
            dayIdx: 0,
            label: 'DAY 1',
            exercises: [
              ImportExercise(
                name: 'Bench Press',
                muscleGroup: 'chest',
                weekTargets: [
                  const ImportWeekTarget(
                    weekIdx: 0,
                    reps: [8, 8, 8],
                    rir: [2, 2, 2],
                  ),
                  const ImportWeekTarget(
                    weekIdx: 1,
                    reps: [8, 8, 8],
                    rir: [1, 1, 1],
                  ),
                  const ImportWeekTarget(
                    weekIdx: 2,
                    reps: [8, 8, 8],
                    rir: [1, 1, 1],
                  ),
                ],
              ),
            ],
          ),
          ImportDay(dayIdx: 1, label: 'REST DAY', exercises: []),
        ],
      );

      final json = original.toJson();
      final restored = MesoImportData.fromJson(json);

      expect(restored.name, 'Test Block');
      expect(restored.numWeeks, 3);
      expect(restored.days.length, 2);
      expect(restored.days[0].exercises.length, 1);
      expect(restored.days[0].exercises[0].weekTargets.length, 3);
      expect(restored.days[0].exercises[0].weekTargets[1].rir, [1, 1, 1]);
      expect(restored.days[1].label, 'REST DAY');
      expect(restored.days[1].exercises, isEmpty);
    });
  });

  test(
    'fillRestDays inserts Rest days for gaps when dayIdx values are distinct',
    () {
      final data = MesoImportData(
        name: 'Sparse',
        numWeeks: 1,
        days: [
          ImportDay(dayIdx: 3, label: 'Day D', exercises: []),
          ImportDay(dayIdx: 0, label: 'Day A', exercises: []),
        ],
      );
      data.fillRestDays();
      expect(data.days.map((d) => (d.dayIdx, d.label)).toList(), [
        (0, 'Day A'),
        (1, 'Rest'),
        (2, 'Rest'),
        (3, 'Day D'),
      ]);

      final dupes = MesoImportData(
        name: 'Dupes',
        numWeeks: 1,
        days: [
          ImportDay(dayIdx: 0, label: 'First', exercises: []),
          ImportDay(dayIdx: 0, label: 'Second', exercises: []),
        ],
      );
      dupes.fillRestDays();
      expect(dupes.days, hasLength(2));
    },
  );

  testWidgets('saving a sparse plan keeps workouts on days 0 and 3', (
    tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final sparse = MesoImportData(
      name: 'Sparse plan',
      numWeeks: 1,
      days: [
        ImportDay(
          dayIdx: 0,
          label: 'Monday push',
          exercises: [
            ImportExercise(
              name: 'Bench Press',
              muscleGroup: 'chest',
              weekTargets: const [
                ImportWeekTarget(weekIdx: 0, reps: [8], rir: [2]),
              ],
            ),
          ],
        ),
        ImportDay(
          dayIdx: 3,
          label: 'Thursday pull',
          exercises: [
            ImportExercise(
              name: 'Barbell Row',
              muscleGroup: 'back',
              weekTargets: const [
                ImportWeekTarget(weekIdx: 0, reps: [10], rir: [2]),
              ],
            ),
          ],
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dbProvider.overrideWithValue(db),
          llmServiceProvider.overrideWithValue(_FakeLlmService()),
        ],
        child: MaterialApp(
          home: MesoImportScreen(dataProducer: (_) async => sparse),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save reviewed plan'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final meso = await db.getActiveMesocycle();
    expect(meso, isNotNull);
    expect(
      (await db.getDayOverride(meso!.id, 0, 0))?.exerciseIdsCsv,
      isNotEmpty,
    );
    expect((await db.getDayOverride(meso.id, 0, 1))?.exerciseIdsCsv, isEmpty);
    expect((await db.getDayOverride(meso.id, 0, 2))?.exerciseIdsCsv, isEmpty);
    expect(
      (await db.getDayOverride(meso.id, 0, 3))?.exerciseIdsCsv,
      isNotEmpty,
    );
  });

  testWidgets('an AI fix keeps days in their reviewed order', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final plan = MesoImportData(
      name: 'Block',
      numWeeks: 1,
      advisories: [
        const PlanAdvisory(
          severity: AdvisorySeverity.warn,
          scope: 'chest',
          message: 'Too little chest work',
        ),
      ],
      days: [
        for (final (index, label) in ['Push', 'Pull', 'Legs'].indexed)
          ImportDay(dayIdx: index, label: label, exercises: []),
      ],
    );
    List<String>? sent;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dbProvider.overrideWithValue(db),
          llmServiceProvider.overrideWithValue(_FakeLlmService()),
        ],
        child: MaterialApp(
          home: MesoImportScreen(
            dataProducer: (_) async => plan,
            fixProducer: (data, _, _) async {
              sent = [
                for (final day in data.days) '${day.dayIdx} ${day.label}',
              ];
              return data;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    ReorderableListView days() =>
        tester.widget(find.byType(ReorderableListView).first);
    days().onReorderItem!(0, 2);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Fix with AI'));
    await tester.tap(find.text('Fix with AI'));
    await tester.pumpAndSettle();

    expect(sent, ['0 Pull', '1 Legs', '2 Push']);
    expect(days().itemCount, 3);
  });
}
