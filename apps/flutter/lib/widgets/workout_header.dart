import 'package:flutter/material.dart';

import '../services/workout_day.dart';
import '../services/workout_layout.dart';
import '../theme/fitted_font_size.dart';
import '../theme/groups.dart';
import '../theme/sg_celebration.dart';
import '../theme/sg_motion.dart';
import '../theme/tokens.dart';
import 'sync_status.dart';

class WorkoutProgressBar extends StatelessWidget {
  const WorkoutProgressBar({
    super.key,
    required this.progress,
    required this.celebration,
  });

  final List<SetProgress> progress;
  final Animation<double> celebration;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Workout progress',
    value:
        '${progress.where((set) => set.done).length} of ${progress.length} sets',
    child: RepaintBoundary(
      child: SGBarMotion(
        fractions: {
          for (final (i, set) in progress.indexed) i: set.done ? 1 : 0,
        },
        builder: (context, fraction) => Row(
          children: [
            for (final (i, set) in progress.indexed)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: SGRipple(
                    animation: celebration,
                    index: i,
                    count: progress.length,
                    child: SGBar.horizontal(
                      height: 4,
                      fraction: fraction(i),
                      color: MuscleGroupX.fromString(set.muscleGroup).color,
                      track: pal(context).railBg,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class WorkoutHeader extends StatelessWidget {
  const WorkoutHeader({
    super.key,
    required this.title,
    required this.workout,
    required this.celebration,
    required this.fixedHeight,
  });

  final String title;
  final WorkoutDay workout;
  final Animation<double> celebration;
  final bool fixedHeight;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 6,
    children: [
      _titleRow(context),
      WorkoutProgressBar(progress: workout.progress, celebration: celebration),
    ],
  );

  Widget _titleRow(BuildContext context) => PhoneTitleRow(
    title: _title(context),
    count: '${workout.loggedSets} / ${workout.progress.length}',
    fixedHeight: fixedHeight,
  );

  Widget _title(BuildContext context) {
    final text = workout.complete ? 'Workout complete' : title;
    final style = PhoneTitleRow.style(context);
    final heading = fixedHeight
        ? FittedText(text, maxLines: 2, style: style)
        : Text(text, style: style);
    return workout.complete
        ? SGSettle(animation: celebration, child: heading)
        : heading;
  }
}

class PhoneTitleRow extends StatelessWidget {
  const PhoneTitleRow({
    super.key,
    required this.title,
    this.count,
    this.fixedHeight = false,
  });

  static TextStyle style(BuildContext context) =>
      SGText.display(24, ls: -.9, lh: 1.17, color: pal(context).text);

  final Widget title;
  final String? count;
  final bool fixedHeight;

  @override
  Widget build(BuildContext context) {
    if (fixedHeight) return _singleLine(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: workoutRowExtent),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        heightFactor: 1,
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [title, _details(context)],
          ),
        ),
      ),
    );
  }

  Widget _singleLine(BuildContext context) => SizedBox(
    height:
        workoutRowExtent * workoutLayoutScale(MediaQuery.textScalerOf(context)),
    child: Row(
      spacing: 8,
      children: [
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: title,
          ),
        ),
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width / 2,
          ),
          child: _details(context),
        ),
      ],
    ),
  );

  Widget _details(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 8,
    children: [
      const Flexible(child: SyncStatus(onlyWhenNeeded: true)),
      if (count case final count?)
        Text(count, style: SGText.body(12, color: pal(context).textDim)),
    ],
  );
}
