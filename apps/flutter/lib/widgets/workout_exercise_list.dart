import 'dart:math' show min;

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';

import '../db/database.dart';
import '../providers.dart';
import '../services/body_weight_load.dart';
import '../services/workout_layout.dart';
import '../theme/fitted_font_size.dart';
import '../theme/groups.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_motion.dart';
import '../theme/tokens.dart';
import 'set_target.dart';

class ExerciseProgress {
  ExerciseProgress({
    required this.item,
    required List<SetEntry> entries,
    required this.setCount,
    required this.drafts,
  }) : _done = {
         for (final entry in entries)
           if (entry.done) entry.setIndex,
       };

  static const completeLabel = 'Complete';

  final ExerciseSlotWithExercise item;
  final int setCount;
  final Map<(String, int), SetInput> drafts;
  final Set<int> _done;

  int get doneCount => _done.length;

  String get tally => '$doneCount / $setCount';

  int? get nextOpenSet =>
      Iterable<int>.generate(setCount)
          .firstWhereOrNull((index) => !_done.contains(index));

  int? get openingSet => _draftSet ?? nextOpenSet;

  int get resumeSet => openingSet ?? 0;

  int? get _draftSet => drafts.keys
      .where((key) => key.$1 == item.slot.id && key.$2 < setCount)
      .lastOrNull
      ?.$2;

  String? get draft {
    final draft = drafts[(item.slot.id, resumeSet)];
    if (draft == null) return null;
    final unit = isPerHand(item.name) ? 'kg/hand' : 'kg';
    return [
      _done.contains(resumeSet) ? 'Unsaved edit' : 'Draft',
      if (draft.weight.isNotEmpty) '${draft.weight} $unit',
      if (draft.reps.isNotEmpty) '${draft.reps} reps',
      if (draft.rir.isNotEmpty) '${draft.rir} RIR',
    ].join(' · ');
  }
}

class WorkoutExerciseList extends StatefulWidget {
  const WorkoutExerciseList({
    super.key,
    required this.items,
    required this.entriesBySlot,
    required this.setCounts,
    required this.drafts,
    required this.selectedSlotId,
    required this.onSelect,
    this.supersetLabels = const {},
  });

  final List<ExerciseSlotWithExercise> items;
  final Map<String, List<SetEntry>> entriesBySlot;
  final Map<String, int> setCounts;
  final Map<(String, int), SetInput> drafts;
  final String? selectedSlotId;
  final Map<String, String> supersetLabels;
  final void Function(String slotId, int? setIndex) onSelect;

  @override
  State<WorkoutExerciseList> createState() => _WorkoutExerciseListState();
}

typedef _Viewport = ({
  double row,
  double height,
  int selected,
  String? slotId,
  int savedSets,
});

class _WorkoutExerciseListState extends State<WorkoutExerciseList> {
  ScrollController? _controller;
  _Viewport? _shown;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final scale = workoutLayoutScale(MediaQuery.textScalerOf(context));
    final row = workoutRowExtent * scale;
    return LayoutBuilder(
      builder: (context, bounds) {
        final height = min(bounds.maxHeight, row * widget.items.length);
        _follow((
          row: row,
          height: height,
          selected: _selectedIndex,
          slotId: widget.selectedSlotId,
          savedSets: _savedSets,
        ));
        return SizedBox(
          height: height,
          child: Material(
            color: p.surface,
            shape: RoundedRectangleBorder(
              side: BorderSide(color: p.border),
              borderRadius: BorderRadius.circular(SGRadius.card),
            ),
            borderOnForeground: false,
            clipBehavior: Clip.antiAlias,
            child: ListView.builder(
              controller: _controller,
              primary: false,
              padding: EdgeInsets.zero,
              itemExtent: row,
              itemCount: widget.items.length,
              itemBuilder: (context, index) => _row(index),
            ),
          ),
        );
      },
    );
  }

  int get _selectedIndex =>
      widget.items.indexWhere((item) => item.slot.id == widget.selectedSlotId);

  int get _savedSets => Object.hashAll([
    for (final entries in widget.entriesBySlot.values)
      ...entries.where((entry) => entry.done),
  ]);

  Widget _row(int index) {
    final item = widget.items[index];
    final slotId = item.slot.id;
    final progress = ExerciseProgress(
      item: item,
      entries: widget.entriesBySlot[slotId] ?? const [],
      setCount: widget.setCounts[slotId] ?? 0,
      drafts: widget.drafts,
    );
    final selected = _selectedIndex;
    return _ExerciseRow(
      key: ValueKey(slotId),
      progress: progress,
      supersetLabel: widget.supersetLabels[slotId],
      selected: index == selected,
      divided: index > 0 && index != selected && index - 1 != selected,
      onTap: () => widget.onSelect(slotId, progress.openingSet),
    );
  }

  void _follow(_Viewport viewport) {
    final shown = _shown;
    if (viewport == shown) return;
    _shown = viewport;
    if (shown == null) {
      _controller = ScrollController(
        initialScrollOffset: _revealing(viewport, 0),
      );
      return;
    }
    final moves =
        viewport.slotId != shown.slotId ||
        viewport.savedSets != shown.savedSets;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reveal(viewport, animate: moves);
    });
  }

  void _reveal(_Viewport viewport, {required bool animate}) {
    final position = _controller!.position;
    final offset = _revealing(
      viewport,
      position.pixels,
    ).clamp(position.minScrollExtent, position.maxScrollExtent);
    if (offset == position.pixels) return;
    if (animate && !MediaQuery.disableAnimationsOf(context)) {
      position.animateTo(
        offset,
        duration: SGMotion.scroll,
        curve: Curves.easeOut,
      );
    } else {
      position.jumpTo(offset);
    }
  }

  double _revealing(_Viewport viewport, double offset) {
    if (viewport.selected < 0) return offset;
    final top = viewport.selected * viewport.row;
    final lowest = top + viewport.row - viewport.height;
    if (offset > top) return top;
    return offset < lowest ? lowest : offset;
  }
}

class SupersetLabel extends StatelessWidget {
  const SupersetLabel(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) => Text(
    label,
    style: SGText.body(
      12,
      weight: FontWeight.w800,
      color: pal(context).accentText,
    ),
  );
}

class _ExerciseRow extends StatelessWidget {
  const _ExerciseRow({
    super.key,
    required this.progress,
    required this.supersetLabel,
    required this.selected,
    required this.divided,
    required this.onTap,
  });

  final ExerciseProgress progress;
  final String? supersetLabel;
  final bool selected;
  final bool divided;
  final VoidCallback onTap;

  String? get _draft => selected ? null : progress.draft;

  String get _label => [
    ?supersetLabel,
    progress.item.name,
    '${progress.doneCount} of ${progress.setCount} sets',
    if (progress.nextOpenSet == null) ExerciseProgress.completeLabel,
    ?_draft,
  ].join(', ');

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: _label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        animationDuration: Duration.zero,
        color: selected ? p.surface2 : Colors.transparent,
        shape: selected
            ? RoundedRectangleBorder(
                side: BorderSide(color: p.accent),
                borderRadius: BorderRadius.circular(SGRadius.card),
              )
            : Border(
                top: divided ? BorderSide(color: p.border) : BorderSide.none,
              ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: _content(context),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context) {
    final p = pal(context);
    return Row(
      children: [
        SGGroupDot(MuscleGroupX.fromString(progress.item.group), size: 6),
        const SizedBox(width: 8),
        if (supersetLabel case final label?)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: SupersetLabel(label),
          ),
        Expanded(child: _description(p)),
        const SizedBox(width: 8),
        Text(progress.tally, style: SGText.body(12, color: p.textDim)),
      ],
    );
  }

  Widget _description(SGPalette p) {
    final name = SGText.body(14, weight: FontWeight.w700, color: p.text);
    final draft = _draft;
    if (draft == null) {
      return FittedText(progress.item.name, maxLines: 2, style: name);
    }
    final detail = SGText.body(12, color: p.accentText);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (text, style) in [
          (progress.item.name, name),
          (draft, detail),
        ])
          Flexible(
            child: FittedText(
              text,
              maxLines: 2,
              style: style.copyWith(height: 1.2),
            ),
          ),
      ],
    );
  }
}
