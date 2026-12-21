import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../db/database.dart';
import '../db/queries.dart';
import '../providers.dart';
import '../theme/groups.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_forms.dart';
import '../theme/tokens.dart';
import 'exercise_picker.dart';
import 'brand_mark.dart';

class _SlotItem {
  final Exercise exercise;
  String? slotId;
  _SlotItem({required this.exercise, this.slotId});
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

    if (!_initialized && asyncExs.hasValue && daySettingsAsync.hasValue) {
      _items = asyncExs.value!
          .map((e) => _SlotItem(exercise: e.exercise, slotId: e.slot.id))
          .toList();
      _labelController.text = daySettingsAsync.value?.label ?? '';
      _initialized = true;
    }

    if (_items == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(child: LoadingMark()),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          DateFormat.EEEE().dateSymbols.WEEKDAYS[(widget.dayIdx + 1) % 7],
          style: SGText.mono(11, color: p.textDim),
        ),
        const SizedBox(height: 4),
        Text('Edit training day', style: SGText.display(23, color: p.text)),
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
        ReorderableListView(
          shrinkWrap: true,
          buildDefaultDragHandles: false,
          physics: const NeverScrollableScrollPhysics(),
          onReorder: (oldIdx, newIdx) {
            setState(() {
              if (newIdx > oldIdx) newIdx -= 1;
              final item = _items!.removeAt(oldIdx);
              _items!.insert(newIdx, item);
            });
          },
          children: [
            for (int i = 0; i < _items!.length; i++)
              _DraggableRow(
                key: ValueKey('${_items![i].slotId ?? 'new'}_$i'),
                index: i,
                exercise: _items![i].exercise,
                onDelete: () => setState(() => _items!.removeAt(i)),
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

  void _resetToDefault() async {
    final db = ref.read(dbProvider);
    await db.clearProgramDay(widget.meso.id, widget.dayIdx);
    _invalidate();
    if (mounted) Navigator.pop(context);
  }

  void _showPicker() {
    showSGSheet(
      context,
      maxHeightFraction: 0.8,
      child: ExercisePicker(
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
            'This day has custom swaps in weeks ${clobberedWeeks.join(', ')}. Saving this program will overwrite them. Continue?',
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

    await db.setWeekForwardOverride(
      widget.meso.id,
      0,
      widget.meso.numWeeks,
      widget.dayIdx,
      slotIds,
    );
    await db.setDayOverride(widget.meso.id, -1, widget.dayIdx, slotIds);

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
  final VoidCallback onDelete;

  const _DraggableRow({
    super.key,
    required this.index,
    required this.exercise,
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
