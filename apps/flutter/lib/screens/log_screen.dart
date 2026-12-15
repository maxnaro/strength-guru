import 'dart:math' show max;

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../db/queries.dart';
import '../models/workout_route.dart';
import '../providers.dart';
import '../theme/groups.dart';
import '../theme/sg_atoms.dart';
import '../theme/tokens.dart';
import '../widgets/guide_sheet.dart';
import '../widgets/meso_switcher.dart';
import '../widgets/set_row_active.dart';
import '../widgets/set_row_done.dart';
import '../widgets/set_row_inactive.dart';
import '../widgets/swap_menu.dart';

final _setDraftsProvider = Provider(
  (_) => <DayKey, Map<(String, int), SetDraft>>{},
);

class LogScreen extends ConsumerStatefulWidget {
  const LogScreen({super.key, required this.route, required this.onNavigate});

  final WorkoutRoute route;
  final void Function(Uri, {bool replace}) onNavigate;

  @override
  ConsumerState<LogScreen> createState() => _LogScreenState();
}

class _LogScreenState extends ConsumerState<LogScreen> {
  final _extras = <DayKey, Map<String, int>>{};
  Map<DayKey, Map<(String, int), SetDraft>> get _drafts =>
      ref.read(_setDraftsProvider);

  PageController? _controller;
  PageController get _pageController => _controller!;
  Uri? _animatedLocation;
  bool _jumpingPage = false;
  bool _saving = false;
  DayKey? _lastSavedDay;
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
    double? weight,
    int? reps,
    int? rir,
  }) async {
    // A quick switch to another workout is not a double tap.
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
      ref.invalidate(suggestedWeightProvider(exerciseId));

      _drafts[effective]?.remove((slotId, setIndex));
      if (identical(widget.route, startedOn) &&
          widget.route.set == (slotId: slotId, setIndex: setIndex)) {
        widget.onNavigate(WorkoutRoute.session(effective), replace: true);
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
    // A long PageView animation builds and queries every day it crosses.
    // Keep the slide for neighbors and let route sync jump longer distances.
    final target = day.weekIdx * 7 + day.dayIdx;
    if (_pageController.hasClients &&
        (_pageController.page! - target).abs() <= 1 &&
        !MediaQuery.disableAnimationsOf(context)) {
      _animatedLocation = location;
      _pageController
          .animateToPage(
            target,
            duration: const Duration(milliseconds: 220),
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
    // Defer the route update if page selection was reported during layout.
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
      final day = DayKey(meso.id, i ~/ 7, i % 7);
      final entries = await ref.read(dayPlanProvider(day).future);
      if (!mounted) return;
      if (entries.isNotEmpty) {
        widget.onNavigate(WorkoutRoute.session(day));
        return;
      }
    }
    if (!mounted) return;
    if (fallback) {
      widget.onNavigate(
        WorkoutRoute.session(DayKey(meso.id, start ~/ 7, start % 7)),
      );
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
    final bottomPad =
        MediaQuery.of(context).padding.bottom + SGTabBar.kBaseHeight + 16;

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
        body: Center(child: CircularProgressIndicator(color: p.accent)),
      );
    }

    if (meso == null || effective == null) {
      final before = meso != null && DateTime.now().isBefore(meso.startDate);
      return Scaffold(
        backgroundColor: p.bg,
        body: Center(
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
                TextButton(
                  onPressed: () => _nearestSession(meso, before: before),
                  child: Text(
                    before ? 'First training day' : 'Last training day',
                  ),
                ),
            ],
          ),
        ),
      );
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
    // Sync PageController with effective DayKey AFTER build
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
          _SessionHeader(
            group:
                ref.watch(dayGroupProvider(effective)).value ??
                MuscleGroup.rest,
            title:
                ref
                    .watch(
                      programDayProvider(
                        ProgramDayKey(meso.id, effective.dayIdx),
                      ),
                    )
                    .value
                    ?.label ??
                '${(ref.watch(dayGroupProvider(effective)).value ?? MuscleGroup.rest).label} Session',
            plateLabel:
                (ref
                            .watch(
                              programDayProvider(
                                ProgramDayKey(meso.id, effective.dayIdx),
                              ),
                            )
                            .value
                            ?.label ??
                        (ref.watch(dayGroupProvider(effective)).value ??
                                MuscleGroup.rest)
                            .label)
                    .toUpperCase(),
            meso: meso,
            effective: effective,
            topPad: topPad,
            isToday:
                today != null &&
                effective.weekIdx == today.weekIdx &&
                effective.dayIdx == today.dayIdx,
            onTapToday: today == null
                ? null
                : () {
                    _selectDay(
                      today,
                      WorkoutRoute.session(meso.isActive ? null : today),
                    );
                  },
          ),
          _DayPickerStrip(
            meso: meso,
            effective: effective,
            onDaySelected: (weekIdx, dayIdx) {
              final day = DayKey(meso.id, weekIdx, dayIdx);
              if (day != effective) _selectDay(day, WorkoutRoute.session(day));
            },
          ),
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

                return _DayView(
                  meso: meso,
                  dayKey: pageKey,
                  bottomPad: bottomPad,
                  userActiveSet: pageKey == effective ? widget.route.set : null,
                  extraSetsBySlotId: _extras[pageKey] ?? const {},
                  drafts: _drafts.putIfAbsent(pageKey, () => {}),
                  nextTrainingDay: () => _nearestSession(
                    meso,
                    before: true,
                    from: index + 1,
                    fallback: false,
                  ),
                  onLogSet: (exId, slotId, si, w, r, ri) => _logSet(
                    effective: pageKey,
                    sessionId: ref.read(sessionLogProvider(pageKey)).value?.id,
                    exerciseId: exId,
                    slotId: slotId,
                    setIndex: si,
                    weight: w,
                    reps: r,
                    rir: ri,
                  ),
                  onActivate: (slotId, si) => widget.onNavigate(
                    WorkoutRoute.session(pageKey, slot: slotId, set: si),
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
      appBar: AppBar(
        title: Text(panel == 'guide' ? 'Exercise guide' : 'Swap exercise'),
        leading: BackButton(onPressed: close),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 90),
        children: [
          if (item == null)
            if (plan.isLoading)
              const Center(child: CircularProgressIndicator())
            else
              const ListTile(title: Text('Exercise not found.'))
          else if (panel == 'guide')
            GuideSheet(key: ValueKey(item.slot.id), exerciseName: item.name)
          else
            SwapMenu(
              key: ValueKey(item.slot.id),
              currentExercise: item.exercise,
              slotId: item.slot.id,
              dayKey: day,
              meso: meso,
              onCancel: close,
              onSwapped: (slot) => widget.onNavigate(
                WorkoutRoute.session(day, slot: slot, set: 0),
                replace: true,
              ),
            ),
        ],
      ),
    );
  }
}

// ── Day View ──────────────────────────────────────────────────────────────────

class _DayView extends ConsumerWidget {
  final Mesocycle meso;
  final DayKey dayKey;
  final double bottomPad;
  final ({String slotId, int setIndex})? userActiveSet;
  final Map<String, int> extraSetsBySlotId;
  final Map<(String, int), SetDraft> drafts;
  final VoidCallback nextTrainingDay;

  final Future<void> Function(
    String exId,
    String slotId,
    int setIndex,
    double? weight,
    int reps,
    int rir,
  )
  onLogSet;
  final void Function(String slotId, int setIndex) onActivate;
  final void Function(String slotId) onAddSet;
  final void Function(String slotId) onRemoveSet;
  final void Function(String panel, String slotId) onOpenPanel;
  final void Function(String exId, String entryId) onDeleteSet;

  const _DayView({
    required this.meso,
    required this.dayKey,
    required this.bottomPad,
    required this.userActiveSet,
    required this.extraSetsBySlotId,
    required this.drafts,
    required this.nextTrainingDay,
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
      return const Center(child: CircularProgressIndicator());
    }
    final failed = results.firstWhereOrNull(
      (result) => result.hasError && !result.hasValue,
    );
    if (failed != null) {
      return Center(child: Text('${failed.error}'));
    }
    final isRestDay = items.isEmpty;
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
                      max(
                        (targets[item.slot.id]?.reps.length ?? 3) +
                            (extraSetsBySlotId[item.slot.id] ?? 0),
                        (entriesBySlot[item.slot.id] ?? []).fold(
                          0,
                          (count, entry) => max(count, entry.setIndex + 1),
                        ),
                      ),
            )
        ? explicit
        : implicitActive;

    if (isRestDay) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Rest day', style: SGText.display(24, color: p.text)),
            TextButton(
              onPressed: nextTrainingDay,
              child: const Text('Next training day'),
            ),
          ],
        ),
      );
    }

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.only(top: 12),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate((ctx, i) {
              final item = items[i];
              final ex = item.exercise;
              final target = targets[item.slot.id];
              final exGroup = MuscleGroupX.fromString(ex.group);
              final exEntries = entriesBySlot[item.slot.id] ?? [];
              return Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: _ExerciseCard(
                  item: item,
                  group: exGroup,
                  target: target,
                  entries: exEntries,
                  activeSet: effectiveActiveSet,
                  animateSelection:
                      explicit != null && explicit == effectiveActiveSet,
                  extraSets: extraSetsBySlotId[item.slot.id] ?? 0,
                  sessionId: sessionLog?.id,
                  onLogSet: (si, w, r, ri) =>
                      onLogSet(ex.id, item.slot.id, si, w, r, ri),
                  onActivate: (si) => onActivate(item.slot.id, si),
                  onAddSet: () => onAddSet(item.slot.id),
                  onRemoveSet: () => onRemoveSet(item.slot.id),
                  onDeleteSet: (entryId) => onDeleteSet(ex.id, entryId),
                  drafts: drafts,
                  onGuide: () => onOpenPanel('guide', item.slot.id),
                  onSwap: () => onOpenPanel('swap', item.slot.id),
                ),
              );
            }, childCount: items.length),
          ),
        ),
        SliverToBoxAdapter(child: SizedBox(height: bottomPad)),
      ],
    );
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

// ── Day picker strip ──────────────────────────────────────────────────────────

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
      final key = _weekKeys[widget.effective.weekIdx];
      if (key.currentContext != null) {
        Scrollable.ensureVisible(
          key.currentContext!,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 180),
          curve: Curves.easeInOut,
          alignment: 0.5, // Center it if possible
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);

    // Share the calendar query instead of loading seven full exercise plans.
    final groups = ref
        .watch(
          calendarDayGroupsProvider((widget.meso.id, widget.meso.numWeeks)),
        )
        .value;
    return Column(
      children: [
        // Weeks
        Stack(
          children: [
            SizedBox(
              height: 52,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                itemCount: widget.meso.numWeeks,
                itemBuilder: (ctx, i) {
                  final active = widget.effective.weekIdx == i;
                  return Semantics(
                    key: _weekKeys[i],
                    label: 'WEEK ${i + 1}',
                    button: true,
                    selected: active,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () =>
                          widget.onDaySelected(i, widget.effective.dayIdx),
                      child: Container(
                        margin: const EdgeInsets.only(
                          right: 8,
                          top: 8,
                          bottom: 8,
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        decoration: BoxDecoration(
                          color: active ? p.text : p.chipBg,
                          borderRadius: BorderRadius.circular(SGRadius.chip),
                        ),
                        child: Center(
                          child: Text(
                            'WEEK ${i + 1}',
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
                },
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
        // Days
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Row(
            children: [
              for (int i = 0; i < 7; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: _dayChip(
                        context,
                        i,
                        groups?[(widget.effective.weekIdx, i)] ??
                            MuscleGroup.rest,
                      ),
                    ),
                  ),
                ),
            ],
          ),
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
        onTap: () => widget.onDaySelected(widget.effective.weekIdx, dayIdx),
        child: AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: active
                ? group.color
                : group.tint(Theme.of(context).brightness),
            shape: BoxShape.circle,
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

// ── Session header ────────────────────────────────────────────────────────────

class _SessionHeader extends StatelessWidget {
  final MuscleGroup group;
  final String title;
  final String plateLabel;
  final Mesocycle meso;
  final DayKey effective;
  final double topPad;
  final bool isToday;
  final VoidCallback? onTapToday;

  const _SessionHeader({
    required this.group,
    required this.title,
    required this.plateLabel,
    required this.meso,
    required this.effective,
    required this.topPad,
    required this.isToday,
    this.onTapToday,
  });

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final brightness = Theme.of(context).brightness;
    const days = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];

    return Container(
      color: p.bg,
      padding: EdgeInsets.only(top: topPad),
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: group.tint(brightness),
          borderRadius: BorderRadius.circular(SGRadius.card),
          border: Border.all(color: p.borderStrong, width: 0.5),
        ),
        child: Row(
          children: [
            SGPlateDisc(size: 32, label: plateLabel, color: group.color),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    title.endsWith('Session') ? title : '$title Session',
                    style: SGText.display(15, color: p.text),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                  Text(
                    'WEEK ${effective.weekIdx + 1} · '
                    '${days[effective.dayIdx]}',
                    style: SGText.mono(10, color: p.textDim),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                ],
              ),
            ),
            if (!isToday && onTapToday != null) ...[
              const SizedBox(width: 8),
              GestureDetector(
                onTap: onTapToday,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: p.accent.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text('Today', style: SGText.mono(10, color: p.accent)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ── Exercise card ─────────────────────────────────────────────────────────────

class _ExerciseCard extends ConsumerWidget {
  final ExerciseSlotWithExercise item;
  final MuscleGroup group;
  final WeekTarget? target;
  final List<SetEntry> entries;
  final ({String slotId, int setIndex})? activeSet;
  final bool animateSelection;
  final int extraSets;
  final String? sessionId;
  final Future<void> Function(int setIndex, double? weight, int reps, int rir)
  onLogSet;
  final void Function(int setIndex) onActivate;
  final VoidCallback onAddSet;
  final VoidCallback onRemoveSet;
  final void Function(String entryId) onDeleteSet;
  final VoidCallback onGuide;
  final VoidCallback onSwap;
  final Map<(String, int), SetDraft> drafts;

  const _ExerciseCard({
    required this.item,
    required this.group,
    required this.target,
    required this.entries,
    required this.activeSet,
    required this.animateSelection,
    required this.extraSets,
    required this.sessionId,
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
    final baseNumSets = target?.reps.length ?? 3;
    final exercise = item.exercise;
    final entriesMaxIdx = entries.isEmpty
        ? -1
        : entries.map((e) => e.setIndex).reduce(max);
    final numSets = max(baseNumSets + extraSets, entriesMaxIdx + 1);
    final completed = {
      for (final e in entries)
        if (e.done) e.setIndex: e,
    };
    final doneCount = completed.length;
    final isDone = doneCount >= numSets;
    final isCurrent = activeSet?.slotId == item.slot.id;

    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(SGRadius.card),
        border: Border.all(
          color: isDone ? p.success.withValues(alpha: 0.3) : p.border,
          width: 0.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Row(
              children: [
                SGGroupDot(group, size: 8),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    exercise.name,
                    style: SGText.body(
                      15,
                      weight: FontWeight.w700,
                      color: p.text,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Exercise guide for ${exercise.name}',
                  icon: Icon(
                    Icons.play_circle_outline,
                    color: p.textFaint,
                    size: 20,
                  ),
                  onPressed: onGuide,
                  constraints: const BoxConstraints.tightFor(
                    width: 44,
                    height: 44,
                  ),
                ),
                const SizedBox(width: 8),
                if (isDone) const SGChip('Done', tone: ChipTone.success),
                IconButton(
                  tooltip: 'Swap ${exercise.name}',
                  onPressed: onSwap,
                  icon: Icon(Icons.swap_horiz, size: 20, color: p.textDim),
                ),
              ],
            ),
          ),
          if (target != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                _formatTarget(target!),
                style: SGText.mono(10, color: p.textDim),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
            child: Semantics(
              liveRegion: true,
              label:
                  '$doneCount of $numSets sets completed for ${exercise.name}',
              child: Row(
                children: [
                  for (var i = 0; i < numSets; i++)
                    Expanded(
                      child: AnimatedContainer(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        curve: Curves.easeOut,
                        height: 4,
                        margin: const EdgeInsets.symmetric(horizontal: 1.5),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(2),
                          color: completed.containsKey(i)
                              ? p.success
                              : isCurrent && activeSet?.setIndex == i
                              ? group.color
                              : p.railBg,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          // Set rows
          ...List.generate(numSets, (i) {
            final entry = completed[i];
            final isActive = isCurrent && activeSet?.setIndex == i;

            final targetReps = (target != null && target!.reps.isNotEmpty)
                ? (i < target!.reps.length
                      ? target!.reps[i]
                      : target!.reps.last)
                : 10;
            final targetRir = (target != null && target!.rir.isNotEmpty)
                ? (i < target!.rir.length ? target!.rir[i] : target!.rir.last)
                : 2;

            final Widget row;
            if (isActive) {
              final recentSessionEntry = entries
                  .where((e) => e.done && e.setIndex < i)
                  .sortedBy<num>((e) => e.setIndex)
                  .lastOrNull;

              row = SetRowActive(
                key: ValueKey('active-${item.slot.id}-$i'),
                setIndex: i,
                setCount: numSets,
                exerciseId: exercise.id,
                sessionId: sessionId,
                targetReps: targetReps,
                targetRir: targetRir,
                suggestedWeight: ref
                    .watch(suggestedWeightProvider(exercise.id))
                    .value,
                initialEntry: entry,
                draft: drafts[(item.slot.id, i)],
                onDraft: (draft) => drafts[(item.slot.id, i)] = draft,
                recentSessionEntry: recentSessionEntry,
                group: group,
                onLogSet: (w, r, ri) => onLogSet(i, w, r, ri),
              );
            } else if (entry != null) {
              row = Row(
                children: [
                  Expanded(
                    child: SetRowDone(
                      setIndex: i,
                      entry: entry,
                      targetRir: targetRir,
                      groupColor: group.color,
                      onTap: () => onActivate(i),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Delete saved set ${i + 1}',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _confirmDelete(context, entry),
                  ),
                ],
              );
            } else {
              row = SetRowInactive(
                setIndex: i,
                targetReps: targetReps,
                targetRir: targetRir,
                onTap: () => onActivate(i),
              );
            }
            return SetRowTransition(
              key: ValueKey((item.slot.id, i)),
              animate: animateSelection,
              highlight: isActive
                  ? group.tint(Theme.of(context).brightness)
                  : null,
              child: row,
            );
          }),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: SGButton.soft(
              label: '+ Add set',
              fullWidth: true,
              onTap: onAddSet,
            ),
          ),
          if (extraSets > 0 && entriesMaxIdx < baseNumSets + extraSets - 1)
            TextButton(
              onPressed: onRemoveSet,
              child: const Text('Remove extra set'),
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, SetEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Delete saved set ${entry.setIndex + 1}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Delete set'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) onDeleteSet(entry.id);
  }

  String _formatTarget(WeekTarget t) {
    final reps = t.reps;
    if (reps.isEmpty) return 'TARGET · No reps';
    final rir = t.rir;
    if (rir.isEmpty) return 'TARGET · No RIR';

    final allSameReps = reps.every((r) => r == reps.first);
    final allSameRir = rir.every((r) => r == rir.first);

    if (allSameReps && allSameRir) {
      return 'TARGET · ${reps.length}×${reps.first} · RIR ${rir.first}';
    }

    String repStr;
    if (reps.length > 1) {
      final backoffs = reps.sublist(1);
      if (backoffs.every((r) => r == backoffs.first)) {
        repStr = '${reps.first} + ${backoffs.length}×${backoffs.first}';
      } else {
        repStr = reps.join('/');
      }
    } else {
      repStr = reps.first.toString();
    }

    final rirStr = allSameRir ? '${rir.first}' : rir.join('/');
    return 'TARGET · ${reps.length} SETS · REPS $repStr · RIR $rirStr';
  }
}
