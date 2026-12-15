import 'package:flutter/material.dart';

import '../theme/sg_forms.dart';
import '../theme/tokens.dart';

enum ExperienceLevel { beginner, intermediate, advanced }

enum TrainingGoal { strength, hypertrophy, mix }

class TrainingPreferences extends StatelessWidget {
  const TrainingPreferences({
    super.key,
    required this.experience,
    required this.goal,
    required this.onExperienceChanged,
    required this.onGoalChanged,
  });

  final ExperienceLevel experience;
  final TrainingGoal goal;
  final ValueChanged<ExperienceLevel> onExperienceChanged;
  final ValueChanged<TrainingGoal> onGoalChanged;

  @override
  Widget build(BuildContext context) {
    final label = SGText.body(13, color: pal(context).textDim);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Experience Level', style: label),
        const SizedBox(height: 8),
        SGChoiceRow<ExperienceLevel>(
          value: experience,
          options: const [
            (ExperienceLevel.beginner, 'Beginner', '< 1 yr'),
            (ExperienceLevel.intermediate, 'Intermediate', '1–4 yrs'),
            (ExperienceLevel.advanced, 'Advanced', '4+ yrs'),
          ],
          onChanged: onExperienceChanged,
        ),
        const SizedBox(height: 24),
        Text('Goal', style: label),
        const SizedBox(height: 8),
        SGChoiceRow<TrainingGoal>(
          value: goal,
          options: const [
            (TrainingGoal.strength, 'Strength', '1–6 reps'),
            (TrainingGoal.hypertrophy, 'Hypertrophy', '6–15 reps'),
            (TrainingGoal.mix, 'Mix', 'blend'),
          ],
          onChanged: onGoalChanged,
        ),
      ],
    );
  }
}
