import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../db/queries.dart';
import '../providers.dart';
import '../services/exercise_alternatives.dart';
import '../theme/groups.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_forms.dart';
import '../theme/sg_motion.dart';
import '../theme/tokens.dart';
import 'guide_sheet.dart';
import 'brand_mark.dart';

Future<void> showExercisePickerSheet(
  BuildContext context,
  ExercisePicker picker,
) => showSGSheet<void>(
  context,
  maxHeightFraction: 0.8,
  childIsSliver: true,
  child: picker,
);

class ExercisePicker extends ConsumerStatefulWidget {
  final MuscleGroup defaultGroup;
  final Set<String> excludeIds;
  final ValueChanged<Exercise> onSelected;
  final bool showLastDone;
  final List<ExerciseAlternative> alternatives;

  const ExercisePicker({
    super.key,
    required this.defaultGroup,
    this.excludeIds = const {},
    this.showLastDone = false,
    this.alternatives = const [],
    required this.onSelected,
  });

  @override
  ConsumerState<ExercisePicker> createState() => _ExercisePickerState();
}

class _ExercisePickerState extends ConsumerState<ExercisePicker> {
  final _nameCtrl = TextEditingController();
  late MuscleGroup _pickedGroup = widget.defaultGroup;
  String? _addError;
  bool _adding = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl.addListener(_onNameChanged);
  }

  void _onNameChanged() => setState(() => _addError = null);

  @override
  void dispose() {
    _nameCtrl.removeListener(_onNameChanged);
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleAddCustom() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty || _adding) return;
    setState(() => _adding = true);

    try {
      final ex = await ref
          .read(dbProvider)
          .findOrCreateExerciseByName(name, _pickedGroup.name);
      if (!mounted) return;
      ref.invalidate(allExercisesProvider);
      widget.onSelected(ex);
    } catch (error) {
      if (mounted) setState(() => _addError = '$error');
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final exercisesAsync = ref.watch(allExercisesProvider);
    final name = _nameCtrl.text.trim();
    final query = name.toLowerCase();
    final canAdd =
        query.isNotEmpty &&
        exercisesAsync.hasValue &&
        !exercisesAsync.requireValue.any((e) => e.name.toLowerCase() == query);

    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(child: _controls(context, canAdd ? name : null)),
        exercisesAsync.when(
          data: (list) => SliverList.list(children: _results(context, list)),
          loading: () =>
              const SliverToBoxAdapter(child: Center(child: LoadingMark())),
          error: (error, _) => SliverToBoxAdapter(child: Text('Error: $error')),
        ),
      ],
    );
  }

  Widget _controls(BuildContext context, String? newName) {
    final p = pal(context);
    final gap = MediaQuery.textScalerOf(context).scale(16) / 2;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SGTextInput(
          controller: _nameCtrl,
          label: 'Search or add',
          hint: 'Exercise name',
        ),
        SizedBox(height: gap),
        _GroupChips(
          selected: _pickedGroup,
          onSelected: (group) => setState(() => _pickedGroup = group),
        ),
        if (newName != null) ...[
          SizedBox(height: gap),
          SGButton.soft(
            label: 'Add "$newName" to ${_pickedGroup.label}',
            leadingIcon: Icon(Icons.add, size: 18, color: p.text),
            color: p.text,
            fullWidth: true,
            onTap: _adding ? null : _handleAddCustom,
          ),
        ],
        if (_addError case final error?) ...[
          SizedBox(height: gap),
          Text(error, style: SGText.body(13, color: p.warn)),
        ],
        SizedBox(height: gap * 2),
      ],
    );
  }

  List<Widget> _results(BuildContext context, List<Exercise> exercises) {
    final p = pal(context);
    final name = _nameCtrl.text.trim();
    final words = name.toLowerCase().split(RegExp(r'\s+'));
    final recommendations = name.isEmpty && _pickedGroup == widget.defaultGroup
        ? widget.alternatives
        : const <ExerciseAlternative>[];
    final hiddenIds = {
      ...widget.excludeIds,
      for (final item in recommendations) item.exercise.id,
    };
    final matches = exercises.where((exercise) {
      final candidate = exercise.name.toLowerCase();
      return !hiddenIds.contains(exercise.id) &&
          words.every(candidate.contains);
    });
    final sameGroup = matches.where((e) => e.group == _pickedGroup.name);
    final otherGroups = name.isEmpty
        ? const <Exercise>[]
        : matches.where((e) => e.group != _pickedGroup.name);

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: Semantics(
        header: true,
        child: Text(text, style: SGText.mono(10, color: p.textFaint)),
      ),
    );

    return [
      if (recommendations.isNotEmpty) ...[
        heading('SUGGESTED ALTERNATIVES'),
        for (final item in recommendations)
          _row(item.exercise, reason: item.reason),
      ],
      if (sameGroup.isNotEmpty) ...[
        heading('${_pickedGroup.label.toUpperCase()} EXERCISES'),
        for (final exercise in sameGroup) _row(exercise),
      ],
      if (otherGroups.isNotEmpty) ...[
        heading('OTHER GROUPS'),
        for (final exercise in otherGroups) _row(exercise, showGroup: true),
      ],
      if (name.isNotEmpty && sameGroup.isEmpty && otherGroups.isEmpty)
        Text(
          'No exercises match "$name".',
          style: SGText.body(14, color: p.textDim),
        ),
    ];
  }

  Widget _row(Exercise exercise, {String? reason, bool showGroup = false}) =>
      _ExerciseRow(
        exercise,
        key: ValueKey(exercise.id),
        reason: reason,
        showGroup: showGroup,
        showLastDone: widget.showLastDone,
        onTap: () => widget.onSelected(exercise),
      );
}

class _GroupChips extends StatefulWidget {
  const _GroupChips({required this.selected, required this.onSelected});

  final MuscleGroup selected;
  final ValueChanged<MuscleGroup> onSelected;

  @override
  State<_GroupChips> createState() => _GroupChipsState();
}

class _GroupChipsState extends State<_GroupChips> {
  final _chipKeys = {
    for (final group in MuscleGroup.values) group: GlobalKey(),
  };
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _showSelected();
  }

  @override
  void didUpdateWidget(_GroupChips oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) _showSelected();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _showSelected() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final chip = _chipKeys[widget.selected]?.currentContext;
      final renderObject = chip?.findRenderObject();
      if (!mounted || chip == null || renderObject == null) return;
      Scrollable.of(chip).position.ensureVisible(
        renderObject,
        alignment: 0.5,
        duration: SGMotion.of(context, SGMotion.scroll),
        curve: Curves.easeInOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(
        context,
      ).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
      child: Scrollbar(
        controller: _scroll,
        thumbVisibility: true,
        child: SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            spacing: 8,
            children: [
              for (final group in MuscleGroup.values)
                if (group != MuscleGroup.rest)
                  ChoiceChip(
                    key: _chipKeys[group],
                    label: Text(group.label),
                    selected: widget.selected == group,
                    onSelected: (_) => widget.onSelected(group),
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    visualDensity: VisualDensity.standard,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(SGRadius.btn),
                    ),
                    backgroundColor: p.chipBg,
                    selectedColor: group.color,
                    showCheckmark: true,
                    checkmarkColor: contrastForeground(group.color),
                    labelStyle: SGText.body(
                      13,
                      weight: FontWeight.w600,
                      color: widget.selected == group
                          ? contrastForeground(group.color)
                          : p.textDim,
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExerciseRow extends ConsumerWidget {
  final Exercise exercise;
  final VoidCallback onTap;
  final String? reason;

  final bool showLastDone;
  final bool showGroup;

  const _ExerciseRow(
    this.exercise, {
    super.key,
    required this.onTap,
    required this.showLastDone,
    required this.showGroup,
    this.reason,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = pal(context);
    final group = MuscleGroupX.fromString(exercise.group);
    final last = showLastDone
        ? ref.watch(suggestedSetProvider(PrevSetKey(exercise.id, 0)))
        : null;
    final done = last?.value;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            SGGroupDot(group, size: 10),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(exercise.name, style: SGText.body(16, color: p.text)),
                  if (reason case final details?)
                    Text(details, style: SGText.body(12, color: p.textDim)),
                  if (last?.hasValue ?? false)
                    Text(
                      done == null
                          ? 'Never done'
                          : 'Last ${done.weight ?? 0} kg × ${done.reps ?? 0}',
                      style: SGText.body(12, color: p.textDim),
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Exercise guide for ${exercise.name}',
              icon: Icon(
                Icons.play_circle_outline,
                color: p.textFaint,
                size: 20,
              ),
              onPressed: () => GuideSheet.show(context, exercise.name),
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            ),
            if (showGroup) ...[
              const SizedBox(width: 8),
              Text(
                group.label.toUpperCase(),
                style: SGText.mono(10, color: p.textFaint),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
