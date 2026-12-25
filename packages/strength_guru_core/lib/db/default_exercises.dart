import 'plan.dart';

enum ExerciseKind { compound, accessory }

ExerciseKind defaultExerciseKind(String name) =>
    _kindsByName[_normalizedName(name)] ?? ExerciseKind.accessory;

String _normalizedName(String name) => name.trim().toLowerCase();

final _kindsByName = {
  for (final def in kAllDefaultExercises) _normalizedName(def.name): def.kind,
  for (final def in kExercises) _normalizedName(def.name): def.kind,
};

class GlobalExerciseDef {
  final String name;
  final String group;
  final ExerciseKind kind;

  const GlobalExerciseDef(this.name, this.group, this.kind);
}

const kAllDefaultExercises = [
  // Chest
  GlobalExerciseDef('Barbell Bench Press', 'chest', ExerciseKind.compound),
  GlobalExerciseDef(
    'Incline Barbell Bench Press',
    'chest',
    ExerciseKind.compound,
  ),
  GlobalExerciseDef(
    'Decline Barbell Bench Press',
    'chest',
    ExerciseKind.compound,
  ),
  GlobalExerciseDef('Dumbbell Bench Press', 'chest', ExerciseKind.compound),
  GlobalExerciseDef(
    'Incline Dumbbell Bench Press',
    'chest',
    ExerciseKind.compound,
  ),
  GlobalExerciseDef(
    'Decline Dumbbell Bench Press',
    'chest',
    ExerciseKind.compound,
  ),
  GlobalExerciseDef('Dumbbell Flyes', 'chest', ExerciseKind.accessory),
  GlobalExerciseDef('Incline Dumbbell Flyes', 'chest', ExerciseKind.accessory),
  GlobalExerciseDef('Cable Flyes (High)', 'chest', ExerciseKind.accessory),
  GlobalExerciseDef('Cable Flyes (Mid)', 'chest', ExerciseKind.accessory),
  GlobalExerciseDef('Cable Flyes (Low)', 'chest', ExerciseKind.accessory),
  GlobalExerciseDef('Cable Crossovers', 'chest', ExerciseKind.accessory),
  GlobalExerciseDef('Pec Deck Machine', 'chest', ExerciseKind.accessory),
  GlobalExerciseDef('Machine Chest Press', 'chest', ExerciseKind.compound),
  GlobalExerciseDef(
    'Smith Machine Bench Press',
    'chest',
    ExerciseKind.compound,
  ),
  GlobalExerciseDef('Push-ups', 'chest', ExerciseKind.compound),
  GlobalExerciseDef('Incline Push-ups', 'chest', ExerciseKind.compound),
  GlobalExerciseDef('Decline Push-ups', 'chest', ExerciseKind.compound),
  GlobalExerciseDef('Diamond Push-ups', 'chest', ExerciseKind.compound),
  GlobalExerciseDef('Wide-grip Push-ups', 'chest', ExerciseKind.compound),
  GlobalExerciseDef('Archer Push-ups', 'chest', ExerciseKind.compound),
  GlobalExerciseDef('Plyometric Push-ups', 'chest', ExerciseKind.compound),
  GlobalExerciseDef('Deficit Push-ups', 'chest', ExerciseKind.compound),
  GlobalExerciseDef('Ring Push-ups', 'chest', ExerciseKind.compound),
  GlobalExerciseDef('Dips (Chest-focused)', 'chest', ExerciseKind.compound),
  GlobalExerciseDef('Svend Press', 'chest', ExerciseKind.accessory),
  GlobalExerciseDef('Landmine Press', 'chest', ExerciseKind.compound),
  GlobalExerciseDef('Floor Press', 'chest', ExerciseKind.compound),
  GlobalExerciseDef('Guillotine Press', 'chest', ExerciseKind.compound),
  GlobalExerciseDef('Pin Press', 'chest', ExerciseKind.compound),
  GlobalExerciseDef('Hex Press', 'chest', ExerciseKind.compound),
  GlobalExerciseDef(
    'Single-arm Dumbbell Press',
    'chest',
    ExerciseKind.compound,
  ),
  GlobalExerciseDef('Around-the-worlds', 'chest', ExerciseKind.accessory),

  // Shoulders
  GlobalExerciseDef(
    'Overhead Barbell Press (Standing)',
    'shoulders',
    ExerciseKind.compound,
  ),
  GlobalExerciseDef('Seated Barbell Press', 'shoulders', ExerciseKind.compound),
  GlobalExerciseDef('Push Press', 'shoulders', ExerciseKind.compound),
  GlobalExerciseDef('Push Jerk', 'shoulders', ExerciseKind.compound),
  GlobalExerciseDef(
    'Dumbbell Shoulder Press',
    'shoulders',
    ExerciseKind.compound,
  ),
  GlobalExerciseDef('Arnold Press', 'shoulders', ExerciseKind.compound),
  GlobalExerciseDef(
    'Single-arm Dumbbell Press',
    'shoulders',
    ExerciseKind.compound,
  ),
  GlobalExerciseDef('Landmine Press', 'shoulders', ExerciseKind.compound),
  GlobalExerciseDef('Z-press', 'shoulders', ExerciseKind.compound),
  GlobalExerciseDef(
    'Behind-the-neck Press',
    'shoulders',
    ExerciseKind.compound,
  ),
  GlobalExerciseDef(
    'Machine Shoulder Press',
    'shoulders',
    ExerciseKind.compound,
  ),
  GlobalExerciseDef('Smith Machine Press', 'shoulders', ExerciseKind.compound),
  GlobalExerciseDef(
    'Lateral Raises (Dumbbell)',
    'shoulders',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Cable Lateral Raises',
    'shoulders',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Machine Lateral Raises',
    'shoulders',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Leaning Lateral Raises',
    'shoulders',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Lying Side Lateral Raises',
    'shoulders',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Front Raises (Dumbbell)',
    'shoulders',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Front Raises (Barbell)',
    'shoulders',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Front Raises (Plate)',
    'shoulders',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Front Raises (Cable)',
    'shoulders',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Rear Delt Flyes (Dumbbell)',
    'shoulders',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Bent-over Rear Delt Raises',
    'shoulders',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef('Reverse Pec Deck', 'shoulders', ExerciseKind.accessory),
  GlobalExerciseDef('Face Pulls', 'shoulders', ExerciseKind.accessory),
  GlobalExerciseDef(
    'Cable Rear Delt Rows',
    'shoulders',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef('High Pulls', 'shoulders', ExerciseKind.compound),
  GlobalExerciseDef(
    'Upright Rows (Barbell)',
    'shoulders',
    ExerciseKind.compound,
  ),
  GlobalExerciseDef(
    'Upright Rows (Dumbbell)',
    'shoulders',
    ExerciseKind.compound,
  ),
  GlobalExerciseDef('Upright Rows (Cable)', 'shoulders', ExerciseKind.compound),
  GlobalExerciseDef('Cuban Press', 'shoulders', ExerciseKind.accessory),
  GlobalExerciseDef('Scaption Raises', 'shoulders', ExerciseKind.accessory),
  GlobalExerciseDef('Handstand Push-ups', 'shoulders', ExerciseKind.compound),
  GlobalExerciseDef('Pike Push-ups', 'shoulders', ExerciseKind.compound),

  // Back
  GlobalExerciseDef('Deadlift', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Conventional Deadlift', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Sumo Deadlift', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Romanian Deadlift', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Trap Bar Deadlift', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Deficit Deadlift', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Rack Pulls', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Pull-ups', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Chin-ups', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Neutral-grip Pull-ups', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Weighted Pull-ups', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Wide-grip Pull-ups', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Lat Pulldowns', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Close-grip Pulldowns', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Reverse-grip Pulldowns', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Single-arm Pulldowns', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Straight-arm Pulldowns', 'back', ExerciseKind.accessory),
  GlobalExerciseDef('Bent-over Barbell Rows', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Pendlay Rows', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Yates Rows', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Dumbbell Rows', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Single-arm Dumbbell Rows', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Chest-supported Rows', 'back', ExerciseKind.compound),
  GlobalExerciseDef('T-bar Rows', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Seal Rows', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Seated Cable Rows', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Wide-grip Cable Rows', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Machine Rows', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Meadows Rows', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Inverted Rows', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Kroc Rows', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Shrugs (Barbell)', 'back', ExerciseKind.accessory),
  GlobalExerciseDef('Shrugs (Dumbbell)', 'back', ExerciseKind.accessory),
  GlobalExerciseDef('Shrugs (Trap Bar)', 'back', ExerciseKind.accessory),
  GlobalExerciseDef('Shrugs (Cable)', 'back', ExerciseKind.accessory),
  GlobalExerciseDef('Good Mornings', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Back Extensions', 'back', ExerciseKind.accessory),
  GlobalExerciseDef('Reverse Hyperextensions', 'back', ExerciseKind.accessory),
  GlobalExerciseDef('Supermans', 'back', ExerciseKind.accessory),
  GlobalExerciseDef('Renegade Rows', 'back', ExerciseKind.compound),
  GlobalExerciseDef('Pullovers (Dumbbell)', 'back', ExerciseKind.accessory),
  GlobalExerciseDef('Pullovers (Cable)', 'back', ExerciseKind.accessory),

  // Biceps
  GlobalExerciseDef('Barbell Curls', 'biceps', ExerciseKind.accessory),
  GlobalExerciseDef('EZ-bar Curls', 'biceps', ExerciseKind.accessory),
  GlobalExerciseDef('Dumbbell Curls', 'biceps', ExerciseKind.accessory),
  GlobalExerciseDef(
    'Alternating Dumbbell Curls',
    'biceps',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef('Hammer Curls', 'biceps', ExerciseKind.accessory),
  GlobalExerciseDef(
    'Cross-body Hammer Curls',
    'biceps',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef('Incline Dumbbell Curls', 'biceps', ExerciseKind.accessory),
  GlobalExerciseDef(
    'Preacher Curls (Barbell)',
    'biceps',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Preacher Curls (Dumbbell)',
    'biceps',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Preacher Curls (Machine)',
    'biceps',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef('Scott Curls', 'biceps', ExerciseKind.accessory),
  GlobalExerciseDef('Spider Curls', 'biceps', ExerciseKind.accessory),
  GlobalExerciseDef('Concentration Curls', 'biceps', ExerciseKind.accessory),
  GlobalExerciseDef('Cable Curls', 'biceps', ExerciseKind.accessory),
  GlobalExerciseDef(
    'Cable Rope Hammer Curls',
    'biceps',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef('High Cable Curls', 'biceps', ExerciseKind.accessory),
  GlobalExerciseDef('Drag Curls', 'biceps', ExerciseKind.accessory),
  GlobalExerciseDef('Zottman Curls', 'biceps', ExerciseKind.accessory),
  GlobalExerciseDef('21s', 'biceps', ExerciseKind.accessory),
  GlobalExerciseDef(
    'Reverse-grip Barbell Curls',
    'biceps',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef('Chin-ups (Biceps Focus)', 'biceps', ExerciseKind.compound),
  GlobalExerciseDef(
    'Bodyweight Curls (Rings)',
    'biceps',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef('Waiter Curls', 'biceps', ExerciseKind.accessory),
  GlobalExerciseDef(
    'Behind-the-back Cable Curls',
    'biceps',
    ExerciseKind.accessory,
  ),

  // Triceps
  GlobalExerciseDef('Close-grip Bench Press', 'triceps', ExerciseKind.compound),
  GlobalExerciseDef('JM Press', 'triceps', ExerciseKind.compound),
  GlobalExerciseDef(
    'Skull Crushers (EZ-bar)',
    'triceps',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Skull Crushers (Dumbbell)',
    'triceps',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Skull Crushers (Barbell)',
    'triceps',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef('French Press', 'triceps', ExerciseKind.accessory),
  GlobalExerciseDef(
    'Overhead Triceps Extensions (Dumbbell)',
    'triceps',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Overhead Triceps Extensions (Cable)',
    'triceps',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Overhead Triceps Extensions (Barbell)',
    'triceps',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Single-arm Overhead Extensions',
    'triceps',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Triceps Pushdowns (Rope)',
    'triceps',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Triceps Pushdowns (V-bar)',
    'triceps',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Triceps Pushdowns (Straight Bar)',
    'triceps',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Triceps Pushdowns (Reverse-grip)',
    'triceps',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef('Cable Kickbacks', 'triceps', ExerciseKind.accessory),
  GlobalExerciseDef('Dumbbell Kickbacks', 'triceps', ExerciseKind.accessory),
  GlobalExerciseDef('Dips (Triceps-focused)', 'triceps', ExerciseKind.compound),
  GlobalExerciseDef('Bench Dips', 'triceps', ExerciseKind.compound),
  GlobalExerciseDef('Tate Press', 'triceps', ExerciseKind.accessory),
  GlobalExerciseDef('California Press', 'triceps', ExerciseKind.compound),
  GlobalExerciseDef('Board Press', 'triceps', ExerciseKind.compound),
  GlobalExerciseDef(
    'Single-arm Cable Pushdowns',
    'triceps',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Cross-body Cable Extensions',
    'triceps',
    ExerciseKind.accessory,
  ),

  // Forearms
  GlobalExerciseDef(
    'Wrist Curls (Barbell)',
    'forearms',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Wrist Curls (Dumbbell)',
    'forearms',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef('Wrist Curls (Cable)', 'forearms', ExerciseKind.accessory),
  GlobalExerciseDef('Reverse Wrist Curls', 'forearms', ExerciseKind.accessory),
  GlobalExerciseDef(
    'Behind-the-back Wrist Curls',
    'forearms',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Reverse Curls (Barbell)',
    'forearms',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Reverse Curls (EZ-bar)',
    'forearms',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Reverse Curls (Cable)',
    'forearms',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef('Farmer\'s Walks', 'forearms', ExerciseKind.accessory),
  GlobalExerciseDef('Suitcase Carries', 'forearms', ExerciseKind.accessory),
  GlobalExerciseDef('Dead Hangs', 'forearms', ExerciseKind.accessory),
  GlobalExerciseDef('Towel Pull-ups', 'forearms', ExerciseKind.compound),
  GlobalExerciseDef('Plate Pinches', 'forearms', ExerciseKind.accessory),
  GlobalExerciseDef('Gripper Work', 'forearms', ExerciseKind.accessory),
  GlobalExerciseDef('Wrist Roller', 'forearms', ExerciseKind.accessory),
  GlobalExerciseDef('Rice Bucket Training', 'forearms', ExerciseKind.accessory),

  // Quads
  GlobalExerciseDef('Back Squat', 'quads', ExerciseKind.compound),
  GlobalExerciseDef('Front Squat', 'quads', ExerciseKind.compound),
  GlobalExerciseDef('High-bar Squat', 'quads', ExerciseKind.compound),
  GlobalExerciseDef('Low-bar Squat', 'quads', ExerciseKind.compound),
  GlobalExerciseDef('Box Squat', 'quads', ExerciseKind.compound),
  GlobalExerciseDef('Pause Squat', 'quads', ExerciseKind.compound),
  GlobalExerciseDef('Smith Machine Squat', 'quads', ExerciseKind.compound),
  GlobalExerciseDef('Hack Squat', 'quads', ExerciseKind.compound),
  GlobalExerciseDef('Bulgarian Split Squat', 'quads', ExerciseKind.compound),
  GlobalExerciseDef('Split Squat', 'quads', ExerciseKind.compound),
  GlobalExerciseDef('Walking Lunges', 'quads', ExerciseKind.compound),
  GlobalExerciseDef('Reverse Lunges', 'quads', ExerciseKind.compound),
  GlobalExerciseDef('Forward Lunges', 'quads', ExerciseKind.compound),
  GlobalExerciseDef('Lateral Lunges', 'quads', ExerciseKind.compound),
  GlobalExerciseDef('Curtsy Lunges', 'quads', ExerciseKind.compound),
  GlobalExerciseDef('Step-ups', 'quads', ExerciseKind.compound),
  GlobalExerciseDef('Leg Press', 'quads', ExerciseKind.compound),
  GlobalExerciseDef('Sissy Squats', 'quads', ExerciseKind.accessory),
  GlobalExerciseDef('Goblet Squat', 'quads', ExerciseKind.compound),
  GlobalExerciseDef('Zercher Squat', 'quads', ExerciseKind.compound),
  GlobalExerciseDef('Overhead Squat', 'quads', ExerciseKind.compound),
  GlobalExerciseDef('Leg Extensions', 'quads', ExerciseKind.accessory),
  GlobalExerciseDef(
    'Single-leg Leg Extensions',
    'quads',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef('Cyclist Squat', 'quads', ExerciseKind.compound),
  GlobalExerciseDef('Pistol Squat', 'quads', ExerciseKind.compound),
  GlobalExerciseDef('Spanish Squat', 'quads', ExerciseKind.accessory),
  GlobalExerciseDef('Wall Sit', 'quads', ExerciseKind.accessory),
  GlobalExerciseDef('Jump Squats', 'quads', ExerciseKind.compound),

  // Hamstrings
  GlobalExerciseDef('Romanian Deadlift', 'hamstrings', ExerciseKind.compound),
  GlobalExerciseDef('Stiff-leg Deadlift', 'hamstrings', ExerciseKind.compound),
  GlobalExerciseDef(
    'Single-leg Romanian Deadlift',
    'hamstrings',
    ExerciseKind.compound,
  ),
  GlobalExerciseDef('Lying Leg Curls', 'hamstrings', ExerciseKind.accessory),
  GlobalExerciseDef('Seated Leg Curls', 'hamstrings', ExerciseKind.accessory),
  GlobalExerciseDef('Standing Leg Curls', 'hamstrings', ExerciseKind.accessory),
  GlobalExerciseDef(
    'Nordic Hamstring Curls',
    'hamstrings',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef('Glute-ham Raises', 'hamstrings', ExerciseKind.accessory),
  GlobalExerciseDef('Kettlebell Swings', 'hamstrings', ExerciseKind.compound),
  GlobalExerciseDef(
    'Cable Pull-throughs',
    'hamstrings',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef('Razor Curls', 'hamstrings', ExerciseKind.accessory),
  GlobalExerciseDef('Banded Leg Curls', 'hamstrings', ExerciseKind.accessory),

  // Glutes
  GlobalExerciseDef('Hip Thrust (Barbell)', 'glutes', ExerciseKind.compound),
  GlobalExerciseDef('Hip Thrust (Machine)', 'glutes', ExerciseKind.compound),
  GlobalExerciseDef('Hip Thrust (Single-leg)', 'glutes', ExerciseKind.compound),
  GlobalExerciseDef('Glute Bridge', 'glutes', ExerciseKind.accessory),
  GlobalExerciseDef('B-stance Hip Thrust', 'glutes', ExerciseKind.compound),
  GlobalExerciseDef('Frog Pumps', 'glutes', ExerciseKind.accessory),
  GlobalExerciseDef('Kickbacks (Cable)', 'glutes', ExerciseKind.accessory),
  GlobalExerciseDef('Kickbacks (Machine)', 'glutes', ExerciseKind.accessory),
  GlobalExerciseDef('Kickbacks (Banded)', 'glutes', ExerciseKind.accessory),
  GlobalExerciseDef('Donkey Kicks', 'glutes', ExerciseKind.accessory),
  GlobalExerciseDef('Fire Hydrants', 'glutes', ExerciseKind.accessory),
  GlobalExerciseDef('Hip Abduction Machine', 'glutes', ExerciseKind.accessory),
  GlobalExerciseDef('Banded Clamshells', 'glutes', ExerciseKind.accessory),
  GlobalExerciseDef('Banded Lateral Walks', 'glutes', ExerciseKind.accessory),
  GlobalExerciseDef('Monster Walks', 'glutes', ExerciseKind.accessory),

  // Abs
  GlobalExerciseDef('Crunches', 'abs', ExerciseKind.accessory),
  GlobalExerciseDef('Sit-ups', 'abs', ExerciseKind.accessory),
  GlobalExerciseDef('Decline Sit-ups', 'abs', ExerciseKind.accessory),
  GlobalExerciseDef('Bicycle Crunches', 'abs', ExerciseKind.accessory),
  GlobalExerciseDef('Reverse Crunches', 'abs', ExerciseKind.accessory),
  GlobalExerciseDef('Cable Crunches', 'abs', ExerciseKind.accessory),
  GlobalExerciseDef('Hanging Leg Raises', 'abs', ExerciseKind.accessory),
  GlobalExerciseDef('Hanging Knee Raises', 'abs', ExerciseKind.accessory),
  GlobalExerciseDef('Toes-to-bar', 'abs', ExerciseKind.accessory),
  GlobalExerciseDef('Lying Leg Raises', 'abs', ExerciseKind.accessory),
  GlobalExerciseDef('V-ups', 'abs', ExerciseKind.accessory),
  GlobalExerciseDef('Jackknife Sit-ups', 'abs', ExerciseKind.accessory),
  GlobalExerciseDef('Dragon Flags', 'abs', ExerciseKind.accessory),
  GlobalExerciseDef('Ab Wheel Rollouts', 'abs', ExerciseKind.accessory),
  GlobalExerciseDef('Plank', 'abs', ExerciseKind.accessory),
  GlobalExerciseDef('Side Plank', 'abs', ExerciseKind.accessory),
  GlobalExerciseDef('Hollow Body Holds', 'abs', ExerciseKind.accessory),
  GlobalExerciseDef('Dead Bugs', 'abs', ExerciseKind.accessory),
  GlobalExerciseDef('Russian Twists', 'abs', ExerciseKind.accessory),
  GlobalExerciseDef('Woodchoppers (Cable)', 'abs', ExerciseKind.accessory),
  GlobalExerciseDef('Pallof Press', 'abs', ExerciseKind.accessory),
  GlobalExerciseDef('Landmine Rotations', 'abs', ExerciseKind.accessory),

  // Calves
  GlobalExerciseDef(
    'Standing Calf Raises (Machine)',
    'calves',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Standing Calf Raises (Barbell)',
    'calves',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'Standing Calf Raises (Dumbbell)',
    'calves',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef('Seated Calf Raises', 'calves', ExerciseKind.accessory),
  GlobalExerciseDef('Donkey Calf Raises', 'calves', ExerciseKind.accessory),
  GlobalExerciseDef('Leg Press Calf Raises', 'calves', ExerciseKind.accessory),
  GlobalExerciseDef('Single-leg Calf Raises', 'calves', ExerciseKind.accessory),
  GlobalExerciseDef(
    'Smith Machine Calf Raises',
    'calves',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef('Tibialis Raises', 'calves', ExerciseKind.accessory),

  // Traps
  GlobalExerciseDef('Barbell Shrugs', 'back', ExerciseKind.accessory),
  GlobalExerciseDef('Dumbbell Shrugs', 'back', ExerciseKind.accessory),
  GlobalExerciseDef('Trap Bar Shrugs', 'back', ExerciseKind.accessory),
  GlobalExerciseDef('Behind-the-back Shrugs', 'back', ExerciseKind.accessory),
  GlobalExerciseDef('Scapular Pull-ups', 'back', ExerciseKind.accessory),
  GlobalExerciseDef('Prone Trap Raises', 'back', ExerciseKind.accessory),

  // Neck
  GlobalExerciseDef('Neck Flexion (Plate)', 'other', ExerciseKind.accessory),
  GlobalExerciseDef('Neck Extension (Plate)', 'other', ExerciseKind.accessory),
  GlobalExerciseDef('Neck Harness Work', 'other', ExerciseKind.accessory),

  // Lower Back
  GlobalExerciseDef('Jefferson Curls', 'back', ExerciseKind.accessory),

  // Hip Flexors
  GlobalExerciseDef('Psoas March', 'quads', ExerciseKind.accessory),
  GlobalExerciseDef(
    'Standing Cable Knee Raises',
    'quads',
    ExerciseKind.accessory,
  ),

  // Adductors
  GlobalExerciseDef('Adductor Machine', 'quads', ExerciseKind.accessory),
  GlobalExerciseDef('Copenhagen Plank', 'quads', ExerciseKind.accessory),

  // Abductors
  GlobalExerciseDef('Side-lying Leg Raises', 'glutes', ExerciseKind.accessory),

  // Serratus Anterior
  GlobalExerciseDef('Serratus Push-ups', 'chest', ExerciseKind.accessory),
  GlobalExerciseDef('Scapular Push-ups', 'chest', ExerciseKind.accessory),

  // Rotator Cuff
  GlobalExerciseDef(
    'External Rotation (Cable)',
    'shoulders',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'External Rotation (Dumbbell)',
    'shoulders',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef(
    'External Rotation (Banded)',
    'shoulders',
    ExerciseKind.accessory,
  ),
  GlobalExerciseDef('Scarecrows', 'shoulders', ExerciseKind.accessory),

  // Conditioning
  GlobalExerciseDef('Power Clean', 'other', ExerciseKind.compound),
  GlobalExerciseDef('Hang Clean', 'other', ExerciseKind.compound),
  GlobalExerciseDef('Full Clean', 'other', ExerciseKind.compound),
  GlobalExerciseDef('Power Snatch', 'other', ExerciseKind.compound),
  GlobalExerciseDef('Thrusters', 'other', ExerciseKind.compound),
  GlobalExerciseDef('Turkish Get-ups', 'other', ExerciseKind.compound),
  GlobalExerciseDef('Sled Pushes', 'other', ExerciseKind.compound),
  GlobalExerciseDef('Sled Pulls', 'other', ExerciseKind.compound),
  GlobalExerciseDef('Sandbag Carries', 'other', ExerciseKind.accessory),
  GlobalExerciseDef('Burpees', 'other', ExerciseKind.accessory),
  GlobalExerciseDef('Wall Balls', 'other', ExerciseKind.compound),
  GlobalExerciseDef('Battle Ropes', 'other', ExerciseKind.accessory),
];
