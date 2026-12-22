import '../db/default_exercises.dart';
import '../models/meso_import_data.dart';
import '../models/starter_plan.dart';

typedef _Wave = ({List<int> reps, List<int> rir});
typedef _Lift = (String, int, _Wave);
typedef _Day = (int, String, List<_Lift>);

const _Wave _heavy = (reps: [6, 5, 5, 4, 3, 4], rir: [3, 2, 2, 1, 1, 4]);
const _Wave _steady = (reps: [8, 8, 8, 8, 8, 8], rir: [3, 3, 2, 2, 1, 4]);
const _Wave _build = (reps: [8, 8, 9, 10, 10, 8], rir: [3, 2, 2, 1, 1, 4]);
const _Wave _pump = (reps: [10, 11, 12, 12, 13, 10], rir: [3, 2, 2, 1, 0, 4]);
const _Wave _pull = (reps: [4, 5, 5, 6, 7, 4], rir: [3, 2, 2, 1, 1, 4]);
const _Wave _press = (reps: [8, 9, 10, 11, 12, 8], rir: [3, 2, 2, 1, 1, 4]);

const _strengthProgression =
    'Main lifts move to fewer reps and fewer reps in reserve each week, so add weight as the block goes on. Assistance work holds its reps and gets closer to failure. The last week is a deload with about half the sets and 4 reps in reserve.';
const _sizeProgression =
    'Reps climb and reps in reserve fall each week. Raise the weight when you beat the target with reps to spare. The last week is a deload with about half the sets and 4 reps in reserve.';
const _mixProgression =
    'Main lifts get heavier with fewer reps while the other lifts add reps and get closer to failure. The last week is a deload with about half the sets and 4 reps in reserve.';
const _bodyweightProgression =
    'Add reps and finish closer to failure each week. When a move gets easy, slow it down or pause at the hardest point. The last week is a deload with about half the sets and 4 reps in reserve.';

final List<StarterPlan> starterPlans = List.unmodifiable([
  _plan(
    id: 'strength-2',
    name: 'Two-Day Strength',
    summary: 'Squat, bench, deadlift and press in two full-body sessions.',
    goal: StarterGoal.strength,
    equipment: const [
      'Barbell',
      'Squat rack',
      'Bench',
      'Machines',
      'Pull-up bar',
    ],
    progression: _strengthProgression,
    numWeeks: 5,
    days: const [
      (
        0,
        'Squat and bench',
        [
          ('Back Squat', 4, _heavy),
          ('Barbell Bench Press', 4, _heavy),
          ('Bent-over Barbell Rows', 4, _steady),
          ('Barbell Curls', 2, _steady),
          ('Hanging Knee Raises', 2, _steady),
        ],
      ),
      (
        3,
        'Deadlift and press',
        [
          ('Deadlift', 3, _heavy),
          ('Overhead Barbell Press (Standing)', 4, _heavy),
          ('Pull-ups', 3, _steady),
          ('Front Squat', 3, _steady),
          ('Close-grip Bench Press', 3, _steady),
          ('Lying Leg Curls', 2, _steady),
        ],
      ),
    ],
  ),
  _plan(
    id: 'size-2',
    name: 'Two-Day Size',
    summary: 'Two full-body sessions for muscle when time is short.',
    goal: StarterGoal.hypertrophy,
    equipment: const [
      'Barbell',
      'Squat rack',
      'Bench',
      'Dumbbells',
      'Cables',
      'Machines',
    ],
    progression: _sizeProgression,
    numWeeks: 6,
    days: const [
      (
        0,
        'Full body A',
        [
          ('Back Squat', 4, _build),
          ('Dumbbell Bench Press', 4, _build),
          ('Lat Pulldowns', 4, _build),
          ('Lying Leg Curls', 3, _pump),
          ('Lateral Raises (Dumbbell)', 3, _pump),
          ('Dumbbell Curls', 3, _pump),
        ],
      ),
      (
        3,
        'Full body B',
        [
          ('Leg Press', 4, _build),
          ('Incline Dumbbell Bench Press', 3, _build),
          ('Seated Cable Rows', 4, _build),
          ('Stiff-leg Deadlift', 3, _build),
          ('Triceps Pushdowns (Rope)', 3, _pump),
          ('Standing Calf Raises (Machine)', 3, _pump),
        ],
      ),
    ],
  ),
  _plan(
    id: 'mix-2',
    name: 'Two-Day Base',
    summary: 'Heavy barbell lifts plus muscle work in two sessions.',
    goal: StarterGoal.mix,
    equipment: const ['Barbell', 'Squat rack', 'Bench', 'Dumbbells', 'Cables'],
    progression: _mixProgression,
    numWeeks: 5,
    days: const [
      (
        0,
        'Full body A',
        [
          ('Back Squat', 3, _heavy),
          ('Barbell Bench Press', 3, _heavy),
          ('Bent-over Barbell Rows', 3, _build),
          ('Hip Thrust (Barbell)', 3, _build),
          ('Cable Curls', 3, _pump),
        ],
      ),
      (
        3,
        'Full body B',
        [
          ('Stiff-leg Deadlift', 3, _build),
          ('Dumbbell Shoulder Press', 3, _build),
          ('Lat Pulldowns', 3, _build),
          ('Bulgarian Split Squat', 3, _build),
          ('Triceps Pushdowns (Rope)', 3, _pump),
        ],
      ),
    ],
  ),
  _plan(
    id: 'strength-3',
    name: 'Three-Day Strength',
    summary: 'Full-body barbell training built around the main lifts.',
    goal: StarterGoal.strength,
    equipment: const [
      'Barbell',
      'Squat rack',
      'Bench',
      'Machines',
      'Pull-up bar',
    ],
    progression: _strengthProgression,
    numWeeks: 6,
    days: const [
      (
        0,
        'Squat and bench',
        [
          ('Back Squat', 4, _heavy),
          ('Barbell Bench Press', 4, _heavy),
          ('Bent-over Barbell Rows', 4, _steady),
          ('Barbell Curls', 3, _steady),
        ],
      ),
      (
        2,
        'Deadlift and press',
        [
          ('Deadlift', 3, _heavy),
          ('Overhead Barbell Press (Standing)', 4, _heavy),
          ('Pull-ups', 3, _steady),
          ('Hanging Knee Raises', 3, _steady),
        ],
      ),
      (
        4,
        'Volume lifts',
        [
          ('Front Squat', 3, _steady),
          ('Close-grip Bench Press', 3, _steady),
          ('Chest-supported Rows', 3, _steady),
          ('Lying Leg Curls', 3, _steady),
        ],
      ),
    ],
  ),
  _plan(
    id: 'size-3',
    name: 'Three-Day Size',
    summary: 'Balanced full-body training for muscle gain.',
    goal: StarterGoal.hypertrophy,
    equipment: const [
      'Barbell',
      'Squat rack',
      'Bench',
      'Dumbbells',
      'Cables',
      'Machines',
      'Pull-up bar',
    ],
    progression: _sizeProgression,
    numWeeks: 6,
    days: const [
      (
        0,
        'Full body A',
        [
          ('Back Squat', 4, _build),
          ('Barbell Bench Press', 4, _build),
          ('Lat Pulldowns', 4, _build),
          ('Lying Leg Curls', 3, _pump),
          ('Lateral Raises (Dumbbell)', 3, _pump),
          ('Cable Curls', 3, _pump),
        ],
      ),
      (
        2,
        'Full body B',
        [
          ('Stiff-leg Deadlift', 3, _build),
          ('Dumbbell Shoulder Press', 3, _build),
          ('Seated Cable Rows', 3, _build),
          ('Leg Press', 3, _build),
          ('Triceps Pushdowns (Rope)', 3, _pump),
          ('Standing Calf Raises (Machine)', 3, _pump),
        ],
      ),
      (
        4,
        'Full body C',
        [
          ('Bulgarian Split Squat', 3, _build),
          ('Incline Dumbbell Bench Press', 4, _build),
          ('Chest-supported Rows', 3, _build),
          ('Seated Leg Curls', 3, _pump),
          ('Hip Thrust (Barbell)', 3, _build),
          ('Hammer Curls', 3, _pump),
          ('Overhead Triceps Extensions (Cable)', 3, _pump),
          ('Hanging Knee Raises', 3, _pump),
        ],
      ),
    ],
  ),
  _plan(
    id: 'mix-3',
    name: 'Three-Day Builder',
    summary: 'One heavy barbell focus each day followed by muscle work.',
    goal: StarterGoal.mix,
    equipment: const [
      'Barbell',
      'Squat rack',
      'Bench',
      'Dumbbells',
      'Cables',
      'Machines',
      'Pull-up bar',
    ],
    progression: _mixProgression,
    numWeeks: 6,
    days: const [
      (
        0,
        'Squat focus',
        [
          ('Back Squat', 3, _heavy),
          ('Barbell Bench Press', 3, _heavy),
          ('Bent-over Barbell Rows', 4, _build),
          ('Face Pulls', 3, _pump),
          ('Skull Crushers (EZ-bar)', 3, _pump),
        ],
      ),
      (
        2,
        'Deadlift focus',
        [
          ('Deadlift', 3, _heavy),
          ('Overhead Barbell Press (Standing)', 3, _heavy),
          ('Pull-ups', 3, _build),
          ('Walking Lunges', 3, _build),
          ('Barbell Curls', 3, _pump),
        ],
      ),
      (
        4,
        'Muscle focus',
        [
          ('Front Squat', 3, _build),
          ('Incline Dumbbell Bench Press', 3, _build),
          ('Seated Cable Rows', 3, _build),
          ('Stiff-leg Deadlift', 3, _build),
          ('Dips (Triceps-focused)', 3, _build),
          ('Hammer Curls', 3, _pump),
        ],
      ),
    ],
  ),
  _plan(
    id: 'strength-4',
    name: 'Upper/Lower Strength',
    summary: 'Two upper and two lower days with heavy barbell work.',
    goal: StarterGoal.strength,
    equipment: const [
      'Barbell',
      'Squat rack',
      'Bench',
      'Dumbbells',
      'Cables',
      'Machines',
      'Pull-up bar',
    ],
    progression: _strengthProgression,
    numWeeks: 6,
    days: const [
      (
        0,
        'Upper A',
        [
          ('Barbell Bench Press', 4, _heavy),
          ('Bent-over Barbell Rows', 4, _steady),
          ('Overhead Barbell Press (Standing)', 3, _steady),
          ('Pull-ups', 3, _steady),
          ('Barbell Curls', 3, _steady),
        ],
      ),
      (
        1,
        'Lower A',
        [
          ('Back Squat', 4, _heavy),
          ('Stiff-leg Deadlift', 3, _steady),
          ('Leg Press', 3, _steady),
          ('Lying Leg Curls', 3, _steady),
          ('Hanging Knee Raises', 3, _steady),
        ],
      ),
      (
        3,
        'Upper B',
        [
          ('Incline Barbell Bench Press', 3, _steady),
          ('Close-grip Bench Press', 3, _steady),
          ('Chest-supported Rows', 4, _steady),
          ('Lat Pulldowns', 3, _steady),
          ('Triceps Pushdowns (Rope)', 3, _steady),
        ],
      ),
      (
        4,
        'Lower B',
        [
          ('Deadlift', 3, _heavy),
          ('Front Squat', 3, _steady),
          ('Hip Thrust (Barbell)', 3, _steady),
          ('Standing Calf Raises (Machine)', 3, _steady),
        ],
      ),
    ],
  ),
  _plan(
    id: 'size-4',
    name: 'Upper/Lower Size',
    summary: 'Each muscle twice a week across four sessions.',
    goal: StarterGoal.hypertrophy,
    equipment: const [
      'Barbell',
      'Squat rack',
      'Bench',
      'Dumbbells',
      'Cables',
      'Machines',
      'Pull-up bar',
    ],
    progression: _sizeProgression,
    numWeeks: 6,
    days: const [
      (
        0,
        'Upper A',
        [
          ('Barbell Bench Press', 4, _build),
          ('Lat Pulldowns', 4, _build),
          ('Dumbbell Shoulder Press', 3, _build),
          ('Seated Cable Rows', 3, _build),
          ('Barbell Curls', 3, _pump),
          ('Triceps Pushdowns (Rope)', 3, _pump),
        ],
      ),
      (
        1,
        'Lower A',
        [
          ('Back Squat', 4, _build),
          ('Stiff-leg Deadlift', 3, _build),
          ('Leg Extensions', 3, _pump),
          ('Lying Leg Curls', 3, _pump),
          ('Standing Calf Raises (Machine)', 4, _pump),
          ('Cable Crunches', 3, _pump),
        ],
      ),
      (
        3,
        'Upper B',
        [
          ('Incline Dumbbell Bench Press', 4, _build),
          ('Chest-supported Rows', 4, _build),
          ('Lateral Raises (Dumbbell)', 4, _pump),
          ('Pull-ups', 3, _build),
          ('Hammer Curls', 3, _pump),
          ('Overhead Triceps Extensions (Cable)', 3, _pump),
        ],
      ),
      (
        4,
        'Lower B',
        [
          ('Leg Press', 4, _build),
          ('Hip Thrust (Barbell)', 3, _build),
          ('Bulgarian Split Squat', 3, _build),
          ('Seated Leg Curls', 3, _pump),
          ('Seated Calf Raises', 3, _pump),
          ('Hanging Knee Raises', 3, _pump),
        ],
      ),
    ],
  ),
  _plan(
    id: 'mix-4',
    name: 'Upper/Lower Power and Size',
    summary: 'Two heavy days and two higher-rep days.',
    goal: StarterGoal.mix,
    equipment: const [
      'Barbell',
      'Squat rack',
      'Bench',
      'Dumbbells',
      'Cables',
      'Machines',
      'Pull-up bar',
    ],
    progression: _mixProgression,
    numWeeks: 6,
    days: const [
      (
        0,
        'Upper power',
        [
          ('Barbell Bench Press', 4, _heavy),
          ('Bent-over Barbell Rows', 4, _heavy),
          ('Overhead Barbell Press (Standing)', 3, _heavy),
          ('Pull-ups', 3, _build),
          ('Skull Crushers (EZ-bar)', 3, _pump),
          ('Barbell Curls', 3, _pump),
        ],
      ),
      (
        1,
        'Lower power',
        [
          ('Back Squat', 4, _heavy),
          ('Deadlift', 3, _heavy),
          ('Walking Lunges', 3, _build),
          ('Standing Calf Raises (Machine)', 3, _pump),
          ('Hanging Leg Raises', 3, _pump),
        ],
      ),
      (
        3,
        'Upper size',
        [
          ('Incline Dumbbell Bench Press', 4, _build),
          ('Seated Cable Rows', 4, _build),
          ('Lat Pulldowns', 3, _build),
          ('Lateral Raises (Dumbbell)', 3, _pump),
          ('Triceps Pushdowns (Rope)', 3, _pump),
          ('Dumbbell Curls', 3, _pump),
        ],
      ),
      (
        4,
        'Lower size',
        [
          ('Front Squat', 3, _build),
          ('Stiff-leg Deadlift', 3, _build),
          ('Hip Thrust (Barbell)', 3, _build),
          ('Leg Extensions', 3, _pump),
          ('Seated Leg Curls', 3, _pump),
          ('Cable Crunches', 3, _pump),
        ],
      ),
    ],
  ),
  _plan(
    id: 'strength-5',
    name: 'Five-Day Strength',
    summary: 'A day for each main lift plus a volume day.',
    goal: StarterGoal.strength,
    equipment: const [
      'Barbell',
      'Squat rack',
      'Bench',
      'Dumbbells',
      'Cables',
      'Machines',
      'Pull-up bar',
    ],
    progression: _strengthProgression,
    numWeeks: 6,
    days: const [
      (
        0,
        'Squat',
        [
          ('Back Squat', 4, _heavy),
          ('Stiff-leg Deadlift', 3, _steady),
          ('Leg Press', 3, _steady),
          ('Hanging Knee Raises', 3, _steady),
        ],
      ),
      (
        1,
        'Bench',
        [
          ('Barbell Bench Press', 4, _heavy),
          ('Bent-over Barbell Rows', 4, _steady),
          ('Close-grip Bench Press', 3, _steady),
          ('Barbell Curls', 3, _steady),
        ],
      ),
      (
        2,
        'Deadlift',
        [
          ('Deadlift', 3, _heavy),
          ('Pull-ups', 4, _steady),
          ('Hip Thrust (Barbell)', 3, _steady),
          ('Standing Calf Raises (Machine)', 3, _steady),
        ],
      ),
      (
        4,
        'Press',
        [
          ('Overhead Barbell Press (Standing)', 4, _heavy),
          ('Incline Barbell Bench Press', 3, _steady),
          ('Chest-supported Rows', 4, _steady),
          ('Triceps Pushdowns (Rope)', 3, _steady),
          ('Hammer Curls', 3, _steady),
        ],
      ),
      (
        5,
        'Volume',
        [
          ('Front Squat', 3, _steady),
          ('Lat Pulldowns', 3, _steady),
          ('Lying Leg Curls', 3, _steady),
        ],
      ),
    ],
  ),
  _plan(
    id: 'size-5',
    name: 'Push, Pull, Legs and Upper/Lower',
    summary: 'Five shorter sessions with high weekly volume.',
    goal: StarterGoal.hypertrophy,
    equipment: const [
      'Barbell',
      'Squat rack',
      'Bench',
      'Dumbbells',
      'Cables',
      'Machines',
      'Pull-up bar',
    ],
    progression: _sizeProgression,
    numWeeks: 6,
    days: const [
      (
        0,
        'Push',
        [
          ('Barbell Bench Press', 4, _build),
          ('Dumbbell Shoulder Press', 3, _build),
          ('Lateral Raises (Dumbbell)', 3, _pump),
          ('Triceps Pushdowns (Rope)', 3, _pump),
        ],
      ),
      (
        1,
        'Pull',
        [
          ('Lat Pulldowns', 4, _build),
          ('Seated Cable Rows', 4, _build),
          ('Face Pulls', 3, _pump),
          ('Barbell Curls', 3, _pump),
        ],
      ),
      (
        2,
        'Legs',
        [
          ('Back Squat', 4, _build),
          ('Stiff-leg Deadlift', 3, _build),
          ('Leg Extensions', 3, _pump),
          ('Lying Leg Curls', 3, _pump),
          ('Standing Calf Raises (Machine)', 4, _pump),
        ],
      ),
      (
        4,
        'Upper',
        [
          ('Incline Dumbbell Bench Press', 4, _build),
          ('Chest-supported Rows', 3, _build),
          ('Pull-ups', 3, _build),
          ('Cable Lateral Raises', 3, _pump),
          ('Hammer Curls', 3, _pump),
          ('Overhead Triceps Extensions (Cable)', 3, _pump),
        ],
      ),
      (
        5,
        'Lower',
        [
          ('Leg Press', 4, _build),
          ('Hip Thrust (Barbell)', 3, _build),
          ('Seated Leg Curls', 3, _pump),
          ('Seated Calf Raises', 3, _pump),
          ('Cable Crunches', 3, _pump),
        ],
      ),
    ],
  ),
  _plan(
    id: 'mix-5',
    name: 'Five-Day Power and Size',
    summary: 'Two heavy days and three higher-rep days.',
    goal: StarterGoal.mix,
    equipment: const [
      'Barbell',
      'Squat rack',
      'Bench',
      'Dumbbells',
      'Cables',
      'Machines',
      'Pull-up bar',
    ],
    progression: _mixProgression,
    numWeeks: 6,
    days: const [
      (
        0,
        'Lower power',
        [
          ('Back Squat', 4, _heavy),
          ('Deadlift', 3, _heavy),
          ('Hanging Leg Raises', 3, _pump),
        ],
      ),
      (
        1,
        'Upper power',
        [
          ('Barbell Bench Press', 4, _heavy),
          ('Bent-over Barbell Rows', 4, _heavy),
          ('Overhead Barbell Press (Standing)', 3, _heavy),
          ('Pull-ups', 3, _build),
        ],
      ),
      (
        2,
        'Back and arms',
        [
          ('Lat Pulldowns', 3, _build),
          ('Seated Cable Rows', 3, _build),
          ('Face Pulls', 3, _pump),
          ('Barbell Curls', 3, _pump),
          ('Skull Crushers (EZ-bar)', 3, _pump),
        ],
      ),
      (
        4,
        'Lower size',
        [
          ('Front Squat', 3, _build),
          ('Stiff-leg Deadlift', 3, _build),
          ('Walking Lunges', 3, _build),
          ('Lying Leg Curls', 3, _pump),
          ('Standing Calf Raises (Machine)', 3, _pump),
        ],
      ),
      (
        5,
        'Upper size',
        [
          ('Incline Dumbbell Bench Press', 4, _build),
          ('Chest-supported Rows', 3, _build),
          ('Lateral Raises (Dumbbell)', 3, _pump),
          ('Triceps Pushdowns (Rope)', 3, _pump),
          ('Dumbbell Curls', 3, _pump),
        ],
      ),
    ],
  ),
  _plan(
    id: 'dumbbell-3',
    name: 'Dumbbells Only',
    summary:
        'Full-body training with a pair of dumbbells. Press from the floor.',
    goal: StarterGoal.hypertrophy,
    equipment: const ['Dumbbells'],
    progression: _sizeProgression,
    numWeeks: 6,
    days: const [
      (
        0,
        'Full body A',
        [
          ('Goblet Squat', 4, _build),
          ('Floor Press', 4, _build),
          ('Dumbbell Rows', 4, _build),
          ('Lateral Raises (Dumbbell)', 3, _pump),
          ('Dumbbell Curls', 3, _pump),
        ],
      ),
      (
        2,
        'Full body B',
        [
          ('Split Squat', 3, _build),
          ('Dumbbell Shoulder Press', 3, _build),
          ('Stiff-leg Deadlift', 3, _build),
          ('Single-arm Dumbbell Rows', 3, _build),
          ('Overhead Triceps Extensions (Dumbbell)', 3, _pump),
          ('Standing Calf Raises (Dumbbell)', 3, _pump),
        ],
      ),
      (
        4,
        'Full body C',
        [
          ('Reverse Lunges', 3, _build),
          ('Push-ups', 4, _build),
          ('Dumbbell Rows', 4, _build),
          ('Single-leg Romanian Deadlift', 3, _build),
          ('Hammer Curls', 3, _pump),
          ('Skull Crushers (Dumbbell)', 3, _pump),
          ('Crunches', 3, _pump),
        ],
      ),
    ],
  ),
  _plan(
    id: 'bodyweight-3',
    name: 'Body Weight and Pull-up Bar',
    summary: 'No weights. A sturdy chair or bench is used for bench dips.',
    goal: StarterGoal.mix,
    equipment: const ['Body weight', 'Pull-up bar', 'Chair or bench'],
    progression: _bodyweightProgression,
    numWeeks: 6,
    days: const [
      (
        0,
        'Full body A',
        [
          ('Pull-ups', 4, _pull),
          ('Push-ups', 4, _press),
          ('Split Squat', 3, _press),
          ('Single-leg Romanian Deadlift', 3, _press),
          ('Hanging Knee Raises', 3, _press),
        ],
      ),
      (
        2,
        'Full body B',
        [
          ('Chin-ups (Biceps Focus)', 3, _pull),
          ('Pike Push-ups', 3, _press),
          ('Reverse Lunges', 3, _press),
          ('Glute Bridge', 3, _press),
          ('Bench Dips', 3, _press),
          ('Single-leg Calf Raises', 3, _press),
        ],
      ),
      (
        4,
        'Full body C',
        [
          ('Pull-ups', 4, _pull),
          ('Diamond Push-ups', 3, _press),
          ('Split Squat', 3, _press),
          ('Single-leg Romanian Deadlift', 3, _press),
          ('Bench Dips', 3, _press),
          ('Hanging Leg Raises', 3, _press),
        ],
      ),
    ],
  ),
]);

StarterPlan _plan({
  required String id,
  required String name,
  required String summary,
  required StarterGoal goal,
  required List<String> equipment,
  required String progression,
  required int numWeeks,
  required List<_Day> days,
}) => StarterPlan(
  id: id,
  name: name,
  summary: summary,
  goal: goal,
  daysPerWeek: days.length,
  equipment: equipment,
  progression: progression,
  builder: () => MesoImportData(
    name: name,
    numWeeks: numWeeks,
    deloadWeeks: {numWeeks - 1},
    days: [
      for (final (dayIdx, label, lifts) in days)
        ImportDay(
          dayIdx: dayIdx,
          label: label,
          exercises: [for (final lift in lifts) _exercise(lift, numWeeks)],
        ),
    ],
  ),
);

ImportExercise _exercise(_Lift lift, int numWeeks) {
  final (name, sets, wave) = lift;
  return ImportExercise(
    name: name,
    muscleGroup: kAllDefaultExercises
        .firstWhere((exercise) => exercise.name == name)
        .group,
    weekTargets: [
      for (var week = 0; week < numWeeks; week++)
        _target(week, sets, wave, isDeload: week == numWeeks - 1),
    ],
  );
}

ImportWeekTarget _target(
  int week,
  int sets,
  _Wave wave, {
  required bool isDeload,
}) {
  final count = isDeload ? (sets + 1) ~/ 2 : sets;
  final step = isDeload ? wave.reps.length - 1 : week;
  return ImportWeekTarget(
    weekIdx: week,
    reps: List.filled(count, wave.reps[step]),
    rir: List.filled(count, wave.rir[step]),
  );
}
