import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/default_exercises.dart';
import '../providers.dart';
import '../services/workout_layout.dart';
import '../theme/sg_atoms.dart';
import '../theme/tokens.dart';
import 'rest_row.dart';
import 'rest_settings_section.dart';
import 'set_entry_form.dart';
import 'set_target.dart';
import 'workout_action.dart';

typedef OpenSet = ({int setIndex, String target});

class LoggingArea extends ConsumerWidget {
  const LoggingArea({
    super.key,
    required this.day,
    required this.kind,
    required this.slotId,
    required this.exerciseName,
    required this.request,
    required this.setCount,
    this.openSets = const [],
    this.draft,
    this.showTarget = false,
    this.scrolling = false,
    required this.onDraft,
    required this.onLogSet,
    required this.onSwap,
    required this.onAddSet,
    this.onRemoveSet,
    required this.onGuide,
    required this.onViewProgress,
    required this.onGoToSet,
    required this.onChangeKind,
    required this.onCancelEdit,
    required this.onDeleteSet,
  });

  final DayKey day;
  final ExerciseKind kind;
  final String slotId;
  final String exerciseName;
  final SetTargetRequest? request;
  final int setCount;
  final List<OpenSet> openSets;
  final SetInput? draft;
  final bool showTarget;
  final bool scrolling;
  final ValueChanged<SetInput> onDraft;
  final Future<void> Function(double? weight, int reps, int rir) onLogSet;
  final VoidCallback onSwap;
  final VoidCallback onAddSet;
  final VoidCallback? onRemoveSet;
  final VoidCallback onGuide;
  final VoidCallback onViewProgress;
  final ValueChanged<int> onGoToSet;
  final ValueChanged<ExerciseKind> onChangeKind;
  final VoidCallback onCancelEdit;
  final VoidCallback onDeleteSet;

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
            kind: kind,
            idleTarget: _idleTarget,
            showTarget: showTarget || request == null,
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

  String get _idleTarget => switch (request) {
    final request? =>
      'Target · ${request.targetReps} reps at ${request.targetRir} RIR',
    null => '',
  };

  Widget _entry(
    BuildContext context,
    WidgetRef ref,
    SetTargetRequest request,
  ) => SetEntryForm(
    key: ValueKey((slotId, request.setIndex)),
    request: request,
    setCount: setCount,
    draft: draft,
    onDraft: onDraft,
    onLogSet: onLogSet,
    fixedHeight: !scrolling,
    header: (form) => _SetRow(
      title: form.heading,
      exerciseName: exerciseName,
      error: form.error,
      scrolling: scrolling,
      actions: [
        if (request.editingSaved)
          ..._editActions(context, form, request)
        else
          ..._planActions,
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
        scrolling: scrolling,
        actions: [..._planActions, _menu(ref, null)],
      ),
    );
  }

  List<Widget> get _planActions => [
    WorkoutTextAction(
      text: 'Swap',
      label: 'Swap $exerciseName',
      onTap: onSwap,
      compact: !scrolling,
    ),
    WorkoutTextAction(
      text: '+ Set',
      label: 'Add set',
      onTap: onAddSet,
      compact: !scrolling,
    ),
  ];

  List<Widget> _editActions(
    BuildContext context,
    SetEntryFormState form,
    SetTargetRequest request,
  ) => [
    WorkoutTextAction(
      text: 'Cancel',
      label: 'Cancel',
      onTap: form.saving ? null : onCancelEdit,
      compact: !scrolling,
    ),
    WorkoutTextAction(
      text: 'Delete',
      label: 'Delete saved set ${request.setIndex + 1}',
      onTap: form.saving
          ? null
          : () => _confirmDelete(context, form, request.setIndex + 1),
      compact: !scrolling,
    ),
  ];

  Future<void> _confirmDelete(
    BuildContext context,
    SetEntryFormState form,
    int setNumber,
  ) async {
    final confirmed = await showSGConfirmation(
      context,
      title: 'Delete saved set $setNumber?',
      confirmLabel: 'Delete set',
    );
    if (confirmed != true || !form.mounted) return;
    form.discardDraft();
    onDeleteSet();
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
          if (form != null) item('Type a set', form.describeSet),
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
    this.error,
    required this.scrolling,
    required this.actions,
  });

  static const _titledErrorWidth = 360.0;

  final String title;
  final String exerciseName;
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
      child: scrolling ? _wrapping() : _singleLine(context, scale),
    );
  }

  Widget _singleLine(BuildContext context, double scale) {
    final roomForTitle =
        MediaQuery.sizeOf(context).width / scale >= _titledErrorWidth;
    return Row(
      spacing: 5,
      children: [
        Expanded(
          child: _SetTitle(
            title: error == null || roomForTitle ? title : null,
            exerciseName: exerciseName,
            error: error,
            errorLines: roomForTitle ? 2 : 3,
          ),
        ),
        ...actions,
      ],
    );
  }

  Widget _wrapping() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          _SetTitle(title: title, exerciseName: exerciseName, error: error),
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

class _SetTitle extends StatelessWidget {
  const _SetTitle({
    required this.title,
    required this.exerciseName,
    required this.error,
    this.errorLines,
  });

  final String? title;
  final String exerciseName;
  final String? error;
  final int? errorLines;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title case final title?)
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              title,
              style: SGText.display(17, ls: -.51, color: p.text),
            ),
          ),
        if (error case final error?)
          Semantics(
            liveRegion: true,
            child: Text(
              error,
              maxLines: errorLines,
              overflow: errorLines == null ? null : TextOverflow.ellipsis,
              style: SGText.body(12, color: p.warn).copyWith(height: 1.25),
            ),
          )
        else
          Text(
            exerciseName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: SGText.body(12, color: p.textDim),
          ),
      ],
    );
  }
}
