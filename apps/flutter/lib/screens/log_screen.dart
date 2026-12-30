import 'dart:async';
import 'dart:math' show max;

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../db/database.dart';
import '../db/default_exercises.dart';
import '../db/queries.dart';
import '../models/history_import_data.dart';
import '../models/workout_route.dart';
import '../platform/rest_presence.dart';
import '../providers.dart';
import '../services/body_weight_load.dart';
import '../services/day_supersets.dart';
import '../services/exercise_note.dart';
import '../services/reserved_height.dart';
import '../services/rest_settings.dart';
import '../services/rest_timer.dart';
import '../services/workout_day.dart';
import '../services/workout_layout.dart';
import '../theme/groups.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_celebration.dart';
import '../theme/sg_motion.dart';
import '../theme/tokens.dart';
import '../widgets/exercise_note_sheet.dart';
import '../widgets/guide_sheet.dart';
import '../widgets/height_reservation.dart';
import '../widgets/history_day_sets.dart';
import '../widgets/day_control.dart';
import '../widgets/delete_set_confirmation.dart';
import '../widgets/day_picker.dart';
import '../widgets/day_program_editor.dart';
import '../widgets/keyboard_builder.dart';
import '../widgets/meso_switcher.dart';
import '../widgets/phone_rest_day.dart';
import '../widgets/rest_row.dart';
import '../widgets/rest_settings_section.dart';
import '../widgets/saved_sets_row.dart';
import '../widgets/set_entry_form.dart';
import '../widgets/set_row_active.dart';
import '../widgets/set_row_done.dart';
import '../widgets/set_target.dart';
import '../widgets/superset_sheet.dart';
import '../widgets/swap_menu.dart';
import '../widgets/brand_mark.dart';
import '../widgets/welcome_view.dart';
import '../widgets/workout_actions.dart';
import '../widgets/workout_exercise_list.dart';
import '../widgets/workout_header.dart';
import 'exercise_progress_screen.dart';
import 'phone_workout.dart';

final _setDraftsProvider = Provider(
  (_) => <DayKey, Map<(String, int), SetInput>>{},
);

Map<String, SetSync> setSyncStates(List<Map<String, dynamic>> rows) {
  final states = <String, SetSync>{};
  for (final row in rows) {
    final resource = row['resource'];
    if (resource is! String || !resource.startsWith('set:')) continue;
    if (row['state'] == 'conflict') {
      states[resource] = SetSync.conflict;
    } else {
      states.putIfAbsent(resource, () => SetSync.queued);
    }
  }
  return states;
}

final _pendingSetResources = StreamProvider.autoDispose<Map<String, SetSync>>((
  ref,
) async* {
  final sync = ref.watch(syncClientProvider);
  if (sync == null) return;
  Future<Map<String, SetSync>> readQueue() async {
    if (sync.pending == 0 && sync.conflicts == 0) return {};
    return setSyncStates(await sync.pendingRows());
  }

  yield await readQueue();
  yield* sync.events.stream.asyncMap((_) => readQueue());
});

typedef _TypedSet = ({WorkoutSelection? requested, WorkoutSet set});

typedef _SavedSet = ({
  DayKey day,
  String slotId,
  int setIndex,
  SGCue cue,
  SGCue check,
});

extension on _SavedSet {
  void discard() {
    cue.discard();
    check.discard();
  }

  SavedSetCue? cueFor(String slotId) => slotId == this.slotId
      ? (setIndex: setIndex, cue: cue, check: check)
      : null;
}

class LogScreen extends ConsumerStatefulWidget {
  const LogScreen({super.key, required this.route, required this.onNavigate});

  final WorkoutRoute route;
  final void Function(Uri, {bool replace}) onNavigate;

  @override
  ConsumerState<LogScreen> createState() => _LogScreenState();
}

class _LogScreenState extends ConsumerState<LogScreen> {
  final _extras = <DayKey, Map<String, int>>{};
  final _typedSets = <DayKey, _TypedSet>{};
  Map<DayKey, Map<(String, int), SetInput>> get _drafts =>
      ref.read(_setDraftsProvider);

  PageController? _controller;
  PageController get _pageController => _controller!;
  Uri? _animatedLocation;
  bool _jumpingPage = false;
  bool _saving = false;
  DayKey? _lastSavedDay;
  ({Mesocycle meso, DayKey? today})? _opened;
  _SavedSet? _savedSet;
  final _afterSave = Stopwatch();

  @override
  void didUpdateWidget(LogScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.route, widget.route)) _opened = null;
  }

  DayKey? _todayNow(Mesocycle meso) =>
      todayKeyFor(meso, at: ref.read(clockProvider)());

  DayKey? _todayWhenOpened(Mesocycle meso) {
    if (_opened?.meso != meso) {
      _opened = (meso: meso, today: _todayNow(meso));
    }
    return _opened!.today;
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _logSet({
    required DayKey effective,
    required String? sessionId,
    required String exerciseId,
    required String slotId,
    required int setIndex,
    required bool editing,
    required WorkoutSelection? next,
    required ExerciseKind? rest,
    required bool finishesWorkout,
    double? weight,
    int? reps,
    int? rir,
  }) async {
    if (_saving ||
        (_lastSavedDay == effective && _afterSave.elapsedMilliseconds < 400)) {
      return;
    }
    _saving = true;
    final typed = editing ? null : _typedSets[effective];
    if (typed != null) setState(() => _typedSets.remove(effective));
    if (!editing) ref.read(restEndSoundProvider)?.prepareSound();
    final startedOn = widget.route;
    try {
      final db = ref.read(dbProvider);
      if (sessionId == null) {
        final session = await db.getOrCreateSessionLog(
          effective.mesoId,
          effective.weekIdx,
          effective.dayIdx,
        );
        sessionId = session.id;
        if (!mounted) return;
        if (ref.read(syncClientProvider) == null) {
          ref.invalidate(sessionLogProvider(effective));
          ref.invalidate(mesoSessionLogsProvider(effective.mesoId));
        }
      }
      if (!mounted) return;
      final entries = ref.read(setsForDayProvider(effective)).value ?? [];
      final saved = editing
          ? entries.firstWhereOrNull(
              (entry) =>
                  (entry.slotId ?? entry.exerciseId) == slotId &&
                  entry.setIndex == setIndex,
            )
          : null;
      final latest = maxBy(
        entries.map((entry) => entry.loggedAt).nonNulls,
        (time) => time,
      );
      await db.upsertSetEntry(
        sessionId: sessionId,
        exerciseId: exerciseId,
        slotId: slotId,
        setIndex: setIndex,
        weight: weight,
        reps: reps,
        rir: rir,
        done: true,
        loggedAt: saved?.loggedAt ?? nextLogTime(latest, DateTime.now()),
      );
      if (!mounted) return;
      HapticFeedback.lightImpact();
      setState(
        () => _savedSet = (
          day: effective,
          slotId: slotId,
          setIndex: setIndex,
          cue: SGCue(),
          check: SGCue(),
        ),
      );
      ref.invalidate(suggestedWeightProvider(exerciseId));

      _drafts[effective]?.remove((slotId, setIndex));
      if (!editing) _startRest(effective, finishesWorkout ? null : rest);
      final chosen = startedOn.set?.slotId;
      final staysWhenDone = finishesWorkout && next?.slotId == slotId;
      final movesOn = next != null && next.slotId != slotId;
      if (identical(widget.route, startedOn) &&
          (chosen == slotId || chosen == null && (staysWhenDone || movesOn))) {
        _activate(effective, next);
      }
      _lastSavedDay = effective;
      _afterSave
        ..reset()
        ..start();
    } catch (_) {
      if (mounted && typed != null) {
        setState(() => _typedSets[effective] = typed);
      }
      if (mounted && !editing) _stopUnusedSound();
      rethrow;
    } finally {
      _saving = false;
    }
  }

  void _activate(DayKey day, WorkoutSelection? selection) => widget.onNavigate(
    WorkoutRoute.session(
      day,
      slot: selection?.slotId,
      set: selection?.setIndex,
    ),
    replace: true,
  );

  void _startRest(DayKey day, ExerciseKind? kind) {
    final settings =
        ref.read(restSettingsProvider).value ?? readRestSettings(const {});
    final timer = ref.read(restTimerProvider.notifier);
    unawaited(
      kind == null || !settings.enabled
          ? timer.clear()
          : timer.start(day, restSecondsFor(settings, kind)),
    );
  }

  void _stopUnusedSound() {
    if (ref.read(restTimerProvider).value != null) return;
    ref.read(quietRestPresenceProvider).stopSound();
  }

  void _selectDay(Mesocycle meso, DayKey day, Uri location) {
    final target = daysIntoBlock(meso, day);
    if (_pageController.hasClients &&
        (_pageController.page! - target).abs() <= 1 &&
        !MediaQuery.disableAnimationsOf(context)) {
      _animatedLocation = location;
      _pageController
          .animateToPage(
            target,
            duration: SGMotion.dayChange,
            curve: Curves.easeInOut,
          )
          .whenComplete(() {
            if (identical(_animatedLocation, location)) {
              _animatedLocation = null;
              if (mounted) setState(() {});
            }
          });
    }
    widget.onNavigate(location);
  }

  void _onPageChanged(int page, Mesocycle meso, DayKey effective) {
    final day = dayAt(meso, page);
    if (_animatedLocation != null || _jumpingPage || day == effective) return;
    final route = widget.route;
    Future.microtask(() {
      if (mounted &&
          identical(route, widget.route) &&
          _pageController.hasClients &&
          _pageController.page?.round() == page) {
        widget.onNavigate(WorkoutRoute.session(day));
      }
    });
  }

  Future<void> _deleteSet(String exerciseId, String entryId) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(dbProvider).deleteSetEntry(entryId);
      if (mounted) ref.invalidate(suggestedWeightProvider(exerciseId));
    } catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _nearestSession(
    Mesocycle meso, {
    required bool before,
    int? from,
    bool fallback = true,
  }) async {
    final last = meso.numWeeks * 7 - 1;
    final start = from ?? (before ? 0 : last);
    for (var i = start; i >= 0 && i <= last; i += before ? 1 : -1) {
      final day = dayAt(meso, i);
      final entries = await ref.read(dayPlanProvider(day).future);
      if (!mounted) return;
      if (entries.isNotEmpty) {
        widget.onNavigate(WorkoutRoute.session(day));
        return;
      }
    }
    if (!mounted) return;
    if (fallback) {
      widget.onNavigate(WorkoutRoute.session(dayAt(meso, start)));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No later training day in this plan.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final topPad = MediaQuery.of(context).padding.top;
    final bottomPad = MediaQuery.of(context).padding.bottom + 16;

    final mesoAsync = ref.watch(activeMesoProvider);
    final selectedPlan = widget.route.mesoId;
    final plans = selectedPlan == null || selectedPlan == mesoAsync.value?.id
        ? null
        : ref.watch(allMesosProvider);
    final meso =
        plans?.value?.firstWhereOrNull((plan) => plan.id == selectedPlan) ??
        mesoAsync.value;
    final today = meso == null ? null : _todayWhenOpened(meso);
    final effective = meso == null
        ? null
        : widget.route.day(meso.id, meso.numWeeks, today);

    if (mesoAsync.isLoading || (plans?.isLoading ?? false)) {
      return Scaffold(
        backgroundColor: p.bg,
        body: Center(child: const LoadingMark()),
      );
    }

    if (meso == null || effective == null) {
      final before = meso != null && DateTime.now().isBefore(meso.startDate);
      return Scaffold(
        backgroundColor: p.bg,
        body: NewAccountGate(
          otherwise: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  meso == null
                      ? 'No active plan.'
                      : before
                      ? 'Plan starts soon.'
                      : 'Plan complete.',
                  style: SGText.display(22, color: p.text),
                ),
                if (meso == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: SGButton.solid(
                      label: 'New plan',
                      color: p.accent,
                      onTap: () => showSGSheet(
                        context,
                        isScrollControlled: true,
                        maxHeightFraction: 0.75,
                        child: const MesoSwitcher(),
                      ),
                    ),
                  )
                else
                  SGButton.ghost(
                    label: before ? 'First training day' : 'Last training day',
                    color: p.accent,
                    onTap: () => _nearestSession(meso, before: before),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    if (_savedSet?.day != effective ||
        widget.route.panel != null ||
        !TickerMode.valuesOf(context).enabled) {
      _savedSet?.discard();
    }

    if (widget.route.panel case final panel?) {
      return _exercisePanel(meso, effective, panel);
    }

    final targetPage = daysIntoBlock(meso, effective);
    _controller ??= PageController(initialPage: targetPage);
    final interrupted =
        _animatedLocation != null && _animatedLocation != widget.route.uri;
    if (interrupted) _animatedLocation = null;
    final route = widget.route;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!identical(route, widget.route)) return;
      if (_pageController.hasClients &&
          (interrupted || _pageController.page?.round() != targetPage) &&
          _animatedLocation == null) {
        _jumpingPage = true;
        _pageController.jumpToPage(targetPage);
        _jumpingPage = false;
      }
    });

    void chooseDay(DayKey from, {String? title}) {
      final today = _todayNow(meso);
      showDayPicker(
        context,
        meso: meso,
        day: from,
        title: title,
        onChoose: (day) {
          if (day != effective) {
            _selectDay(meso, day, WorkoutRoute.session(day));
          }
        },
        onToday: today == null || today == from
            ? null
            : () {
                setState(() => _opened = null);
                _selectDay(
                  meso,
                  today,
                  WorkoutRoute.session(meso.isActive ? null : today),
                );
              },
      );
    }

    void selectPage(int page) {
      final day = dayAt(meso, page);
      _selectDay(meso, day, WorkoutRoute.session(day));
    }

    return Scaffold(
      backgroundColor: p.bg,
      body: KeyboardBuilder(
        builder: (context, keyboardOpen) => Column(
          children: [
            Expanded(
              child: PageView.builder(
                controller: _pageController,
                physics: _animatedLocation == null
                    ? null
                    : const NeverScrollableScrollPhysics(),
                onPageChanged: (page) => _onPageChanged(page, meso, effective),
                itemCount: meso.numWeeks * 7,
                itemBuilder: (context, index) {
                  final pageKey = dayAt(meso, index);

                  return ExcludeSemantics(
                    excluding: pageKey != effective,
                    child: _DayView(
                      meso: meso,
                      dayKey: pageKey,
                      current: pageKey == effective,
                      keyboardOpen: keyboardOpen,
                      bottomPad: bottomPad,
                      topPad: topPad,
                      selectDay: (day) {
                        if (day != pageKey) {
                          _selectDay(meso, day, WorkoutRoute.session(day));
                        }
                      },
                      chooseDay: () => chooseDay(pageKey),
                      userActiveSet: pageKey == effective
                          ? widget.route.set
                          : null,
                      typedSet: _typedSets[pageKey],
                      onTypeSet: (typed) =>
                          setState(() => _typedSets[pageKey] = typed),
                      extraSetsBySlotId: _extras[pageKey] ?? const {},
                      drafts: _drafts.putIfAbsent(pageKey, () => {}),
                      nextTrainingDay: () => _nearestSession(
                        meso,
                        before: true,
                        from: daysIntoBlock(meso, pageKey) + 1,
                        fallback: false,
                      ),
                      savedSet: _savedSet?.day == pageKey ? _savedSet : null,
                      onLogSet:
                          (
                            exId,
                            slotId,
                            si,
                            editing,
                            next,
                            rest,
                            finishesWorkout,
                            w,
                            r,
                            ri,
                          ) => _logSet(
                            effective: pageKey,
                            sessionId: ref
                                .read(sessionLogProvider(pageKey))
                                .value
                                ?.id,
                            exerciseId: exId,
                            slotId: slotId,
                            setIndex: si,
                            editing: editing,
                            next: next,
                            rest: rest,
                            finishesWorkout: finishesWorkout,
                            weight: w,
                            reps: r,
                            rir: ri,
                          ),
                      onActivate: (selection) => _activate(pageKey, selection),
                      onAddSet: (slotId, extraSets) => setState(() {
                        final extras = _extras.putIfAbsent(pageKey, () => {});
                        extras[slotId] = extraSets;
                      }),
                      onRemoveSet: (slotId) => setState(() {
                        final extras = _extras.putIfAbsent(pageKey, () => {});
                        extras[slotId] = max(0, (extras[slotId] ?? 0) - 1);
                      }),
                      onOpenPanel: (panel, slot) => widget.onNavigate(
                        widget.route.openPanel(panel, pageKey, slot),
                      ),
                      onDeleteSet: _deleteSet,
                    ),
                  );
                },
              ),
            ),
            if (isPhoneLayout(context) && !keyboardOpen)
              HeightReservation(
                provider: dayControlHeightProvider,
                height:
                    dayControlExtent *
                    workoutLayoutScale(MediaQuery.textScalerOf(context)),
                child: DayControl(
                  day: effective,
                  position: targetPage,
                  numWeeks: meso.numWeeks,
                  deload: isDeloadWeek(meso, effective.weekIdx),
                  onPrevious: () => selectPage(targetPage - 1),
                  onNext: () => selectPage(targetPage + 1),
                  onChoose: () => chooseDay(effective, title: 'Change day'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _exercisePanel(Mesocycle meso, DayKey day, String panel) {
    final plan = ref.watch(dayPlanProvider(day));
    final item = plan.value?.firstWhereOrNull(
      (item) => item.slot.id == widget.route.panelSlot,
    );
    final saved = widget.route.set;
    void close() => widget.onNavigate(
      WorkoutRoute.session(day, slot: saved?.slotId, set: saved?.setIndex),
      replace: true,
    );
    return Scaffold(
      appBar: sgAppBar(
        context,
        panel == 'guide' ? 'Exercise guide' : '',
        onBack: close,
      ),
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 90),
            sliver: item == null
                ? SliverToBoxAdapter(
                    child: plan.isLoading
                        ? const Center(child: LoadingMark())
                        : const ListTile(title: Text('Exercise not found.')),
                  )
                : panel == 'guide'
                ? SliverToBoxAdapter(
                    child: GuideSheet(
                      key: ValueKey(item.slot.id),
                      exerciseName: item.name,
                    ),
                  )
                : SwapMenu(
                    key: ValueKey(item.slot.id),
                    currentExercise: item.exercise,
                    slotId: item.slot.id,
                    dayKey: day,
                    meso: meso,
                    onSwapped: (slot) => widget.onNavigate(
                      WorkoutRoute.session(day, slot: slot, set: 0),
                      replace: true,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _DayView extends ConsumerWidget {
  final Mesocycle meso;
  final DayKey dayKey;
  final bool current;
  final bool keyboardOpen;
  final double bottomPad;
  final ValueChanged<DayKey> selectDay;
  final double topPad;
  final VoidCallback chooseDay;
  final WorkoutSelection? userActiveSet;
  final _TypedSet? typedSet;
  final ValueChanged<_TypedSet> onTypeSet;
  final Map<String, int> extraSetsBySlotId;
  final Map<(String, int), SetInput> drafts;
  final VoidCallback nextTrainingDay;
  final _SavedSet? savedSet;

  final Future<void> Function(
    String exId,
    String slotId,
    int setIndex,
    bool editing,
    WorkoutSelection? next,
    ExerciseKind? rest,
    bool finishesWorkout,
    double? weight,
    int reps,
    int rir,
  )
  onLogSet;
  final ValueChanged<WorkoutSelection?> onActivate;
  final void Function(String slotId, int extraSets) onAddSet;
  final void Function(String slotId) onRemoveSet;
  final void Function(String panel, String slotId) onOpenPanel;
  final void Function(String exId, String entryId) onDeleteSet;

  const _DayView({
    required this.meso,
    required this.dayKey,
    required this.current,
    required this.keyboardOpen,
    required this.bottomPad,
    required this.selectDay,
    required this.topPad,
    required this.chooseDay,
    required this.userActiveSet,
    required this.typedSet,
    required this.onTypeSet,
    required this.extraSetsBySlotId,
    required this.drafts,
    required this.nextTrainingDay,
    required this.savedSet,
    required this.onLogSet,
    required this.onActivate,
    required this.onAddSet,
    required this.onRemoveSet,
    required this.onOpenPanel,
    required this.onDeleteSet,
  });

  WorkoutSelection? get _requestedSet => switch (typedSet) {
    (:final requested, :final set)
        when requested == userActiveSet &&
            drafts.containsKey((set.slotId, set.setIndex)) =>
      set,
    _ => userActiveSet,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = pal(context);
    final planAsync = ref.watch(dayPlanProvider(dayKey));
    final targetsAsync = ref.watch(
      weekTargetsProvider(WeekKey(meso.id, dayKey.weekIdx)),
    );
    final sessionAsync = ref.watch(sessionLogProvider(dayKey));
    final entriesAsync = ref.watch(setsForDayProvider(dayKey));
    final supersetsAsync = ref.watch(daySupersetsProvider(dayKey));

    final results = [
      planAsync,
      targetsAsync,
      sessionAsync,
      entriesAsync,
      supersetsAsync,
    ];
    if (results.any((result) => result.isLoading && !result.hasValue)) {
      return const Center(child: LoadingMark());
    }
    final failed = results.firstWhereOrNull(
      (result) => result.hasError && !result.hasValue,
    );
    if (failed != null) {
      return Center(child: Text('${failed.error}'));
    }
    final sessionLog = sessionAsync.value;
    final entries = entriesAsync.value ?? const <SetEntry>[];
    final phone = isPhoneLayout(context);
    final planned = planAsync.value ?? const <ExerciseSlotWithExercise>[];
    final supersets = (supersetsAsync.value ?? const DaySupersets()).among(
      planned.map((item) => item.slot.id),
    );
    final workout = WorkoutDay(
      items: planned,
      targets: targetsAsync.value ?? const {},
      entries: entries,
      extraSets: extraSetsBySlotId,
      requested: _requestedSet,
      keepsExercise: phone,
      supersets: supersets.groups,
    );
    final WorkoutDay(:items, :targets, :entriesBySlot, :setCounts) = workout;
    final deload = isDeloadWeek(meso, dayKey.weekIdx);

    final inset = workoutInset(MediaQuery.sizeOf(context).width);
    final padding = EdgeInsets.fromLTRB(
      inset,
      topPad + inset,
      inset,
      bottomPad,
    );
    if (items.isEmpty) {
      final history = isHistoryBlock(meso.id) ? entries : const <SetEntry>[];
      if (phone) {
        return PhoneRestDay(
          history: history,
          onNextTrainingDay: nextTrainingDay,
        );
      }
      return ListView(
        padding: padding,
        children: [
          _SessionHeader(day: dayKey, deload: deload, chooseDay: chooseDay),
          if (history.isNotEmpty)
            HistoryDaySets(entries: history)
          else ...[
            Text('Rest day', style: SGText.display(31, color: p.text)),
            SGButton.ghost(
              label: 'Next training day',
              color: p.accent,
              onTap: nextTrainingDay,
            ),
          ],
        ],
      );
    }

    final selected = workout.selected;
    if (savedSet?.slotId != selected.slot.id) savedSet?.discard();
    final kind = _kindOf(ref, selected.exercise);
    final rest = _restAfterSet(ref, workout, kind);
    final note = ref.watch(exerciseNoteProvider(selected.exerciseId)).value;
    final request = _setRequest(ref, workout, sessionLog?.id, deload);
    final actions = _actions(context, ref, workout, rest, note, supersets);
    final pending =
        ref.watch(_pendingSetResources).value ?? const <String, SetSync>{};
    final title =
        ref
            .watch(programDayProvider(ProgramDayKey(meso.id, dayKey.dayIdx)))
            .value
            ?.label ??
        items
            .map((item) => MuscleGroupX.fromString(item.group).label)
            .toSet()
            .join(' & ');
    if (phone) {
      return SGCelebration(
        key: ValueKey(dayKey),
        complete: workout.complete,
        builder: (context, celebration) => PhoneWorkout(
          day: dayKey,
          title: title,
          workout: workout,
          request: request,
          kind: kind,
          rest: rest,
          note: note ?? '',
          drafts: drafts,
          pending: pending,
          savedSet: savedSet?.cueFor(selected.slot.id),
          celebration: celebration,
          current: current,
          keyboardOpen: keyboardOpen,
          actions: actions,
        ),
      );
    }

    final split = MediaQuery.sizeOf(context).width >= 1025;
    final otherItems = items.where((item) => item != selected);
    Widget logger(Animation<double> celebration) {
      final heading = Text(
        workout.complete ? 'Workout complete' : title,
        style: SGText.display(31, color: p.text).copyWith(
          height: 1.17,
          letterSpacing: -1.4,
          fontWeight: FontWeight.w800,
        ),
      );
      return ListView(
        primary: false,
        key: ValueKey(split ? selected.slot.id : dayKey),
        padding: padding,
        children: [
          _SessionHeader(
            day: dayKey,
            deload: deload,
            chooseDay: chooseDay,
            count: '${workout.loggedSets} / ${workout.progress.length} sets',
          ),
          const SizedBox(height: 10),
          if (workout.complete)
            SGSettle(animation: celebration, child: heading)
          else
            heading,
          const SizedBox(height: 12),
          WorkoutProgressBar(
            progress: workout.progress,
            celebration: celebration,
          ),
          const SizedBox(height: 13),
          Text('CURRENT EXERCISE', style: _eyebrow(p.textDim)),
          const SizedBox(height: 6),
          _ExerciseCard(
            key: ValueKey(selected.slot.id),
            day: dayKey,
            workout: workout,
            request: request,
            kind: kind,
            rest: rest,
            note: note ?? '',
            draft: drafts[(selected.slot.id, request?.setIndex)],
            pending: pending,
            savedSet: savedSet?.cueFor(selected.slot.id),
            actions: actions,
          ),
          if (!split && otherItems.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('OTHER EXERCISES', style: _eyebrow(p.textDim)),
            const SizedBox(height: 6),
            _WorkoutSurface(
              child: Column(
                children: [
                  for (final item in otherItems) ...[
                    if (item != otherItems.first)
                      Divider(height: 1, color: p.border),
                    _ExerciseChoice(
                      item: item,
                      supersetLabel: workout.supersetLabels[item.slot.id],
                      entries: entriesBySlot[item.slot.id] ?? const [],
                      count: setCounts[item.slot.id]!,
                      drafts: drafts,
                      onSelect: (index) =>
                          onActivate((slotId: item.slot.id, setIndex: index)),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
    }

    Widget splitView(Widget logger) {
      final date = DateTime(
        meso.startDate.year,
        meso.startDate.month,
        meso.startDate.day + daysIntoBlock(meso, dayKey),
      );
      return Row(
        children: [
          Expanded(child: logger),
          VerticalDivider(width: 1, indent: 25, endIndent: 25, color: p.border),
          Expanded(
            child: ListView(
              primary: false,
              padding: padding,
              children: [
                Text(
                  'WEEK ${dayKey.weekIdx + 1}  /  ${DateFormat('EEE d MMM').format(date).toUpperCase()}',
                  style: _eyebrow(p.textDim),
                ),
                const SizedBox(height: 12),
                Text(title, style: SGText.display(31, color: p.text)),
                const SizedBox(height: 16),
                DayPickerStrip(
                  meso: meso,
                  effective: dayKey,
                  onDaySelected: (week, day) =>
                      selectDay(DayKey(meso.id, week, day)),
                ),
                Row(
                  children: [
                    Expanded(
                      child: _SessionMetric(
                        label: 'Completed',
                        value:
                            '${workout.loggedSets} of ${workout.progress.length}',
                      ),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: _SessionMetric(
                        label: 'Time',
                        value: _elapsed(sessionLog?.startedAt),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Exercises',
                        style: SGText.display(18, color: p.text),
                      ),
                    ),
                    TextButton(
                      onPressed: () => showSGSheet(
                        context,
                        maxHeightFraction: .9,
                        child: DayProgramEditor(
                          meso: meso,
                          dayIdx: dayKey.dayIdx,
                        ),
                      ),
                      child: const Text('Edit day'),
                    ),
                  ],
                ),
                for (final item in items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _WorkoutSurface(
                      child: _ExerciseChoice(
                        item: item,
                        supersetLabel: workout.supersetLabels[item.slot.id],
                        entries: entriesBySlot[item.slot.id] ?? const [],
                        count: setCounts[item.slot.id]!,
                        drafts: drafts,
                        outline: true,
                        target: targets[item.slot.id],
                        onSelect: (index) =>
                            onActivate((slotId: item.slot.id, setIndex: index)),
                      ),
                    ),
                  ),
                SGButton.soft(
                  label: '+ Add exercise',
                  fullWidth: true,
                  color: p.accent,
                  onTap: () => showSGSheet(
                    context,
                    maxHeightFraction: .9,
                    child: DayProgramEditor(meso: meso, dayIdx: dayKey.dayIdx),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return SGCelebration(
      key: ValueKey(dayKey),
      complete: workout.complete,
      builder: (context, celebration) =>
          split ? splitView(logger(celebration)) : logger(celebration),
    );
  }

  String _elapsed(DateTime? started) {
    if (started == null) return '—';
    final minutes = DateTime.now().difference(started).inMinutes;
    return minutes < 0 || minutes >= 1440 ? '—' : '$minutes min';
  }

  SetTargetRequest? _setRequest(
    WidgetRef ref,
    WorkoutDay workout,
    String? sessionId,
    bool deload,
  ) {
    final index = workout.activeSet?.setIndex;
    if (index == null) return null;
    final exercise = workout.selected.exercise;
    final target = workout.selectedTarget;
    final suggestedWeight = ref
        .watch(suggestedWeightProvider(exercise.id))
        .value;
    return SetTargetRequest(
      setIndex: index,
      exerciseId: exercise.id,
      sessionId: sessionId,
      targetReps: targetAt(target?.reps, index, 10),
      targetRir: targetAt(target?.rir, index, 2),
      suggestedWeight: suggestedWeight,
      initialEntry: workout.savedSets[index],
      recentSessionEntry: workout.savedSets.values
          .where((entry) => entry.setIndex < index)
          .sortedBy((entry) => entry.setIndex)
          .lastOrNull,
      group: MuscleGroupX.fromString(workout.selected.group),
      perHand: isPerHand(exercise.name),
      fullBodyWeight: isFullBodyWeight(exercise.name),
      deload: deload,
      guidanceEnabled:
          target != null &&
          index < target.reps.length &&
          index < target.rir.length &&
          ref.watch(targetGuidanceProvider).value == true,
      guidanceKey:
          '${dayKey.mesoId}:${dayKey.weekIdx}:${dayKey.dayIdx}:'
          '${workout.selectedSlotId}',
    );
  }

  ExerciseKind _kindOf(WidgetRef ref, Exercise exercise) =>
      ref.watch(exerciseKindProvider(exercise)).value ??
      defaultExerciseKind(exercise.name);

  SetRest _restAfterSet(WidgetRef ref, WorkoutDay workout, ExerciseKind own) {
    final step = workout.supersetStep;
    if (step == null || !step.grouped) return (kind: own, next: null);
    final members = [
      for (final item in workout.items)
        if (workout.selectedSuperset.contains(item.slot.id)) item,
    ];
    final kinds = [for (final item in members) _kindOf(ref, item.exercise)];
    final next = members.firstWhereOrNull(
      (item) => !step.rests && item.slot.id == step.next?.slotId,
    );
    return (
      kind: kinds.contains(ExerciseKind.compound)
          ? ExerciseKind.compound
          : ExerciseKind.accessory,
      next: next == null
          ? null
          : '${workout.supersetLabels[next.slot.id]} ${next.name}',
    );
  }

  Future<void> _changeSupersets(
    BuildContext context,
    Future<void> Function() change,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await change();
    } catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  WorkoutActions _actions(
    BuildContext context,
    WidgetRef ref,
    WorkoutDay workout,
    SetRest rest,
    String? note,
    DaySupersets supersets,
  ) {
    final exercise = workout.selected.exercise;
    final slotId = workout.selectedSlotId;
    final index = workout.activeSet?.setIndex ?? 0;
    final editing = workout.savedSets.containsKey(index);
    final open = workout.otherOpenSets.firstOrNull?.setIndex;
    final stays =
        open != null ||
        (workout.keepsExercise && (editing || workout.finishesWorkout(index)));
    final inRound = editing
        ? workout.nextInSuperset(slotId)
        : workout.supersetStep?.next;
    final WorkoutSelection? next =
        inRound ?? (stays ? (slotId: slotId, setIndex: open) : null);
    final superset = workout.selectedSuperset;
    final joinable = [
      for (final item in workout.items)
        if (item.slot.id != slotId && !superset.contains(item.slot.id)) item,
    ];
    Future<void> join(String joining) => _changeSupersets(context, () async {
      final active = workout.activeSet;
      if (active != null) onActivate(active);
      await supersets.join(ref.read(dbProvider), dayKey, slotId, joining);
    });
    return WorkoutActions(
      onSelect: (slotId, setIndex) =>
          onActivate((slotId: slotId, setIndex: setIndex)),
      onDraft: (draft) {
        drafts
          ..remove((slotId, index))
          ..[(slotId, index)] = draft;
        final active = workout.activeSet;
        if (active != null && active != workout.requested) {
          onTypeSet((requested: userActiveSet, set: active));
        }
      },
      onLogSet: (weight, reps, rir) => onLogSet(
        exercise.id,
        slotId,
        index,
        editing,
        next,
        rest.next == null ? rest.kind : null,
        workout.finishesWorkout(index),
        weight,
        reps,
        rir,
      ),
      onAddSet: () {
        onAddSet(slotId, workout.extraSetsAfterAdding);
        if (workout.keepsExercise && workout.activeSet == null) {
          onActivate((slotId: slotId, setIndex: workout.selectedSetCount));
        }
      },
      onRemoveSet: () => onRemoveSet(slotId),
      onCancelEdit: () {
        drafts.remove((slotId, index));
        onActivate(next);
      },
      onDeleteSet: (entry) {
        drafts.remove((slotId, entry.setIndex));
        onDeleteSet(exercise.id, entry.id);
      },
      onGuide: () => onOpenPanel('guide', slotId),
      onSwap: () => onOpenPanel('swap', slotId),
      onViewProgress: () => openExerciseProgress(context, exercise),
      onChangeKind: (kind) => saveRestSetting(
        context,
        ref,
        (db) => setExerciseKind(db, exercise, kind),
        failure: 'Could not change the rest type. Check your connection.',
      ),
      onEditNote: note == null
          ? null
          : () => showSGSheet<void>(
              context,
              child: ExerciseNoteSheet(exercise: exercise, note: note),
            ),
      onSuperset: joinable.isEmpty
          ? null
          : () => showSGSheet<void>(
              context,
              maxHeightFraction: .75,
              child: SupersetSheet(
                exerciseName: exercise.name,
                items: workout.items,
                choices: joinable,
                onChoose: join,
              ),
            ),
      onUndoSuperset: superset.isEmpty
          ? null
          : () => _changeSupersets(
              context,
              () => supersets.undo(ref.read(dbProvider), dayKey, slotId),
            ),
    );
  }
}

TextStyle _eyebrow(Color color) => SGText.body(
  12,
  weight: FontWeight.w800,
  color: color,
).copyWith(letterSpacing: 1.2);

class _SessionHeader extends StatelessWidget {
  const _SessionHeader({
    required this.day,
    required this.chooseDay,
    required this.deload,
    this.count,
  });
  final DayKey day;
  final bool deload;
  final VoidCallback chooseDay;
  final String? count;
  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    const days = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    return Row(
      children: [
        Expanded(
          child: Semantics(
            container: true,
            button: true,
            child: InkWell(
              onTap: chooseDay,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        'WEEK ${day.weekIdx + 1} · ${days[day.dayIdx]}'
                        '${deload ? ' · Deload' : ''}',
                        style: SGText.body(
                          11,
                          weight: FontWeight.w800,
                          color: p.text,
                        ).copyWith(letterSpacing: 1),
                      ),
                    ),
                    Icon(Icons.expand_more, size: 16, color: p.textDim),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (count != null)
          Text(count!, style: SGText.body(12, color: p.textDim)),
      ],
    );
  }
}

void _showEditor(BuildContext context) {
  final position = Scrollable.of(context).position;
  if (MediaQuery.disableAnimationsOf(context)) {
    position.jumpTo(0);
  } else {
    unawaited(
      position.animateTo(0, duration: SGMotion.scroll, curve: Curves.easeOut),
    );
  }
}

String _prescription(WeekTarget? target, int index) => prescription(
  targetAt(target?.reps, index, 10),
  targetAt(target?.rir, index, 2),
);

class _SessionMetric extends StatelessWidget {
  const _SessionMetric({required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return _WorkoutSurface(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label.toUpperCase(), style: _eyebrow(p.textDim)),
            const SizedBox(height: 5),
            Text(value, style: SGText.display(18, color: p.text)),
          ],
        ),
      ),
    );
  }
}

class _ExerciseChoice extends StatelessWidget {
  const _ExerciseChoice({
    required this.item,
    required this.entries,
    required this.count,
    required this.drafts,
    required this.onSelect,
    this.supersetLabel,
    this.outline = false,
    this.target,
  });

  final String? supersetLabel;

  final bool outline;
  final WeekTarget? target;
  final ExerciseSlotWithExercise item;
  final List<SetEntry> entries;
  final int count;
  final Map<(String, int), SetInput> drafts;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final progress = ExerciseProgress(
      item: item,
      entries: entries,
      setCount: count,
      drafts: drafts,
    );
    final draft = progress.draft;
    final next = progress.nextOpenSet;
    final prescription = next == null
        ? ExerciseProgress.completeLabel
        : _prescription(target, next);
    final subtitle = draft ?? (outline ? prescription : null);
    return ListTile(
      dense: true,
      minTileHeight: 44,
      horizontalTitleGap: 7,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      leading: SGGroupDot(MuscleGroupX.fromString(item.group), size: 6),
      minLeadingWidth: 8,
      title: Row(
        spacing: 8,
        children: [
          if (supersetLabel case final label?) SupersetLabel(label),
          Flexible(
            child: Text(
              item.name,
              style: SGText.body(14, weight: FontWeight.w700, color: p.text),
            ),
          ),
        ],
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              style: SGText.body(
                12,
                color: draft == null ? p.textDim : p.accentText,
              ),
            ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(progress.tally, style: SGText.body(12, color: p.textDim)),
          const SizedBox(width: 4),
          Icon(Icons.chevron_right, size: 18, color: p.textDim),
        ],
      ),
      onTap: () {
        if (!outline) _showEditor(context);
        onSelect(progress.resumeSet);
      },
    );
  }
}

class _ExerciseCard extends ConsumerWidget {
  final DayKey day;
  final WorkoutDay workout;
  final SetTargetRequest? request;
  final ExerciseKind kind;
  final SetRest rest;
  final String note;
  final SetInput? draft;
  final Map<String, SetSync> pending;
  final SavedSetCue? savedSet;
  final WorkoutActions actions;

  const _ExerciseCard({
    super.key,
    required this.day,
    required this.workout,
    required this.request,
    required this.kind,
    required this.rest,
    required this.note,
    required this.draft,
    required this.pending,
    required this.savedSet,
    required this.actions,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = pal(context);
    final exercise = workout.selected.exercise;
    final group = MuscleGroupX.fromString(workout.selected.group);
    final target = workout.selectedTarget;
    final slotId = workout.selectedSlotId;
    final numSets = workout.selectedSetCount;
    final index = request?.setIndex;
    final resting = ref.watch(
      restTimerProvider.select((timer) => timer.value?.day == day),
    );
    final otherKind = ExerciseKind.values.firstWhere((other) => other != kind);
    final editor = switch (request) {
      null => _WorkoutSurface(
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: Text(
            'Exercise complete · $numSets / $numSets sets',
            style: SGText.body(15, weight: FontWeight.w800, color: p.text),
          ),
        ),
      ),
      final request => SetRowActive(
        key: ValueKey(index),
        formKey: SetEntryFormKey(day, slotId, request.setIndex),
        request: request,
        setCount: numSets,
        draft: draft,
        onDraft: actions.onDraft,
        onCancel: actions.onCancelEdit,
        onLogSet: actions.onLogSet,
      ),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    [
                      ?workout.supersetLabels[slotId],
                      group.label.toUpperCase(),
                    ].join(' · '),
                    style: _eyebrow(p.readableGroupColor(group.color)),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    exercise.name,
                    style: SGText.display(24, color: p.text).copyWith(
                      height: 1.12,
                      letterSpacing: -1.32,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (note.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(note, style: SGText.body(14, color: p.text)),
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Exercise guide for ${exercise.name}',
              icon: Icon(Icons.play_circle_outline, color: p.textDim, size: 20),
              onPressed: actions.onGuide,
            ),
            PopupMenuButton<VoidCallback>(
              tooltip: 'Exercise actions for ${exercise.name}',
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: actions.onSwap,
                  child: Text('Swap ${exercise.name}'),
                ),
                if (actions.onSuperset case final onSuperset?)
                  PopupMenuItem(
                    value: onSuperset,
                    child: const Text('Superset with…'),
                  ),
                if (actions.onUndoSuperset case final onUndoSuperset?)
                  PopupMenuItem(
                    value: onUndoSuperset,
                    child: const Text('Undo superset'),
                  ),
                if (actions.onEditNote case final onEditNote?)
                  PopupMenuItem(
                    value: onEditNote,
                    child: Text(note.isEmpty ? 'Add note' : 'Edit note'),
                  ),
                PopupMenuItem(
                  value: actions.onViewProgress,
                  child: const Text('View progress'),
                ),
                for (final open in workout.otherOpenSets)
                  PopupMenuItem(
                    value: () => actions.onSelect(slotId, open.setIndex),
                    child: Text(
                      'Go to set ${open.setIndex + 1} · ${open.target}',
                    ),
                  ),
                PopupMenuItem(
                  value: actions.onAddSet,
                  child: const Text('Add set'),
                ),
                if (workout.canRemoveSet)
                  PopupMenuItem(
                    value: actions.onRemoveSet,
                    child: const Text('Remove extra set'),
                  ),
                PopupMenuItem(
                  enabled: !ref.read(restSettingSavingProvider),
                  value: () => actions.onChangeKind(otherKind),
                  child: Text('Rest as ${otherKind.name}'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        SetRowTransition(animate: false, highlight: null, child: editor),
        if (index != null || resting)
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: RestRow(
              day: day,
              kind: rest.kind,
              nextInSuperset: rest.next,
              idleTarget: request?.targetLine ?? '',
            ),
          ),
        for (var i = numSets - 1; i >= 0; i--)
          if (workout.savedSets[i] case final entry? when i != index)
            Padding(
              key: ValueKey(i),
              padding: const EdgeInsets.only(top: 6),
              child: SGCueMotion(
                cue: savedSet?.setIndex == i ? savedSet!.cue : null,
                child: _WorkoutSurface(
                  child: Row(
                    children: [
                      Expanded(
                        child: SetRowDone(
                          setIndex: i,
                          entry: entry,
                          checkCue: savedSet?.setIndex == i
                              ? savedSet!.check
                              : null,
                          syncLabel: pending[savedSetResource(entry)]?.label,
                          targetRir: targetAt(target?.rir, i, 2),
                          perHand: isPerHand(exercise.name),
                          onTap: () {
                            _showEditor(context);
                            actions.onSelect(slotId, i);
                          },
                        ),
                      ),
                      IconButton(
                        tooltip: 'Delete saved set ${i + 1}',
                        icon: Icon(
                          Icons.delete_outline,
                          size: 17,
                          color: p.textDim,
                        ),
                        onPressed: () => _delete(context, entry),
                      ),
                    ],
                  ),
                ),
              ),
            ),
      ],
    );
  }

  Future<void> _delete(BuildContext context, SetEntry entry) async {
    final confirmed = await confirmSetDeletion(context, entry.setIndex);
    if (confirmed && context.mounted) actions.onDeleteSet(entry);
  }
}

class _WorkoutSurface extends StatelessWidget {
  const _WorkoutSurface({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Material(
      color: p.surface,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: p.border),
        borderRadius: BorderRadius.circular(SGRadius.card),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}
