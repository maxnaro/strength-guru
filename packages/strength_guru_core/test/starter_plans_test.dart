import 'package:drift/native.dart';
import 'package:strength_guru_core/data/starter_plans.dart';
import 'package:strength_guru_core/db/database.dart';
import 'package:strength_guru_core/db/default_exercises.dart';
import 'package:strength_guru_core/db/queries.dart';
import 'package:strength_guru_core/models/meso_import_data.dart';
import 'package:strength_guru_core/models/plan_advisory.dart';
import 'package:strength_guru_core/models/starter_plan.dart';
import 'package:strength_guru_core/seed/seeder.dart';
import 'package:strength_guru_core/services/llm_service.dart';
import 'package:strength_guru_core/services/volume_validator.dart';
import 'package:test/test.dart';

void main() {
  final library = <String, String>{};
  for (final exercise in kAllDefaultExercises) {
    library.putIfAbsent(exercise.name, () => exercise.group);
  }

  test('covers every goal from two to five days and limited equipment', () {
    for (final goal in StarterGoal.values) {
      for (var days = 2; days <= 5; days++) {
        expect(
          starterPlans.where((p) => p.goal == goal && p.daysPerWeek == days),
          isNotEmpty,
          reason: '${goal.name} on $days days',
        );
      }
    }
    expect(
      starterPlans.where((p) => p.equipment.join() == 'Dumbbells'),
      isNotEmpty,
    );
    expect(
      starterPlans.where(
        (p) =>
            p.equipment.join(',') == 'Body weight,Pull-up bar,Chair or bench',
      ),
      isNotEmpty,
    );
    expect(
      starterPlans.map((p) => p.id).toSet(),
      hasLength(starterPlans.length),
    );
    expect(() => starterPlans.add(starterPlans.first), throwsUnsupportedError);
  });

  for (final plan in starterPlans) {
    group(plan.id, () {
      final data = plan.build();

      test('uses library exercises and groups', () {
        for (final day in data.days) {
          final names = day.exercises.map((e) => e.name).toList();
          expect(names.toSet(), hasLength(names.length));
          for (final exercise in day.exercises) {
            expect(
              library[exercise.name],
              exercise.muscleGroup,
              reason: exercise.name,
            );
          }
        }
      });

      test('gives repeated exercises the same targets', () {
        final targets = <String, String>{};
        for (final day in data.days) {
          for (final exercise in day.exercises) {
            final encoded = '${exercise.toJson()}';
            expect(
              targets.putIfAbsent(exercise.name, () => encoded),
              encoded,
              reason: exercise.name,
            );
          }
        }
      });

      test('schedules its days and ends with an easier week', () {
        expect(data.days, hasLength(plan.daysPerWeek));
        final weekdays = data.days.map((d) => d.dayIdx).toList();
        expect(weekdays.toSet(), hasLength(plan.daysPerWeek));
        expect(weekdays.every((d) => d >= 0 && d < 7), isTrue);
        expect(data.numWeeks, anyOf(5, 6));
        expect(data.deloadWeeks, {data.numWeeks - 1});
        for (final day in data.days) {
          for (final exercise in day.exercises) {
            expect(
              exercise.weekTargets.map((t) => t.weekIdx),
              List.generate(data.numWeeks, (w) => w),
            );
            for (final target in exercise.weekTargets) {
              expect(target.reps.length, target.rir.length);
              expect(target.reps, isNotEmpty);
            }
            final hardest = exercise.weekTargets[data.numWeeks - 2];
            final deload = exercise.weekTargets.last;
            expect(deload.reps.length, lessThan(hardest.reps.length));
            expect(deload.rir.first, greaterThan(hardest.rir.first));
          }
        }
      });

      test('has no volume warnings for an intermediate lifter', () {
        final warnings = VolumeValidator.assess(
          data,
          experienceLevel: 'intermediate',
          goal: plan.goal.name,
        ).advisories.where((a) => a.severity == AdvisorySeverity.warn);
        expect(warnings.map((a) => a.message), isEmpty);
      });
    });
  }

  test('building again is unaffected by edits to an earlier build', () {
    final plan = starterPlans.first;
    final original = plan.build().toJson();
    final edited = plan.build()..name = 'Changed';
    edited.deloadWeeks.clear();
    edited.days.first.exercises.first.name = 'Changed';
    edited.days.first.exercises.first.weekTargets.first.reps[0] = 99;
    edited.days.removeLast();
    expect(plan.build().toJson(), original);
  });

  group('deload weeks', () {
    Map<String, dynamic> json(Object? deloads) => {
      'name': 'Plan',
      'numWeeks': 4,
      'days': [],
      'deloadWeeks': ?deloads,
    };

    test('round trip through JSON and default to none', () {
      expect(MesoImportData.fromJson(json(null)).deloadWeeks, isEmpty);
      final data = MesoImportData.fromJson(json([3, 1]));
      expect(data.toJson()['deloadWeeks'], [1, 3]);
      expect(MesoImportData.fromJson(data.toJson()).deloadWeeks, {1, 3});
    });

    test('drop weeks outside the block', () {
      expect(MesoImportData.fromJson(json([-1, 3, 4, 'x', 1.5])).deloadWeeks, {
        3,
      });
    });

    test('survive a merged AI fix', () {
      final original = starterPlans.first.build();
      final fixed = starterPlans.first.build()..deloadWeeks.clear();
      expect(
        LlmService.mergeFixedDaysForTest(original, fixed).deloadWeeks,
        original.deloadWeeks,
      );
    });

    test('are saved, exported, and kept when the copy is edited', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await Seeder.seedExerciseLibrary(db);
      final plan = starterPlans.first;
      final original = plan.build().toJson();
      final meso = await db.importMesoFromPlan(plan.build());
      expect(meso.deloadWeeks, '${meso.numWeeks - 1}');
      final exported = await db.exportMesoToImportData(meso.id);
      expect(exported.deloadWeeks, {meso.numWeeks - 1});
      expect(
        exported.days.map((d) => d.dayIdx),
        original['days'].map((d) => d['dayIdx']),
      );
      await db.toggleDeloadWeek(meso.id, 0);
      expect((await db.exportMesoToImportData(meso.id)).deloadWeeks, {
        0,
        meso.numWeeks - 1,
      });
      expect(plan.build().toJson(), original);

      final direct = plan.build()..deloadWeeks.addAll([-2, 40]);
      expect(
        (await db.importMesoFromPlan(direct)).deloadWeeks,
        '${direct.numWeeks - 1}',
      );
    });
  });
}
