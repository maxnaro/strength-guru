import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:strength_guru_core/services/supersets.dart';

import '../db/database.dart';
import '../db/queries.dart';
import '../providers.dart';
import '../services/day_supersets.dart';
import '../theme/groups.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_forms.dart';
import '../theme/tokens.dart';
import 'exercise_picker.dart';
import 'brand_mark.dart';
import 'workout_exercise_list.dart';

class _SlotItem {
  final Exercise exercise;
  String? slotId;
  Object? superset;
  _SlotItem({required this.exercise, this.slotId, this.superset});
}

class DayProgramEditor extends ConsumerStatefulWidget {
  final Mesocycle meso;
  final int dayIdx;

  const DayProgramEditor({super.key, required this.meso, required this.dayIdx});

  @override
  ConsumerState<DayProgramEditor> createState() => _DayProgramEditorState();
}

class _DayProgramEditorState extends ConsumerState<DayProgramEditor> {
  List<_SlotItem>? _items;
  bool _initialized = false;
  bool _hadSupersets = false;
  late TextEditingController _labelController;

  @override
  void initState() {
    super.initState();
    _labelController = TextEditingController();
  }

  @override
  void dispose() {
    _labelController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final key = ProgramDayKey(widget.meso.id, widget.dayIdx);
    final asyncExs = ref.watch(programDayExercisesProvider(key));
    final daySettingsAsync = ref.watch(programDayProvider(key));

    final supersets = ref.watch(
      daySupersetsProvider(DayKey(widget.meso.id, 0, widget.dayIdx)),
    );

    if (!_initialized &&
        asyncExs.hasValue &&
        daySettingsAsync.hasValue &&
        supersets.hasValue) {
      _items = _grouped(asyncExs.value!, supersets.value!.planned);
      _hadSupersets = supersets.value!.planned.isNotEmpty;
      _labelController.text = daySettingsAsync.value?.label ?? '';
      _initialized = true;
    }

    if (_items == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(child: LoadingMark()),
      );
    }

    final labels = {
      for (final (letter, group) in _supersets.indexed)
        for (final (position, item) in group.indexed)
          item: '${String.fromCharCode(65 + letter)}${position + 1}',
    };

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SGSectionLabel(
          DateFormat.EEEE().dateSymbols.WEEKDAYS[(widget.dayIdx + 1) % 7],
        ),
        const SizedBox(height: 4),
        Text('Edit training day', style: SGText.display(20, color: p.text)),
        const SizedBox(height: 16),
        SGTextInput(
          controller: _labelController,
          label: 'Split label',
          hint: 'Chest & shoulders',
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Text(
                'Exercise order',
                style: SGText.display(15, color: p.text),
              ),
            ),
            TextButton(
              onPressed: _resetToDefault,
              child: Text(
                'Reset to default',
                style: SGText.body(12, color: p.warn),
              ),
            ),
          ],
        ),
        Text(
          'Link an exercise with the one below it to make a superset.',
          style: SGText.body(12, color: p.textDim),
        ),
        ReorderableListView(
          shrinkWrap: true,
          buildDefaultDragHandles: false,
          physics: const NeverScrollableScrollPhysics(),
          onReorder: (oldIdx, newIdx) {
            setState(() {
              if (newIdx > oldIdx) newIdx -= 1;
              final item = _items!.removeAt(oldIdx);
              _items!.insert(newIdx, item);
              _regroupMoved(newIdx);
            });
          },
          children: [
            for (int i = 0; i < _items!.length; i++)
              _DraggableRow(
                key: ValueKey('${_items![i].slotId ?? 'new'}_$i'),
                index: i,
                exercise: _items![i].exercise,
                next: _items!.elementAtOrNull(i + 1)?.exercise,
                supersetLabel: labels[_items![i]],
                joined: _isJoined(i),
                onToggleJoin: () => setState(() => _toggleJoin(i)),
                onDelete: () => setState(() {
                  _items!.removeAt(i);
                  _dropSingles();
                }),
              ),
          ],
        ),
        const SizedBox(height: 12),
        SGButton.ghost(label: '+ Add exercise', onTap: _showPicker),
        const SizedBox(height: 24),
        SGButton.solid(label: 'Save changes', onTap: _save, fullWidth: true),
      ],
    );
  }

  static List<_SlotItem> _grouped(
    List<ExerciseSlotWithExercise> items,
    Supersets planned,
  ) {
    final groups = {
      for (final group in supersetsAmong(
        items.map((item) => item.slot.id),
        planned,
      ))
        for (final id in group) id: group,
    };
    final firsts = <String, ExerciseSlotWithExercise>{};
    for (final item in items) {
      firsts.putIfAbsent(item.slot.id, () => item);
    }
    return [
      for (final item in arrangeSupersets(
        items,
        (item) => item.slot.id,
        planned,
      ))
        _SlotItem(
          exercise: item.exercise,
          slotId: item.slot.id,
          superset: identical(firsts[item.slot.id], item)
              ? groups[item.slot.id]
              : null,
        ),
    ];
  }

  Iterable<List<_SlotItem>> get _supersets => groupBy(
    _items!.where((item) => item.superset != null),
    (item) => item.superset,
  ).values;

  bool _isJoined(int index) {
    final superset = _items![index].superset;
    return superset != null &&
        superset == _items!.elementAtOrNull(index + 1)?.superset;
  }

  void _toggleJoin(int index) {
    final upper = _items![index].superset;
    final below = _items!.skip(index + 1).toList();
    final joined = _isJoined(index);
    final lower = joined ? upper : below.first.superset;
    final superset = joined ? Object() : upper ?? Object();
    if (!joined) _items![index].superset = superset;
    below.first.superset ??= superset;
    for (final item in below) {
      if (lower != null && item.superset == lower) item.superset = superset;
    }
    _dropSingles();
  }

  void _regroupMoved(int index) {
    final item = _items![index];
    final above = index == 0 ? null : _items![index - 1].superset;
    final below = _items!.elementAtOrNull(index + 1)?.superset;
    if (above != null && above == below) {
      item.superset = above;
    } else if (item.superset != above && item.superset != below) {
      item.superset = null;
    }
    _dropSingles();
  }

  void _dropSingles() {
    for (final group in _supersets.toList()) {
      if (group.length == 1) group.single.superset = null;
    }
  }

  void _resetToDefault() async {
    final db = ref.read(dbProvider);
    await db.clearProgramDay(widget.meso.id, widget.dayIdx);
    _invalidate();
    if (mounted) Navigator.pop(context);
  }

  void _showPicker() {
    showExercisePickerSheet(
      context,
      ExercisePicker(
        defaultGroup: MuscleGroup.values[widget.dayIdx % 6],
        excludeIds: const {},
        onSelected: (ex) {
          setState(() => _items!.add(_SlotItem(exercise: ex)));
          Navigator.pop(context);
        },
      ),
    );
  }

  Future<void> _save() async {
    final db = ref.read(dbProvider);

    List<int> clobberedWeeks = [];
    for (int w = 1; w < widget.meso.numWeeks; w++) {
      final ov = await db.getDayOverride(widget.meso.id, w, widget.dayIdx);
      if (ov != null) clobberedWeeks.add(w + 1);
    }

    if (clobberedWeeks.isNotEmpty && mounted) {
      final proceed = await showSGConfirmation(
        context,
        title: 'Overwrite Overrides?',
        message:
            'This day has custom swaps in weeks ${clobberedWeeks.join(', ')}. Saving this day will overwrite them. Continue?',
        confirmLabel: 'Overwrite',
      );
      if (proceed != true) return;
    }

    final slotIds = <String>[];
    for (final item in _items!) {
      if (item.slotId == null) {
        final slot = await db.createExerciseSlot(
          widget.meso.id,
          item.exercise.id,
        );
        item.slotId = slot.id;
      }
      slotIds.add(item.slotId!);
    }

    final grouped = <String>{};
    final supersets = [
      for (final group in _supersets)
        [
          for (final item in group)
            if (grouped.add(item.slotId!)) item.slotId!,
        ],
    ].where((group) => group.length > 1).toList();
    if (_hadSupersets || supersets.isNotEmpty) {
      await db.setSupersets(
        widget.meso.id,
        widget.dayIdx,
        supersets,
        newSchedule: slotIds,
      );
    } else {
      await db.setWeekForwardOverride(
        widget.meso.id,
        0,
        widget.meso.numWeeks,
        widget.dayIdx,
        slotIds,
      );
      await db.setDayOverride(widget.meso.id, -1, widget.dayIdx, slotIds);
    }

    await db.upsertProgramDay(
      widget.meso.id,
      widget.dayIdx,
      _labelController.text.trim().isEmpty
          ? null
          : _labelController.text.trim(),
    );

    _invalidate();
    if (mounted) Navigator.pop(context);
  }

  void _invalidate() {
    final key = ProgramDayKey(widget.meso.id, widget.dayIdx);
    ref.invalidate(programDayExercisesProvider(key));
    ref.invalidate(programDayProvider(key));
    for (int w = 0; w < widget.meso.numWeeks; w++) {
      ref.invalidate(dayPlanProvider(DayKey(widget.meso.id, w, widget.dayIdx)));
      ref.invalidate(weekTargetsProvider(WeekKey(widget.meso.id, w)));
      ref.invalidate(
        sessionLogProvider(DayKey(widget.meso.id, w, widget.dayIdx)),
      );
    }
  }
}

class _DraggableRow extends StatelessWidget {
  final int index;
  final Exercise exercise;
  final Exercise? next;
  final String? supersetLabel;
  final bool joined;
  final VoidCallback onToggleJoin;
  final VoidCallback onDelete;

  const _DraggableRow({
    super.key,
    required this.index,
    required this.exercise,
    required this.next,
    required this.supersetLabel,
    required this.joined,
    required this.onToggleJoin,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final group = MuscleGroupX.fromString(exercise.group);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          ReorderableDragStartListener(
            index: index,
            child: Tooltip(
              message: 'Move ${exercise.name}',
              child: Icon(Icons.drag_indicator, color: p.textDim, size: 20),
            ),
          ),
          const SizedBox(width: 10),
          SGGroupDot(group, size: 6),
          const SizedBox(width: 8),
          if (supersetLabel case final label?)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: SupersetLabel(label),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(exercise.name, style: SGText.body(16, color: p.text)),
                Text(
                  group.label.toUpperCase(),
                  style: SGText.mono(10, color: p.textFaint),
                ),
              ],
            ),
          ),
          if (next case final next?)
            IconButton(
              tooltip: joined
                  ? 'Separate ${exercise.name} from ${next.name}'
                  : 'Superset ${exercise.name} with ${next.name}',
              icon: Icon(
                joined ? Icons.link_off : Icons.link,
                color: joined ? p.accentText : p.textDim,
                size: 18,
              ),
              onPressed: onToggleJoin,
            ),
          IconButton(
            tooltip: 'Remove ${exercise.name}',
            icon: Icon(Icons.close, color: p.textDim, size: 18),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}
