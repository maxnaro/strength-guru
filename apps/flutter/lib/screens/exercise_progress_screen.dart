import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../db/database.dart';
import '../providers.dart';
import '../services/block_records.dart';
import '../services/exercise_search.dart';
import '../services/exercise_summaries.dart';
import '../services/weekly_review.dart';
import '../theme/groups.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_forms.dart';
import '../theme/sg_list.dart';
import '../theme/sg_motion.dart';
import '../theme/tokens.dart';
import '../widgets/brand_mark.dart';
import '../widgets/week_chart.dart';

void _reloadOnChange(Ref ref, AppDatabase db) {
  final updates = db.tableUpdates().listen((_) => ref.invalidateSelf());
  ref.onDispose(updates.cancel);
}

final planWeeksProvider = FutureProvider.autoDispose
    .family<List<WeeklyReview>, Mesocycle>((ref, meso) async {
      final db = ref.watch(dbProvider);
      _reloadOnChange(ref, db);
      return [
        for (var week = 0; week < meso.numWeeks; week++)
          await loadWeeklyReview(db, meso, week),
      ];
    });

final _summaries = FutureProvider.autoDispose<List<ExerciseSummary>>((ref) {
  final db = ref.watch(dbProvider);
  _reloadOnChange(ref, db);
  return exerciseSummaries(db);
});

void openExerciseProgress(
  BuildContext context,
  Exercise exercise, {
  Mesocycle? plan,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => ExerciseProgressScreen(exercise: exercise, plan: plan),
  ),
);

class ExerciseList extends ConsumerStatefulWidget {
  const ExerciseList({super.key, this.plan});

  final Mesocycle? plan;

  @override
  ConsumerState<ExerciseList> createState() => _ExerciseListState();
}

class _ExerciseListState extends ConsumerState<ExerciseList> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ref
      .watch(_summaries)
      .when(
        loading: () => const Center(child: LoadingMark()),
        error: (_, _) => Center(
          child: SGButton.soft(
            label: 'Could not load exercises. Retry',
            onTap: () => ref.invalidate(_summaries),
          ),
        ),
        data: (summaries) => summaries.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(20),
                child: SGListMessage(
                  'No exercises yet. Log a set and the exercise appears here.',
                ),
              )
            : _searchable(summaries),
      );

  Widget _searchable(List<ExerciseSummary> summaries) {
    final matches = [
      for (final summary in summaries)
        if (matchesExerciseSearch(summary.exercise.name, _search.text)) summary,
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          child: SGTextInput(
            controller: _search,
            label: 'Search exercises',
            hint: 'Exercise name',
            onChanged: (_) => setState(() {}),
          ),
        ),
        Expanded(
          child: matches.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(20),
                  child: SGListMessage(
                    'No exercises match "${_search.text.trim()}".',
                  ),
                )
              : ListView.builder(
                  primary: false,
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  itemCount: matches.length,
                  itemBuilder: (context, index) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _row(matches[index]),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _row(ExerciseSummary summary) => SGListItem(
    key: ValueKey(summary.exercise.id),
    leading: SGGroupDot(MuscleGroupX.fromString(summary.exercise.group)),
    title: summary.exercise.name,
    subtitle: _latest(summary),
    trailing: const Icon(Icons.chevron_right),
    onTap: () =>
        openExerciseProgress(context, summary.exercise, plan: widget.plan),
  );

  String _latest(ExerciseSummary summary) {
    if (summary.latestEstimate case final session?) {
      final kilograms = NumberFormat('0.#').format(session.estimate);
      return 'Est. 1RM $kilograms kg · ${_date(session.date)}';
    }
    if (summary.latestReps case final session?) {
      return 'Best ${session.reps} reps · ${_date(session.date)}';
    }
    return 'No reps logged · ${_date(summary.lastTrained)}';
  }

  String _date(DateTime date) => DateFormat(
    date.year == DateTime.now().year ? 'd MMM' : 'd MMM yyyy',
  ).format(date);
}

class ExerciseProgressScreen extends ConsumerStatefulWidget {
  const ExerciseProgressScreen({super.key, required this.exercise, this.plan});

  final Exercise exercise;
  final Mesocycle? plan;

  @override
  ConsumerState<ExerciseProgressScreen> createState() =>
      _ExerciseProgressScreenState();
}

class _ExerciseProgressScreenState
    extends ConsumerState<ExerciseProgressScreen> {
  TrendMetric? _metric;
  final _trendGrowth = SGCue();

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final active = widget.plan == null ? ref.watch(activeMesoProvider) : null;
    final plan = widget.plan ?? active?.value;
    final weeks = plan == null ? null : ref.watch(planWeeksProvider(plan));
    final summaries = ref.watch(_summaries);
    final loading =
        (active?.isLoading ?? false) && !active!.hasValue ||
        (weeks?.isLoading ?? false) && !weeks!.hasValue ||
        summaries.isLoading && !summaries.hasValue;
    final failed =
        (active?.hasError ?? false) ||
        (weeks?.hasError ?? false) ||
        summaries.hasError;
    return Scaffold(
      appBar: sgAppBar(context, 'Exercise progress'),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(
                  'PROGRESS / ${widget.exercise.group.toUpperCase()}',
                  style: SGText.mono(12, color: p.textDim, ls: 0.8),
                ),
                const SizedBox(height: 10),
                Text(
                  widget.exercise.name,
                  style: SGText.display(31, color: p.text),
                ),
                const SizedBox(height: 20),
                if (failed)
                  SGButton.soft(
                    label: 'Could not load progress. Retry',
                    onTap: () {
                      ref.invalidate(activeMesoProvider);
                      ref.invalidate(planWeeksProvider);
                      ref.invalidate(_summaries);
                    },
                  )
                else if (loading)
                  const LinearProgressIndicator()
                else
                  ..._trends(
                    plan,
                    weeks?.value ?? const [],
                    summaries.requireValue
                        .where((s) => s.exercise.id == widget.exercise.id)
                        .firstOrNull,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _trends(
    Mesocycle? plan,
    List<WeeklyReview> weeks,
    ExerciseSummary? summary,
  ) {
    if (summary == null) {
      return const [
        SGListMessage('Log a set of this exercise to see its progress.'),
      ];
    }
    final p = pal(context);
    final id = widget.exercise.id;
    final inPlan = weeks.any(
      (week) => week.loggedSets.any((set) => set.exercise.id == id),
    );
    final hasEstimate = inPlan
        ? weeks.any((week) => TrendMetric.estimate.best(week, id) != null)
        : summary.latestEstimate != null;
    final metric =
        _metric ?? (hasEstimate ? TrendMetric.estimate : TrendMetric.reps);
    final unit = metric == TrendMetric.reps ? ' reps' : ' kg';
    return [
      Wrap(
        spacing: 8,
        children: [
          for (final option in TrendMetric.values)
            ChoiceChip(
              label: Text(option.label),
              selected: metric == option,
              onSelected: (_) => setState(() => _metric = option),
            ),
        ],
      ),
      const SizedBox(height: 16),
      if (inPlan)
        ..._planTrend(plan!, weeks, metric, unit)
      else
        SGListMessage(
          plan == null
              ? 'No active plan.'
              : widget.plan == null
              ? 'Nothing logged for this exercise in the current plan.'
              : 'Nothing logged for this exercise in ${plan.name}.',
        ),
      const SizedBox(height: 16),
      ExpansionTile(
        key: ValueKey(metric),
        initiallyExpanded: !inPlan,
        title: Text(
          'Records across plans',
          style: SGText.display(18, color: p.text),
        ),
        subtitle: Text(
          'Best ${metric.label} from completed sets in each plan. Ties share the record.',
        ),
        children: [_PlanRecords(id, metric, unit)],
      ),
    ];
  }

  List<Widget> _planTrend(
    Mesocycle plan,
    List<WeeklyReview> weeks,
    TrendMetric metric,
    String unit,
  ) {
    final p = pal(context);
    final best = [
      for (final week in weeks) metric.best(week, widget.exercise.id),
    ];
    final values = [
      for (final set in best) set == null ? null : metric.value(set),
    ];
    return [
      WeekChart(
        title: switch (metric) {
          TrendMetric.estimate => 'Best estimated 1RM · kg',
          TrendMetric.load => 'Heaviest load · kg',
          TrendMetric.reps => 'Most reps',
        },
        values: values,
        growth: _trendGrowth,
        deloadWeeks: plan.deloadWeeks
            .split(',')
            .map(int.tryParse)
            .nonNulls
            .toSet(),
      ),
      if (metric == TrendMetric.estimate)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(
            'Epley estimate = load × (1 + (reps + RIR) ÷ 30)',
            style: SGText.body(13, color: p.textDim),
          ),
        ),
      const SizedBox(height: 20),
      Text('Best working sets', style: SGText.display(18, color: p.text)),
      if (best.every((s) => s == null))
        const SGListMessage('No recorded sets for this metric.'),
      for (final (i, set) in best.indexed.toList().reversed)
        if (set != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SGListItem(
              title: 'Week ${i + 1}',
              subtitle:
                  '${set.weight == null ? "" : "${NumberFormat("0.##").format(set.weight)} kg × "}${set.reps ?? "—"} reps${set.rir == null ? "" : " · ${set.rir} RIR"}',
              trailing: Text('${NumberFormat("0.#").format(values[i])}$unit'),
            ),
          ),
    ];
  }
}

final _records = FutureProvider.autoDispose
    .family<List<BlockRecord>, (String, TrendMetric)>((ref, key) {
      final db = ref.watch(dbProvider);
      _reloadOnChange(ref, db);
      return blockRecords(db, key.$1, key.$2);
    });

class _PlanRecords extends ConsumerWidget {
  const _PlanRecords(this.exerciseId, this.metric, this.unit);
  final String exerciseId;
  final TrendMetric metric;
  final String unit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = _records((exerciseId, metric));
    return ref
        .watch(provider)
        .when(
          loading: () => const LinearProgressIndicator(),
          error: (_, _) => SGButton.soft(
            label: 'Retry plan comparison',
            onTap: () => ref.invalidate(provider),
          ),
          data: (records) {
            if (records.isEmpty) {
              return const SGListMessage('No working sets for this metric.');
            }
            final highest = records
                .map((r) => r.score)
                .reduce((a, b) => a > b ? a : b);
            return Column(
              children: [
                for (final record in records)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SGListItem(
                      title: record.block.name,
                      subtitle: DateFormat(
                        'd MMM yyyy',
                      ).format(record.block.startDate),
                      trailing: Text(
                        '${record.score == highest ? "Best · " : ""}${NumberFormat("0.#").format(record.score)}$unit',
                      ),
                    ),
                  ),
              ],
            );
          },
        );
  }
}
