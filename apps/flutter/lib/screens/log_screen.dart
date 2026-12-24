import 'dart:async';
import 'dart:math' show max, min;

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../db/database.dart';
import '../db/queries.dart';
import '../models/history_import_data.dart';
import '../models/workout_route.dart';
import '../providers.dart';
import '../services/body_weight_load.dart';
import '../theme/groups.dart';
import '../widgets/sync_status.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_celebration.dart';
import '../theme/sg_motion.dart';
import '../theme/tokens.dart';
import '../widgets/guide_sheet.dart';
import '../widgets/history_day_sets.dart';
import '../widgets/day_program_editor.dart';
import '../widgets/meso_switcher.dart';
import '../widgets/set_row_active.dart';
import '../widgets/set_row_done.dart';
import '../widgets/swap_menu.dart';
import '../widgets/brand_mark.dart';
import '../widgets/welcome_view.dart';
import 'exercise_progress_screen.dart';

final _setDraftsProvider = Provider(
  (_) => <DayKey, Map<(String, int), SetInput>>{},
);

final _pendingSetResources = StreamProvider.autoDispose<Map<String, String>>((
  ref,
) async* {
  final sync = ref.watch(syncClientProvider);
  if (sync == null) return;
  Future<Map<String, String>> readQueue() async {
    if (sync.pending == 0 && sync.conflicts == 0) return {};
    final rows = await sync.pendingRows();
    return {
      for (final row in rows)
        if (row['resource'] case final String resource
            when resource.startsWith('set:'))
          resource: row['state'] == 'conflict' ? 'Needs review' : 'Queued',
    };
  }

  yield await readQueue();
  yield* sync.events.stream.asyncMap((_) => readQueue());
});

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
}

const _restDuration = Duration(minutes: 2);
final _restDeadlinesProvider = Provider((_) => <DayKey, DateTime>{});

class LogScreen extends ConsumerStatefulWidget {
  const LogScreen({super.key, required this.route, required this.onNavigate});

  final WorkoutRoute route;
  final void Function(Uri, {bool replace}) onNavigate;

  @override
  ConsumerState<LogScreen> createState() => _LogScreenState();
}

class _LogScreenState extends ConsumerState<LogScreen> {
  final _extras = <DayKey, Map<String, int>>{};
  Map<DayKey, Map<(String, int), SetInput>> get _drafts =>
      ref.read(_setDraftsProvider);

  PageController? _controller;
  PageController get _pageController => _controller!;
  Uri? _animatedLocation;
  bool _jumpingPage = false;
  bool _saving = false;
  DayKey? _lastSavedDay;
  _SavedSet? _savedSet;
  final _afterSave = Stopwatch();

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
    required int? nextSetIndex,
    double? weight,
    int? reps,
    int? rir,
  }) async {
    if (_saving ||
        (_lastSavedDay == effective && _afterSave.elapsedMilliseconds < 400)) {
      return;
    }
    _saving = true;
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
      await db.upsertSetEntry(
        sessionId: sessionId,
        exerciseId: exerciseId,
        slotId: slotId,
        setIndex: setIndex,
        weight: weight,
        reps: reps,
        rir: rir,
        done: true,
      );
      if (!mounted) return;
      HapticFeedback.lightImpact();
      _savedSet = (
        day: effective,
        slotId: slotId,
        setIndex: setIndex,
        cue: SGCue(),
        check: SGCue(),
      );
      ref.invalidate(suggestedWeightProvider(exerciseId));

      _drafts[effective]?.remove((slotId, setIndex));
      if (!editing) {
        setState(() {
          ref.read(_restDeadlinesProvider)[effective] = DateTime.now().add(
            _restDuration,
          );
        });
      }
      if (identical(widget.route, startedOn) &&
          widget.route.set == (slotId: slotId, setIndex: setIndex)) {
        widget.onNavigate(
          WorkoutRoute.session(
            effective,
            slot: nextSetIndex == null ? null : slotId,
            set: nextSetIndex,
          ),
          replace: true,
        );
      }
      _lastSavedDay = effective;
      _afterSave
        ..reset()
        ..start();
    } finally {
      _saving = false;
    }
  }

  void _selectDay(DayKey day, Uri location) {
    final target = day.weekIdx * 7 + day.dayIdx;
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
    final day = DayKey(meso.id, page ~/ 7, page % 7);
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
    final today = meso == null ? null : todayKeyFor(meso);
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

    final targetPage = effective.weekIdx * 7 + effective.dayIdx;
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

    return Scaffold(
      backgroundColor: p.bg,
      body: Column(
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
                final pageWeekIdx = index ~/ 7;
                final pageDayIdx = index % 7;
                final pageKey = DayKey(meso.id, pageWeekIdx, pageDayIdx);

                return ExcludeSemantics(
                  excluding: pageKey != effective,
                  child: _DayView(
                    meso: meso,
                    dayKey: pageKey,
                    bottomPad: bottomPad,
                    topPad: topPad,
                    selectDay: (day) {
                      if (day != pageKey) {
                        _selectDay(day, WorkoutRoute.session(day));
                      }
                    },
                    chooseDay: () => showSGSheet<void>(
                      context,
                      horizontalPadding: _dayStripInset(
                        MediaQuery.sizeOf(context).width,
                        20,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _DayPickerStrip(
                            meso: meso,
                            effective: pageKey,
                            onDaySelected: (week, day) {
                              Navigator.pop(context);
                              final chosen = DayKey(meso.id, week, day);
                              if (chosen != effective) {
                                _selectDay(
                                  chosen,
                                  WorkoutRoute.session(chosen),
                                );
                              }
                            },
                          ),
                          if (today != null && today != pageKey)
                            SGButton.ghost(
                              label: 'Today',
                              onTap: () {
                                Navigator.pop(context);
                                _selectDay(
                                  today,
                                  WorkoutRoute.session(
                                    meso.isActive ? null : today,
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                    ),
                    userActiveSet: pageKey == effective
                        ? widget.route.set
                        : null,
                    extraSetsBySlotId: _extras[pageKey] ?? const {},
                    drafts: _drafts.putIfAbsent(pageKey, () => {}),
                    nextTrainingDay: () => _nearestSession(
                      meso,
                      before: true,
                      from: daysIntoBlock(meso, pageKey) + 1,
                      fallback: false,
                    ),
                    savedSet: _savedSet?.day == pageKey ? _savedSet : null,
                    restDeadline: ref.read(_restDeadlinesProvider)[pageKey],
                    onSkipRest: () => setState(
                      () => ref.read(_restDeadlinesProvider).remove(pageKey),
                    ),
                    onLogSet: (exId, slotId, si, editing, next, w, r, ri) =>
                        _logSet(
                          effective: pageKey,
                          sessionId: ref
                              .read(sessionLogProvider(pageKey))
                              .value
                              ?.id,
                          exerciseId: exId,
                          slotId: slotId,
                          setIndex: si,
                          editing: editing,
                          nextSetIndex: next,
                          weight: w,
                          reps: r,
                          rir: ri,
                        ),
                    onActivate: (slotId, si) => widget.onNavigate(
                      WorkoutRoute.session(
                        pageKey,
                        slot: si == null ? null : slotId,
                        set: si,
                      ),
                      replace: true,
                    ),
                    onAddSet: (slotId) => setState(() {
                      final extras = _extras.putIfAbsent(pageKey, () => {});
                      extras[slotId] = (extras[slotId] ?? 0) + 1;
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
        ],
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
  final double bottomPad;
  final ValueChanged<DayKey> selectDay;
  final double topPad;
  final VoidCallback chooseDay;
  final ({String slotId, int setIndex})? userActiveSet;
  final Map<String, int> extraSetsBySlotId;
  final Map<(String, int), SetInput> drafts;
  final VoidCallback nextTrainingDay;
  final _SavedSet? savedSet;
  final DateTime? restDeadline;
  final VoidCallback onSkipRest;

  final Future<void> Function(
    String exId,
    String slotId,
    int setIndex,
    bool editing,
    int? nextSetIndex,
    double? weight,
    int reps,
    int rir,
  )
  onLogSet;
  final void Function(String slotId, int? setIndex) onActivate;
  final void Function(String slotId) onAddSet;
  final void Function(String slotId) onRemoveSet;
  final void Function(String panel, String slotId) onOpenPanel;
  final void Function(String exId, String entryId) onDeleteSet;

  const _DayView({
    required this.meso,
    required this.dayKey,
    required this.bottomPad,
    required this.selectDay,
    required this.topPad,
    required this.chooseDay,
    required this.userActiveSet,
    required this.extraSetsBySlotId,
    required this.drafts,
    required this.nextTrainingDay,
    required this.savedSet,
    required this.restDeadline,
    required this.onSkipRest,
    required this.onLogSet,
    required this.onActivate,
    required this.onAddSet,
    required this.onRemoveSet,
    required this.onOpenPanel,
    required this.onDeleteSet,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = pal(context);
    final planAsync = ref.watch(dayPlanProvider(dayKey));
    final targetsAsync = ref.watch(
      weekTargetsProvider(WeekKey(meso.id, dayKey.weekIdx)),
    );
    final sessionAsync = ref.watch(sessionLogProvider(dayKey));
    final sessionLog = sessionAsync.value;

    final items = planAsync.value ?? [];
    final targets = targetsAsync.value ?? {};

    final entriesAsync = sessionLog == null
        ? null
        : ref.watch(setsForLogProvider(sessionLog.id));
    final entriesList = entriesAsync?.value ?? <SetEntry>[];

    final entriesBySlot = <String, List<SetEntry>>{};
    for (final e in entriesList) {
      final key = e.slotId ?? e.exerciseId;
      (entriesBySlot[key] ??= []).add(e);
    }

    final results = [planAsync, targetsAsync, sessionAsync, ?entriesAsync];
    if (results.any((result) => result.isLoading && !result.hasValue)) {
      return const Center(child: LoadingMark());
    }
    final failed = results.firstWhereOrNull(
      (result) => result.hasError && !result.hasValue,
    );
    if (failed != null) {
      return Center(child: Text('${failed.error}'));
    }
    final isRestDay = items.isEmpty;
    final deload = _isDeloadWeek(meso, dayKey.weekIdx);
    final implicitActive = _computeActiveSet(
      items,
      entriesBySlot,
      targets,
      extraSetsBySlotId,
    );
    final explicit = userActiveSet;
    final effectiveActiveSet =
        explicit != null &&
            items.any(
              (item) =>
                  item.slot.id == explicit.slotId &&
                  explicit.setIndex <
                      _setCount(
                        targets[item.slot.id],
                        extraSetsBySlotId[item.slot.id] ?? 0,
                        entriesBySlot[item.slot.id] ?? const [],
                      ),
            )
        ? explicit
        : implicitActive;

    final inset = MediaQuery.sizeOf(context).width <= 350 ? 12.0 : 20.0;
    final padding = EdgeInsets.fromLTRB(
      inset,
      topPad + inset,
      inset,
      bottomPad,
    );
    if (isRestDay) {
      return ListView(
        padding: padding,
        children: [
          _SessionHeader(day: dayKey, deload: deload, chooseDay: chooseDay),
          if (isHistoryBlock(meso.id) && entriesList.isNotEmpty)
            HistoryDaySets(entries: entriesList)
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

    final selected =
        items.firstWhereOrNull(
          (item) => item.slot.id == effectiveActiveSet?.slotId,
        ) ??
        items.first;
    if (savedSet?.slotId != selected.slot.id) savedSet?.discard();
    final setCounts = {
      for (final item in items)
        item.slot.id: _setCount(
          targets[item.slot.id],
          extraSetsBySlotId[item.slot.id] ?? 0,
          entriesBySlot[item.slot.id] ?? const [],
        ),
    };
    final desktop = MediaQuery.sizeOf(context).width >= 900;
    final split = MediaQuery.sizeOf(context).width >= 1025;
    final otherItems = items.where((item) => item != selected);
    final progress = [
      for (final item in items)
        for (var i = 0; i < setCounts[item.slot.id]!; i++)
          (
            color: MuscleGroupX.fromString(item.group).color,
            done:
                entriesBySlot[item.slot.id]?.any(
                  (e) => e.setIndex == i && e.done,
                ) ??
                false,
          ),
    ];
    final logged = progress.where((set) => set.done).length;
    final complete = implicitActive == null;

    final title =
        ref
            .watch(programDayProvider(ProgramDayKey(meso.id, dayKey.dayIdx)))
            .value
            ?.label ??
        items
            .map((item) => MuscleGroupX.fromString(item.group).label)
            .toSet()
            .join(' & ');
    Widget logger(Animation<double> celebration) {
      final heading = Text(
        complete ? 'Workout complete' : title,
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
            count: '$logged / ${progress.length} sets',
          ),
          const SizedBox(height: 10),
          if (complete)
            SGSettle(animation: celebration, child: heading)
          else
            heading,
          const SizedBox(height: 12),
          Semantics(
            label: 'Workout progress',
            value: '$logged of ${progress.length} sets',
            child: RepaintBoundary(
              child: SGBarMotion(
                fractions: {
                  for (final (i, set) in progress.indexed) i: set.done ? 1 : 0,
                },
                builder: (context, fraction) => Row(
                  children: [
                    for (final (i, set) in progress.indexed)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: SGRipple(
                            animation: celebration,
                            index: i,
                            count: progress.length,
                            child: SGBar.horizontal(
                              height: 4,
                              fraction: fraction(i),
                              color: set.color,
                              track: p.railBg,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 13),
          Row(
            children: [
              Expanded(
                child: Text('CURRENT EXERCISE', style: _eyebrow(p.textDim)),
              ),
              if (!desktop)
                const Flexible(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: SyncStatus(compact: true),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          _ExerciseCard(
            key: ValueKey(selected.slot.id),
            savedSet: savedSet?.slotId == selected.slot.id ? savedSet : null,
            item: selected,
            deload: deload,
            group: MuscleGroupX.fromString(selected.group),
            target: targets[selected.slot.id],
            entries: entriesBySlot[selected.slot.id] ?? const [],
            activeIndex: effectiveActiveSet?.setIndex,
            numSets: setCounts[selected.slot.id]!,
            extraSets: extraSetsBySlotId[selected.slot.id] ?? 0,
            sessionId: sessionLog?.id,
            day: dayKey,
            rest: restDeadline == null
                ? null
                : _RestTimer(
                    key: ValueKey(restDeadline),
                    deadline: restDeadline!,
                    onSkip: onSkipRest,
                  ),
            onLogSet: (si, editing, next, w, r, ri) => onLogSet(
              selected.exerciseId,
              selected.slot.id,
              si,
              editing,
              next,
              w,
              r,
              ri,
            ),
            onActivate: (si) => onActivate(selected.slot.id, si),
            onAddSet: () => onAddSet(selected.slot.id),
            onRemoveSet: () => onRemoveSet(selected.slot.id),
            onDeleteSet: (id) => onDeleteSet(selected.exerciseId, id),
            drafts: drafts,
            onGuide: () => onOpenPanel('guide', selected.slot.id),
            onSwap: () => onOpenPanel('swap', selected.slot.id),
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
                      entries: entriesBySlot[item.slot.id] ?? const [],
                      count: setCounts[item.slot.id]!,
                      drafts: drafts,
                      onSelect: (index) => onActivate(item.slot.id, index),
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
                _DayPickerStrip(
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
                        value: '$logged of ${progress.length}',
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
                        entries: entriesBySlot[item.slot.id] ?? const [],
                        count: setCounts[item.slot.id]!,
                        drafts: drafts,
                        outline: true,
                        target: targets[item.slot.id],
                        onSelect: (index) => onActivate(item.slot.id, index),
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
      complete: complete,
      builder: (context, celebration) =>
          split ? splitView(logger(celebration)) : logger(celebration),
    );
  }

  String _elapsed(DateTime? started) {
    if (started == null) return '—';
    final minutes = DateTime.now().difference(started).inMinutes;
    return minutes < 0 || minutes >= 1440 ? '—' : '$minutes min';
  }

  static ({String slotId, int setIndex})? _computeActiveSet(
    List<ExerciseSlotWithExercise> items,
    Map<String, List<SetEntry>> entriesBySlot,
    Map<String, WeekTarget> targets,
    Map<String, int> extras,
  ) {
    for (final item in items) {
      final target = targets[item.slot.id];
      final entries = entriesBySlot[item.slot.id] ?? [];
      final setsCount =
          (target?.reps.length ?? 3) + (extras[item.slot.id] ?? 0);
      for (var i = 0; i < setsCount; i++) {
        final done = entries.firstWhereOrNull((e) => e.setIndex == i && e.done);
        if (done == null) return (slotId: item.slot.id, setIndex: i);
      }
    }
    return null;
  }
}

const _minDayChipExtent = 44.0;

double _dayStripInset(double width, double preferred) =>
    min(preferred, max(0, (width - 7 * _minDayChipExtent) / 2));

class _DayPickerStrip extends ConsumerStatefulWidget {
  final Mesocycle meso;
  final DayKey effective;
  final void Function(int weekIdx, int dayIdx) onDaySelected;

  const _DayPickerStrip({
    required this.meso,
    required this.effective,
    required this.onDaySelected,
  });

  @override
  ConsumerState<_DayPickerStrip> createState() => _DayPickerStripState();
}

class _DayPickerStripState extends ConsumerState<_DayPickerStrip> {
  final List<GlobalKey> _weekKeys = [];

  @override
  void initState() {
    super.initState();
    _updateKeys();
    _scrollToActive();
  }

  @override
  void didUpdateWidget(_DayPickerStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    bool shouldScroll = false;
    if (widget.meso.numWeeks != oldWidget.meso.numWeeks) {
      _updateKeys();
      shouldScroll = true;
    }
    if (widget.effective.weekIdx != oldWidget.effective.weekIdx) {
      shouldScroll = true;
    }
    if (shouldScroll) {
      _scrollToActive();
    }
  }

  void _updateKeys() {
    _weekKeys.clear();
    for (int i = 0; i < widget.meso.numWeeks; i++) {
      _weekKeys.add(GlobalKey());
    }
  }

  void _scrollToActive() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final chip = _weekKeys[widget.effective.weekIdx].currentContext;
      final renderObject = chip?.findRenderObject();
      if (chip != null && renderObject != null) {
        Scrollable.of(chip).position.ensureVisible(
          renderObject,
          duration: SGMotion.of(context, SGMotion.scroll),
          curve: Curves.easeInOut,
          alignment: 0.5,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);

    final groups = ref
        .watch(
          calendarDayGroupsProvider((widget.meso.id, widget.meso.numWeeks)),
        )
        .value;
    return Column(
      children: [
        Stack(
          children: [
            SizedBox(
              height: 52,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Row(
                  children: List.generate(widget.meso.numWeeks, (i) {
                    final active = widget.effective.weekIdx == i;
                    final deload = _isDeloadWeek(widget.meso, i);
                    return Semantics(
                      key: _weekKeys[i],
                      label: 'WEEK ${i + 1}${deload ? ', Deload' : ''}',
                      button: true,
                      selected: active,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () =>
                            widget.onDaySelected(i, widget.effective.dayIdx),
                        child: Container(
                          margin: const EdgeInsets.only(
                            right: 8,
                            top: 4,
                            bottom: 4,
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          decoration: BoxDecoration(
                            color: active ? p.text : p.chipBg,
                            borderRadius: BorderRadius.circular(SGRadius.card),
                          ),
                          child: Center(
                            child: Text(
                              'WEEK ${i + 1}${deload ? ' D' : ''}',
                              semanticsLabel: '',
                              style: SGText.mono(
                                11,
                                color: active ? p.bg : p.textDim,
                                weight: active
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ),
            Positioned(
              right: -1,
              top: 0,
              bottom: 0,
              width: 40,
              child: IgnorePointer(
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerRight,
                      end: Alignment.centerLeft,
                      colors: [p.bg, p.bg.withValues(alpha: 0)],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        LayoutBuilder(
          builder: (context, bounds) {
            final inset = _dayStripInset(bounds.maxWidth, 16);
            final height = max(
              _minDayChipExtent,
              (bounds.maxWidth - 2 * inset) / 7,
            );
            return Padding(
              padding: EdgeInsets.fromLTRB(inset, 4, inset, 12),
              child: Row(
                children: [
                  for (int i = 0; i < 7; i++)
                    Expanded(
                      child: SizedBox(
                        height: height,
                        child: _dayChip(
                          context,
                          i,
                          groups?[(widget.effective.weekIdx, i)] ??
                              MuscleGroup.rest,
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _dayChip(BuildContext context, int dayIdx, MuscleGroup group) {
    final p = pal(context);
    final active = widget.effective.dayIdx == dayIdx;
    final day = DayKey(widget.meso.id, widget.effective.weekIdx, dayIdx);
    final log = ref.watch(sessionLogProvider(day)).value;
    final saved =
        log != null &&
        (ref.watch(setsForLogProvider(log.id)).value?.any((set) => set.done) ??
            false);
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

    return Semantics(
      button: true,
      selected: active,
      label: '${days[dayIdx]}, ${saved ? 'sets logged' : group.label}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onDaySelected(widget.effective.weekIdx, dayIdx),
        child: AnimatedContainer(
          margin: const EdgeInsets.symmetric(horizontal: 2),
          duration: SGMotion.of(context, SGMotion.quick),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            color: active
                ? group.color
                : group.tint(Theme.of(context).brightness),
            borderRadius: BorderRadius.circular(SGRadius.card),
            border: Border.all(
              color: active ? Colors.transparent : p.border,
              width: 0.5,
            ),
          ),
          child: Center(
            child: saved
                ? Icon(
                    SGIcons.check,
                    size: 16,
                    color: active ? Colors.black : p.textDim,
                  )
                : Text(
                    days[dayIdx].substring(0, 1),
                    style: SGText.mono(
                      13,
                      color: active ? Colors.black : p.textDim,
                      weight: active ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
          ),
        ),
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

bool _isDeloadWeek(Mesocycle meso, int weekIdx) =>
    meso.deloadWeeks.split(',').contains('$weekIdx');

int _setCount(WeekTarget? target, int extras, List<SetEntry> entries) =>
    entries.fold(
      (target?.reps.length ?? 3) + extras,
      (count, entry) => max(count, entry.setIndex + 1),
    );

bool _isPerHand(Exercise exercise) => RegExp(
  r'\b(?:dumbbells?|db)\b',
  caseSensitive: false,
).hasMatch(exercise.name);

int _targetAt(List<int>? values, int index, int fallback) =>
    values == null || values.isEmpty
    ? fallback
    : index < values.length
    ? values[index]
    : values.last;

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
    this.outline = false,
    this.target,
  });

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
    final done = entries
        .where((entry) => entry.done)
        .map((entry) => entry.setIndex)
        .toSet();
    final available = List.generate(
      count,
      (i) => i,
    ).where((i) => !done.contains(i));
    final draftIndex = drafts.keys
        .where((key) => key.$1 == item.slot.id && key.$2 < count)
        .lastOrNull
        ?.$2;
    final next = available.firstOrNull;
    final index = draftIndex ?? next ?? 0;
    final draft = drafts[(item.slot.id, index)];
    final summary = draft == null
        ? null
        : [
            if (draft.weight.isNotEmpty)
              '${draft.weight} ${_isPerHand(item.exercise) ? 'kg/hand' : 'kg'}',
            if (draft.reps.isNotEmpty) '${draft.reps} reps',
            if (draft.rir.isNotEmpty) '${draft.rir} RIR',
          ].join(' · ');
    final prescription = next == null
        ? 'Complete'
        : '${_targetAt(target?.reps, next, 10)} reps at ${_targetAt(target?.rir, next, 2)} RIR';
    final draftLabel = done.contains(index) ? 'Unsaved edit' : 'Draft';
    final subtitle = summary == null
        ? (outline ? prescription : null)
        : summary.isEmpty
        ? draftLabel
        : '$draftLabel · $summary';
    return ListTile(
      dense: true,
      minTileHeight: 44,
      horizontalTitleGap: 7,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      leading: SGGroupDot(MuscleGroupX.fromString(item.group), size: 6),
      minLeadingWidth: 8,
      title: Text(
        item.name,
        style: SGText.body(14, weight: FontWeight.w700, color: p.text),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              style: SGText.body(
                12,
                color: summary == null ? p.textDim : p.accentText,
              ),
            ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${done.length} / $count',
            style: SGText.body(12, color: p.textDim),
          ),
          const SizedBox(width: 4),
          Icon(Icons.chevron_right, size: 18, color: p.textDim),
        ],
      ),
      onTap: () {
        if (!outline) _showEditor(context);
        onSelect(index);
      },
    );
  }
}

class _ExerciseCard extends ConsumerWidget {
  final _SavedSet? savedSet;
  final bool deload;
  final ExerciseSlotWithExercise item;
  final MuscleGroup group;
  final WeekTarget? target;
  final List<SetEntry> entries;
  final int? activeIndex;
  final int numSets;
  final int extraSets;
  final String? sessionId;
  final DayKey day;
  final Widget? rest;
  final Future<void> Function(int, bool, int?, double?, int, int) onLogSet;
  final ValueChanged<int?> onActivate;
  final VoidCallback onAddSet;
  final VoidCallback onRemoveSet;
  final ValueChanged<String> onDeleteSet;
  final VoidCallback onGuide;
  final VoidCallback onSwap;
  final Map<(String, int), SetInput> drafts;

  const _ExerciseCard({
    super.key,
    required this.savedSet,
    required this.item,
    required this.deload,
    required this.group,
    required this.target,
    required this.entries,
    required this.activeIndex,
    required this.numSets,
    required this.extraSets,
    required this.sessionId,
    required this.day,
    required this.rest,
    required this.onLogSet,
    required this.onActivate,
    required this.onAddSet,
    required this.onRemoveSet,
    required this.onDeleteSet,
    required this.onGuide,
    required this.onSwap,
    required this.drafts,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = pal(context);
    final exercise = item.exercise;
    final perHand = _isPerHand(exercise);
    final completed = {
      for (final entry in entries)
        if (entry.done) entry.setIndex: entry,
    };
    final pending = completed.isEmpty
        ? null
        : ref.watch(_pendingSetResources).value;
    final indexes = List.generate(numSets, (i) => i);
    final index = activeIndex;
    final firstIncomplete = indexes.firstWhereOrNull(
      (i) => i != index && !completed.containsKey(i),
    );
    final baseNumSets = target?.reps.length ?? 3;
    final editor = index == null
        ? _WorkoutSurface(
            child: Padding(
              padding: const EdgeInsets.all(13),
              child: Text(
                'Exercise complete · $numSets / $numSets sets',
                style: SGText.body(15, weight: FontWeight.w800, color: p.text),
              ),
            ),
          )
        : SetRowActive(
            key: ValueKey(index),
            setIndex: index,
            setCount: numSets,
            deload: deload,
            guidanceEnabled:
                target != null &&
                index < target!.reps.length &&
                index < target!.rir.length &&
                ref.watch(targetGuidanceProvider).value == true,
            exerciseId: exercise.id,
            sessionId: sessionId,
            guidanceKey:
                '${day.mesoId}:${day.weekIdx}:${day.dayIdx}:${item.slot.id}',
            targetReps: _targetAt(target?.reps, index, 10),
            targetRir: _targetAt(target?.rir, index, 2),
            suggestedWeight: ref
                .watch(suggestedWeightProvider(exercise.id))
                .value,
            initialEntry: completed[index],
            draft: drafts[(item.slot.id, index)],
            onDraft: (draft) => drafts
              ..remove((item.slot.id, index))
              ..[(item.slot.id, index)] = draft,
            onCancel: () {
              drafts.remove((item.slot.id, index));
              onActivate(firstIncomplete);
            },
            recentSessionEntry: completed.values
                .where((entry) => entry.setIndex < index)
                .sortedBy((entry) => entry.setIndex)
                .lastOrNull,
            group: group,
            perHand: perHand,
            fullBodyWeight: isFullBodyWeight(exercise.name),
            onLogSet: (w, r, ri) => onLogSet(
              index,
              completed.containsKey(index),
              firstIncomplete,
              w,
              r,
              ri,
            ),
          );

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
                    group.label.toUpperCase(),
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
                ],
              ),
            ),
            IconButton(
              tooltip: 'Exercise guide for ${exercise.name}',
              icon: Icon(Icons.play_circle_outline, color: p.textDim, size: 20),
              onPressed: onGuide,
            ),
            PopupMenuButton<VoidCallback>(
              tooltip: 'Exercise actions for ${exercise.name}',
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: onSwap,
                  child: Text('Swap ${exercise.name}'),
                ),
                PopupMenuItem(
                  value: () => openExerciseProgress(context, exercise),
                  child: const Text('View progress'),
                ),
                for (final i in indexes)
                  if (i != index && !completed.containsKey(i))
                    PopupMenuItem(
                      value: () => onActivate(i),
                      child: Text(
                        'Go to set ${i + 1} · '
                        '${_targetAt(target?.reps, i, 10)} reps, '
                        'RIR ${_targetAt(target?.rir, i, 2)}',
                      ),
                    ),
                PopupMenuItem(value: onAddSet, child: const Text('Add set')),
                if (extraSets > 0 &&
                    entries.every(
                      (entry) => entry.setIndex < baseNumSets + extraSets - 1,
                    ))
                  PopupMenuItem(
                    value: onRemoveSet,
                    child: const Text('Remove extra set'),
                  ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        SetRowTransition(animate: false, highlight: null, child: editor),
        ?rest,
        for (final i in indexes.reversed)
          if (completed[i] case final entry? when i != index)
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
                          syncLabel:
                              pending?['set:${entry.sessionId}:${entry.slotId}:$i'],
                          targetRir: _targetAt(target?.rir, i, 2),
                          perHand: perHand,
                          onTap: () {
                            _showEditor(context);
                            onActivate(i);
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
                        onPressed: () => _confirmDelete(context, entry),
                      ),
                    ],
                  ),
                ),
              ),
            ),
      ],
    );
  }

  Future<void> _confirmDelete(BuildContext context, SetEntry entry) async {
    final confirmed = await showSGConfirmation(
      context,
      title: 'Delete saved set ${entry.setIndex + 1}?',
      confirmLabel: 'Delete set',
    );
    if (confirmed != true || !context.mounted) return;
    drafts.remove((item.slot.id, entry.setIndex));
    onDeleteSet(entry.id);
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

class _RestTimer extends StatefulWidget {
  const _RestTimer({super.key, required this.deadline, required this.onSkip});

  final DateTime deadline;
  final VoidCallback onSkip;

  @override
  State<_RestTimer> createState() => _RestTimerState();
}

class _RestTimerState extends State<_RestTimer> {
  Timer? _ticker;
  SGCue? _cue;
  int get _seconds =>
      (widget.deadline.difference(DateTime.now()).inMilliseconds / 1000).ceil();

  @override
  void initState() {
    super.initState();
    if (_seconds >= _restDuration.inSeconds) _cue = SGCue(highlights: false);
    if (_seconds > 0) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (ticker) {
        if (_seconds <= 0) {
          ticker.cancel();
          _cue = SGCue(settles: false);
        }
        setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final remaining = max(0, _seconds);

    final p = pal(context);
    final time =
        '${remaining ~/ 60}:${(remaining % 60).toString().padLeft(2, '0')}';
    return Padding(
      padding: const EdgeInsets.only(top: 7),
      child: SGCueMotion(
        cue: _cue,
        child: _WorkoutSurface(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 12, right: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        remaining == 0 ? 'REST COMPLETE' : 'REST TIMER',
                        style: _eyebrow(p.accentText),
                      ),
                    ),
                    Text(time, style: SGText.display(17, color: p.text)),
                    TextButton(
                      onPressed: widget.onSkip,
                      child: Text(remaining == 0 ? 'Done' : 'Skip'),
                    ),
                  ],
                ),
              ),
              LinearProgressIndicator(
                value: (remaining / _restDuration.inSeconds).clamp(0.0, 1.0),
                minHeight: 2,
                color: p.accent,
                backgroundColor: p.railBg,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
