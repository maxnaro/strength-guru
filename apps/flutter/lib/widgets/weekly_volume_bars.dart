import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/weekly_review.dart';
import '../theme/groups.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_list.dart';
import '../theme/sg_motion.dart';
import '../theme/sg_toggle.dart';
import '../theme/tokens.dart';

class WeeklyVolumeBars extends StatelessWidget {
  const WeeklyVolumeBars({super.key, required this.review, this.growth});

  final WeeklyReview review;
  final SGCue? growth;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final groups = review.byGroup.entries.toList()
      ..sort((a, b) => b.value.planned.compareTo(a.value.planned));
    final countStyle = SGText.mono(15, color: p.text);
    final countWidth = _widestText(context, [
      for (final entry in groups) _count(entry.value),
    ], countStyle);

    return SGBarMotion(
      growth: growth,
      fractions: {
        for (final MapEntry(key: group, value: sets) in groups)
          group: sets.planned == 0
              ? 0
              : (sets.completed / sets.planned).clamp(0.0, 1.0),
      },
      builder: (context, fraction) => Column(
        children: [
          for (final entry in groups)
            Semantics(
              button: true,
              label:
                  '${entry.key.label}, ${entry.value.completed} completed, '
                  '${entry.value.planned} planned. Show sets',
              excludeSemantics: true,
              onTap: () => _showSets(context, entry.key),
              child: InkWell(
                onTap: () => _showSets(context, entry.key),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: Text(
                          entry.key.label,
                          style: SGText.body(15, color: p.text),
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: RepaintBoundary(
                            child: SGBar.horizontal(
                              height: 9,
                              fraction: fraction(entry.key),
                              color: entry.key.color,
                              track: p.railBg,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: countWidth,
                        child: Text(
                          _count(entry.value),
                          textAlign: TextAlign.end,
                          softWrap: false,
                          style: countStyle,
                        ),
                      ),
                      Icon(Icons.chevron_right, size: 18, color: p.textDim),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _count(({int planned, int completed}) sets) =>
      '${sets.completed} / ${sets.planned}';

  double _widestText(
    BuildContext context,
    List<String> texts,
    TextStyle style,
  ) {
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    );
    var widest = 0.0;
    for (final text in texts) {
      painter.text = TextSpan(
        text: text,
        style: DefaultTextStyle.of(context).style.merge(style),
      );
      painter.layout();
      widest = math.max(widest, painter.width);
    }
    painter.dispose();
    return widest.ceilToDouble();
  }

  void _showSets(BuildContext context, MuscleGroup group) {
    showSGSheet<void>(
      context,
      child: _VolumeSources(
        group: group,
        completed: review.completedByGroup[group] ?? const [],
        planned: review.plannedByGroup[group] ?? const [],
      ),
    );
  }
}

class _VolumeSources extends StatefulWidget {
  const _VolumeSources({
    required this.group,
    required this.completed,
    required this.planned,
  });

  final MuscleGroup group;
  final List<VolumeSet> completed;
  final List<VolumeSet> planned;

  @override
  State<_VolumeSources> createState() => _VolumeSourcesState();
}

class _VolumeSourcesState extends State<_VolumeSources> {
  late bool showPlan = widget.completed.isEmpty;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final sets = showPlan ? widget.planned : widget.completed;
    final groups = <(int, String), List<VolumeSet>>{};
    for (final set in sets) {
      (groups[(set.day, set.exercise)] ??= []).add(set);
    }
    final keys = groups.keys.toList()..sort((a, b) => a.$1.compareTo(b.$1));
    final done = widget.completed.length;
    final planned = widget.planned.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${widget.group.label} sets',
                style: SGText.display(20, color: p.text),
              ),
            ),
            IconButton(
              tooltip: 'Close',
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        if (planned > 0)
          SGProgressRail(
            height: 8,
            progress: done / planned,
            color: widget.group.color,
          ),
        SGToggle<bool>(
          first: (false, 'Completed ($done)'),
          second: (true, 'Planned ($planned)'),
          selected: showPlan,
          onChanged: (value) => setState(() => showPlan = value),
        ),
        if (sets.isEmpty)
          SGListMessage(
            showPlan
                ? 'No sets planned for this week.'
                : 'No sets completed this week.',
          ),
        for (final key in keys)
          _ExerciseSets(
            sets: groups[key]!..sort((a, b) => a.index.compareTo(b.index)),
            group: widget.group,
          ),
      ],
    );
  }
}

class _ExerciseSets extends StatelessWidget {
  const _ExerciseSets({required this.sets, required this.group});
  final List<VolumeSet> sets;
  final MuscleGroup group;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final hasLoad = sets.any((s) => s.weight != null);
    final hasEffort = sets.any((s) => s.rir != null);
    final large = MediaQuery.textScalerOf(context).scale(14) > 20;
    final accent = p.readableGroupColor(group.color);
    final columns = ['Set', if (hasLoad) 'kg', 'Reps', if (hasEffort) 'RIR'];
    Widget setRow(VolumeSet s) {
      final values = [
        '${s.index + 1}',
        if (hasLoad)
          s.weight?.toString().replaceFirst(RegExp(r'\.0$'), '') ?? '—',
        s.reps?.toString() ?? '—',
        if (hasEffort) s.rir?.toString() ?? '—',
      ];
      final labels = [
        for (final (i, v) in values.indexed)
          i == 0
              ? 'Set $v'
              : '$v ${columns[i] == "Reps" ? "reps" : columns[i]}',
      ];
      return Semantics(
        container: true,
        excludeSemantics: true,
        label: labels.join(', '),
        child: large
            ? Wrap(
                spacing: 16,
                children: [
                  for (final label in labels)
                    Text(label, style: SGText.body(14, color: p.text)),
                ],
              )
            : Row(
                children: [
                  for (final (i, v) in values.indexed)
                    Expanded(
                      child: Text(
                        v,
                        textAlign: i == 0 ? TextAlign.start : TextAlign.end,
                        style: SGText.mono(
                          16,
                          color: i == 0 ? p.textDim : p.text,
                          weight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
      );
    }

    return SGPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  sets.first.exercise,
                  style: SGText.display(17, color: p.text),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Day ${sets.first.day + 1}',
                style: SGText.body(14, weight: FontWeight.w800, color: accent),
              ),
            ],
          ),
          if (!large)
            Row(
              children: [
                for (final label in columns)
                  Expanded(
                    child: Text(
                      label,
                      textAlign: label == 'Set'
                          ? TextAlign.start
                          : TextAlign.end,
                      style: SGText.body(13, color: p.textDim),
                    ),
                  ),
              ],
            ),
          for (final s in sets) ...[
            Divider(height: 1, color: p.border),
            setRow(s),
          ],
        ],
      ),
    );
  }
}
