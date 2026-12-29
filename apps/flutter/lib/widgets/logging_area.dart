import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../db/default_exercises.dart';
import '../providers.dart';
import '../services/workout_day.dart';
import '../services/workout_layout.dart';
import '../theme/fitted_font_size.dart';
import '../theme/tokens.dart';
import 'delete_set_confirmation.dart';
import 'rest_row.dart';
import 'rest_settings_section.dart';
import 'set_entry_form.dart';
import 'set_target.dart';
import 'workout_action.dart';
import 'workout_actions.dart';

class LoggingArea extends ConsumerWidget {
  const LoggingArea({
    super.key,
    required this.day,
    required this.kind,
    this.rest,
    required this.slotId,
    required this.exerciseName,
    required this.request,
    required this.setCount,
    this.openSets = const [],
    this.draft,
    this.showTarget = false,
    this.scrolling = false,
    this.note = '',
    required this.onDraft,
    required this.onLogSet,
    required this.onSwap,
    required this.onAddSet,
    this.onRemoveSet,
    this.onShowGuidance,
    required this.onGuide,
    required this.onViewProgress,
    required this.onGoToSet,
    required this.onChangeKind,
    required this.onCancelEdit,
    required this.onDeleteSet,
    this.onEditNote,
    this.onSuperset,
    this.onUndoSuperset,
  });

  final DayKey day;
  final ExerciseKind kind;
  final SetRest? rest;
  final String slotId;
  final String exerciseName;
  final SetTargetRequest? request;
  final int setCount;
  final List<OpenSet> openSets;
  final SetInput? draft;
  final bool showTarget;
  final bool scrolling;
  final String note;
  final ValueChanged<SetInput> onDraft;
  final Future<void> Function(double? weight, int reps, int rir) onLogSet;
  final VoidCallback onSwap;
  final VoidCallback onAddSet;
  final VoidCallback? onRemoveSet;
  final VoidCallback? onShowGuidance;
  final VoidCallback onGuide;
  final VoidCallback onViewProgress;
  final ValueChanged<int> onGoToSet;
  final ValueChanged<ExerciseKind> onChangeKind;
  final VoidCallback onCancelEdit;
  final ValueChanged<SetEntry> onDeleteSet;
  final VoidCallback? onEditNote;
  final VoidCallback? onSuperset;
  final VoidCallback? onUndoSuperset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inset = workoutInset(MediaQuery.sizeOf(context).width);
    return Material(
      color: pal(context).surface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RestRow(
            day: day,
            kind: rest?.kind ?? kind,
            nextInSuperset: rest?.next,
            idleTarget: request?.targetLine ?? '',
            showTarget: showTarget || (request?.editingSaved ?? true),
            stripInset: inset,
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: inset),
            child: switch (request) {
              final request? => _entry(context, ref, request),
              null => _finished(context, ref),
            },
          ),
        ],
      ),
    );
  }

  Widget _entry(
    BuildContext context,
    WidgetRef ref,
    SetTargetRequest request,
  ) => SetEntryForm(
    key: SetEntryFormKey(day, slotId, request.setIndex),
    request: request,
    setCount: setCount,
    draft: draft,
    onDraft: onDraft,
    onLogSet: onLogSet,
    fixedHeight: !scrolling,
    header: (form) => _SetRow(
      title: form.heading,
      exerciseName: exerciseName,
      note: note,
      error: form.error,
      scrolling: scrolling,
      actions: [
        if (request.initialEntry case final saved?)
          ..._editActions(context, form, saved),
        _menu(ref, form),
      ],
    ),
  );

  Widget _finished(BuildContext context, WidgetRef ref) {
    final scaler = MediaQuery.textScalerOf(context);
    final unused =
        (setFieldsExtent + logButtonExtent) * workoutLayoutScale(scaler);
    return Padding(
      padding: EdgeInsets.only(bottom: scrolling ? 0 : unused),
      child: _SetRow(
        title: 'All sets done',
        exerciseName: exerciseName,
        note: note,
        scrolling: scrolling,
        actions: [_menu(ref, null)],
      ),
    );
  }

  List<Widget> _editActions(
    BuildContext context,
    SetEntryFormState form,
    SetEntry saved,
  ) => [
    WorkoutTextAction(
      text: 'Cancel',
      label: 'Cancel',
      onTap: form.saving ? null : onCancelEdit,
      compact: !scrolling,
    ),
    WorkoutTextAction(
      text: 'Delete',
      label: 'Delete saved set ${saved.setIndex + 1}',
      onTap: form.saving ? null : () => _delete(context, form, saved),
      compact: !scrolling,
    ),
  ];

  Future<void> _delete(
    BuildContext context,
    SetEntryFormState form,
    SetEntry saved,
  ) async {
    final confirmed = await confirmSetDeletion(context, saved.setIndex);
    if (!confirmed || !form.mounted) return;
    form.discardDraft();
    onDeleteSet(saved);
  }

  Widget _menu(WidgetRef ref, SetEntryFormState? form) {
    final otherKind = ExerciseKind.values.firstWhere((other) => other != kind);
    PopupMenuItem<VoidCallback> item(String text, VoidCallback action) =>
        PopupMenuItem(value: action, child: Text(text));
    return SizedBox.square(
      dimension: 44,
      child: PopupMenuButton<VoidCallback>(
        tooltip: 'Exercise actions for $exerciseName',
        padding: EdgeInsets.zero,
        style: IconButton.styleFrom(
          alignment: Alignment.centerRight,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        icon: const Icon(Icons.more_vert, size: 20),
        onSelected: (action) => action(),
        itemBuilder: (_) => [
          if (request?.initialEntry == null) ...[
            item('Add set', onAddSet),
            item('Swap $exerciseName', onSwap),
            if (onSuperset case final onSuperset?)
              item('Superset with…', onSuperset),
          ],
          if (onUndoSuperset case final onUndoSuperset?)
            item('Undo superset', onUndoSuperset),
          if (form != null) item('Type a set', form.describeSet),
          if (onShowGuidance case final onShowGuidance?)
            item('Why this target?', onShowGuidance),
          if (onEditNote case final onEditNote?)
            item(note.isEmpty ? 'Add note' : 'Edit note', onEditNote),
          item('Exercise guide', onGuide),
          item('View progress', onViewProgress),
          for (final open in openSets)
            item(
              'Go to set ${open.setIndex + 1} · ${open.target}',
              () => onGoToSet(open.setIndex),
            ),
          if (onRemoveSet case final onRemoveSet?)
            item('Remove extra set', onRemoveSet),
          PopupMenuItem(
            enabled: !ref.read(restSettingSavingProvider),
            value: () => onChangeKind(otherKind),
            child: Text('Rest as ${otherKind.name}'),
          ),
        ],
      ),
    );
  }
}

class _SetRow extends StatelessWidget {
  const _SetRow({
    required this.title,
    required this.exerciseName,
    required this.note,
    this.error,
    required this.scrolling,
    required this.actions,
  });

  final String title;
  final String exerciseName;
  final String note;
  final String? error;
  final bool scrolling;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final scale = workoutLayoutScale(MediaQuery.textScalerOf(context));
    return Container(
      height: scrolling ? null : setRowExtent * scale,
      constraints: BoxConstraints(minHeight: setRowExtent * scale),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: pal(context).border)),
      ),
      child: scrolling ? _wrapping(context) : _singleLine(),
    );
  }

  Widget _singleLine() => Row(
    spacing: 5,
    children: [
      Expanded(
        child: switch (error) {
          final error? => _FittedError(title: title, error: error),
          null => _SetTitle(title: title, detail: _name),
        },
      ),
      ...actions,
    ],
  );

  Widget get _name => _ExerciseDetail(
    exerciseName,
    note: note,
    noteLines: scrolling ? null : 1,
  );

  Widget _wrapping(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          _SetTitle(
            title: title,
            detail: switch (error) {
              final error? => _SetError(error, style: _errorStyle(context)),
              null => _name,
            },
          ),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 5,
            runSpacing: 5,
            children: actions,
          ),
        ],
      ),
    ),
  );
}

TextStyle _errorStyle(BuildContext context) => DefaultTextStyle.of(
  context,
).style.merge(SGText.body(12, color: pal(context).warn).copyWith(height: 1.25));

class _FittedError extends StatelessWidget {
  const _FittedError({required this.title, required this.error});

  static const _titleExtent = 25.0;

  final String title;
  final String error;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final scaler = MediaQuery.textScalerOf(context);
      final row = bounds.biggest;
      final belowTitle = Size(
        row.width,
        row.height - _titleExtent * workoutLayoutScale(scaler),
      );
      final style = _errorStyle(context);
      if (textFits(context, error, style, belowTitle)) {
        return Align(
          alignment: Alignment.centerLeft,
          child: _SetTitle(
            title: title,
            detail: _SetError(error, style: style),
          ),
        );
      }
      final fitted = fitTextStyle(context, error, style, row);
      final lineHeight = scaler.scale(fitted.fontSize!) * fitted.height!;
      return Align(
        alignment: Alignment.centerLeft,
        child: _SetError(
          error,
          style: fitted,
          maxLines: row.height ~/ lineHeight,
        ),
      );
    },
  );
}

class _SetError extends StatelessWidget {
  const _SetError(this.error, {required this.style, this.maxLines});

  final String error;
  final TextStyle style;
  final int? maxLines;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      error,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
      style: style,
    ),
  );
}

class _ExerciseDetail extends StatelessWidget {
  const _ExerciseDetail(this.name, {required this.note, this.noteLines});

  final String name;
  final String note;
  final int? noteLines;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    if (note.isEmpty) return _line(name, p.textDim, 1);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _line(name, p.textDim, 1, height: 1.2),
        _line(note, p.text, noteLines, height: 1.2),
      ],
    );
  }

  Widget _line(String text, Color color, int? maxLines, {double? height}) =>
      Text(
        text,
        maxLines: maxLines,
        overflow: maxLines == null ? null : TextOverflow.ellipsis,
        style: SGText.body(12, color: color).copyWith(height: height),
      );
}

class _SetTitle extends StatelessWidget {
  const _SetTitle({required this.title, required this.detail});

  final String title;
  final Widget detail;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          title,
          style: SGText.display(17, ls: -.51, color: pal(context).text),
        ),
      ),
      detail,
    ],
  );
}
