import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/default_exercises.dart';
import '../providers.dart';
import '../services/body_weight_load.dart';
import '../services/logging_area_height.dart';
import '../services/workout_day.dart';
import '../services/workout_layout.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_motion.dart';
import '../widgets/logging_area.dart';
import '../widgets/saved_sets_row.dart';
import '../widgets/set_entry_form.dart';
import '../widgets/set_target.dart';
import '../widgets/target_guidance_sheet.dart';
import '../widgets/workout_actions.dart';
import '../widgets/workout_exercise_list.dart';
import '../widgets/workout_header.dart';

class PhoneWorkout extends ConsumerStatefulWidget {
  const PhoneWorkout({
    super.key,
    required this.day,
    required this.title,
    required this.workout,
    required this.request,
    required this.kind,
    required this.drafts,
    required this.pending,
    required this.savedSet,
    required this.celebration,
    required this.current,
    required this.keyboardOpen,
    required this.actions,
  });

  final DayKey day;
  final String title;
  final WorkoutDay workout;
  final SetTargetRequest? request;
  final ExerciseKind kind;
  final Map<(String, int), SetInput> drafts;
  final Map<String, SetSync> pending;
  final SavedSetCue? savedSet;
  final Animation<double> celebration;
  final bool current;
  final bool keyboardOpen;
  final WorkoutActions actions;

  @override
  ConsumerState<PhoneWorkout> createState() => _PhoneWorkoutState();
}

class _PhoneWorkoutState extends ConsumerState<PhoneWorkout> {
  final _loggingArea = GlobalKey();
  late final LoggingAreaHeight _reservation;
  double? _reserved;
  WorkoutLayout? _layout;

  WorkoutDay get _workout => widget.workout;
  WorkoutActions get _actions => widget.actions;

  @override
  void initState() {
    super.initState();
    _reservation = ref.read(loggingAreaHeightProvider.notifier);
  }

  @override
  void dispose() {
    scheduleMicrotask(() => _reservation.release(this));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final target = switch (widget.request) {
      final request? => watchSetTarget(ref, request),
      null => null,
    };
    return SafeArea(
      bottom: false,
      child: LayoutBuilder(
        builder: (context, bounds) {
          final scaler = MediaQuery.textScalerOf(context);
          final layout = chooseWorkoutLayout(
            height: bounds.maxHeight,
            scaler: scaler,
            keyboardOpen: widget.keyboardOpen,
          );
          _adopt(layout, loggingAreaExtent(scaler));
          return layout == WorkoutLayout.scrolling
              ? _scrolling(target)
              : _fixed(layout, target, workoutLayoutScale(scaler));
        },
      ),
    );
  }

  Widget _fixed(WorkoutLayout layout, SetTargetView? target, double scale) {
    final inset = workoutInset(MediaQuery.sizeOf(context).width);
    final sides = EdgeInsets.symmetric(horizontal: inset);
    final full = layout == WorkoutLayout.full;
    final loggingOnly = layout == WorkoutLayout.loggingOnly;
    final gap = savedSetsGap * scale;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!loggingOnly)
          Container(
            key: const ValueKey('header'),
            height: headerExtent * scale,
            padding: EdgeInsets.fromLTRB(inset, inset, inset, 0),
            child: _header(fixedHeight: true),
          ),
        if (full)
          Container(
            key: const ValueKey('target'),
            height: targetCardsExtent * scale,
            padding: sides + EdgeInsets.only(bottom: gap),
            child: _targetCards(target, fixedHeight: true),
          ),
        Expanded(
          key: const ValueKey('exercises'),
          child: loggingOnly
              ? const SizedBox.shrink()
              : Padding(
                  padding:
                      sides +
                      EdgeInsets.only(
                        bottom: full && widget.keyboardOpen ? gap : 0,
                      ),
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: _exercises(),
                  ),
                ),
        ),
        if (!widget.keyboardOpen)
          Padding(
            key: const ValueKey('saved sets'),
            padding: sides + EdgeInsets.only(top: gap),
            child: _savedSets(),
          ),
        _logging(target, showTarget: !full),
      ],
    );
  }

  Widget _scrolling(SetTargetView? target) {
    final inset = workoutInset(MediaQuery.sizeOf(context).width);
    return SingleChildScrollView(
      primary: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.all(inset),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                _header(fixedHeight: false),
                if (target != null) _targetCards(target, fixedHeight: false),
                _exercises(),
                if (!widget.keyboardOpen) _savedSets(),
              ],
            ),
          ),
          _logging(target, scrolling: true),
        ],
      ),
    );
  }

  Widget _header({required bool fixedHeight}) => WorkoutHeader(
    title: widget.title,
    workout: _workout,
    celebration: widget.celebration,
    fixedHeight: fixedHeight,
  );

  Widget _targetCards(SetTargetView? target, {required bool fixedHeight}) {
    final request = widget.request;
    if (request == null || target == null) return const SizedBox.shrink();
    return SetTargetCards(
      request: request,
      target: target,
      fixedHeight: fixedHeight,
      onShowGuidance: _showGuidance(target),
    );
  }

  Widget _exercises() => WorkoutExerciseList(
    items: _workout.items,
    entriesBySlot: _workout.entriesBySlot,
    setCounts: _workout.setCounts,
    drafts: widget.drafts,
    selectedSlotId: _workout.selectedSlotId,
    onSelect: _select,
  );

  Widget _savedSets() => SavedSetsRow(
    entries: _workout.selectedEntries,
    pending: widget.pending,
    editingIndex: widget.request?.initialEntry?.setIndex,
    perHand: isPerHand(_workout.selected.name),
    savedSet: widget.savedSet,
    onEdit: (setIndex) => _select(_workout.selectedSlotId, setIndex),
  );

  Widget _logging(
    SetTargetView? target, {
    bool showTarget = false,
    bool scrolling = false,
  }) {
    final slotId = _workout.selectedSlotId;
    return LoggingArea(
      key: _loggingArea,
      day: widget.day,
      kind: widget.kind,
      slotId: slotId,
      exerciseName: _workout.selected.name,
      request: widget.request,
      setCount: _workout.selectedSetCount,
      openSets: _workout.otherOpenSets,
      draft: widget.drafts[(slotId, widget.request?.setIndex)],
      showTarget: showTarget,
      scrolling: scrolling,
      onDraft: _actions.onDraft,
      onLogSet: _actions.onLogSet,
      onSwap: _actions.onSwap,
      onAddSet: _actions.onAddSet,
      onRemoveSet: _workout.canRemoveSet ? _actions.onRemoveSet : null,
      onShowGuidance: showTarget ? _showGuidance(target) : null,
      onGuide: _actions.onGuide,
      onViewProgress: _actions.onViewProgress,
      onGoToSet: (setIndex) => _actions.onSelect(slotId, setIndex),
      onChangeKind: _actions.onChangeKind,
      onCancelEdit: _actions.onCancelEdit,
      onDeleteSet: () => _actions.onDeleteSet(widget.request!.initialEntry!),
    );
  }

  VoidCallback? _showGuidance(SetTargetView? target) {
    final request = widget.request;
    if (request == null || target == null) return null;
    if (target.guidance == null && !target.dismissed) return null;
    final form = SetEntryFormKey(
      widget.day,
      _workout.selectedSlotId,
      request.setIndex,
    );
    return () => showSGSheet<void>(
      context,
      child: TargetGuidanceSheet(
        request: request,
        onError: (error) => form.currentState?.showError(error),
      ),
    );
  }

  void _select(String slotId, int? setIndex) {
    _actions.onSelect(slotId, setIndex);
    if (_layout == WorkoutLayout.scrolling) {
      _revealAfterLayout(() => _loggingArea.currentContext, alignment: 0);
    }
  }

  void _adopt(WorkoutLayout layout, double height) {
    final previous = _layout;
    _layout = layout;
    if (previous != layout &&
        previous != null &&
        layout == WorkoutLayout.scrolling) {
      _revealAfterLayout(_focusedField, alignment: .5);
    }
    _reserve(
      widget.current && layout != WorkoutLayout.scrolling ? height : null,
    );
  }

  void _reserve(double? height) {
    if (height == _reserved) return;
    _reserved = height;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      switch (_reserved) {
        case final height?:
          _reservation.reserve(this, height);
        case null:
          _reservation.release(this);
      }
    });
  }

  BuildContext? _focusedField() {
    final focused = FocusManager.instance.primaryFocus?.context;
    return focused?.findAncestorWidgetOfExactType<LoggingArea>()?.key ==
            _loggingArea
        ? focused
        : null;
  }

  void _revealAfterLayout(
    BuildContext? Function() find, {
    required double alignment,
  }) => WidgetsBinding.instance.addPostFrameCallback((_) {
    final revealed = mounted ? find() : null;
    if (revealed == null || !revealed.mounted) return;
    Scrollable.of(revealed).position.ensureVisible(
      revealed.findRenderObject()!,
      alignment: alignment,
      duration: SGMotion.of(context, SGMotion.scroll),
      curve: SGMotion.curve,
    );
  });
}
