import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../db/database.dart';
import '../db/queries.dart';
import '../models/history_import_data.dart';
import '../providers.dart';
import '../services/workout_layout.dart';
import '../theme/groups.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_motion.dart';
import '../theme/sg_toggle.dart';
import '../theme/tokens.dart';
import '../widgets/meso_edit_sheet.dart';
import '../widgets/meso_switcher.dart';
import '../widgets/day_program_editor.dart';
import '../widgets/exercise_picker.dart';
import '../widgets/timeline_cell.dart';
import '../widgets/progression_wizard_sheet.dart';
import '../widgets/volume_validation_sheet.dart';
import '../widgets/brand_mark.dart';
import '../widgets/welcome_view.dart';

enum _MesoViz { calendar, timeline }

enum _WeekAction { toggleDeload, setCurrent, delete }

class MesoScreen extends ConsumerStatefulWidget {
  const MesoScreen({super.key, required this.onOpenLog});

  final ValueChanged<DayKey?> onOpenLog;

  @override
  ConsumerState<MesoScreen> createState() => _MesoScreenState();
}

class _MesoScreenState extends ConsumerState<MesoScreen> {
  static const _screenInsets = EdgeInsets.symmetric(horizontal: 20);
  static const _minPlanHeight = 200.0;
  static const _actionsGapAbove = 8.0;

  _MesoViz _viz = _MesoViz.calendar;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final topPad = MediaQuery.of(context).padding.top;
    final bottomPad = MediaQuery.of(context).padding.bottom + 16;
    final mesoAsync = ref.watch(activeMesoProvider);

    return Scaffold(
      backgroundColor: p.bg,
      body: mesoAsync.when(
        loading: () => Center(child: const LoadingMark()),
        error: (e, _) =>
            Center(child: Text('Error: $e', style: SGText.body(14))),
        data: (meso) {
          if (meso == null) return _noMesoView(context, p);
          return _buildContent(context, p, meso, topPad, bottomPad);
        },
      ),
    );
  }

  Widget _noMesoView(BuildContext context, SGPalette p) {
    return NewAccountGate(
      otherwise: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('No active plan.', style: SGText.display(22, color: p.text)),
            const SizedBox(height: 12),
            SGButton.solid(
              label: 'New plan',
              color: p.accent,
              onTap: () => _showSwitcher(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    SGPalette p,
    Mesocycle meso,
    double topPad,
    double bottomPad,
  ) {
    final currentWeek = ref.watch(todayKeyProvider)?.weekIdx;
    final weekLabel = currentWeek == null
        ? '${meso.numWeeks} WEEKS'
        : 'WEEK ${currentWeek + 1} OF ${meso.numWeeks}';
    final wide = !isPhoneLayout(context);
    Widget pane([_MesoViz? fixedView]) =>
        _planPane(p, meso, topPad, bottomPad, weekLabel, fixedView, wide);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 800) return pane();
        return Column(
          children: [
            SizedBox(height: topPad + 12),
            _planHeader(p, meso, weekLabel, wide),
            const SizedBox(height: 16),
            Expanded(
              child: Row(
                children: [
                  Expanded(child: pane(_MesoViz.calendar)),
                  VerticalDivider(
                    width: 1,
                    color: p.borderStrong,
                    indent: 24,
                    endIndent: 24,
                  ),
                  Expanded(child: pane(_MesoViz.timeline)),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _planHeader(SGPalette p, Mesocycle meso, String weekLabel, bool wide) {
    return Padding(
      padding: _screenInsets,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'TRAINING PLAN  /  $weekLabel',
                  style: SGText.mono(12, color: p.textDim, ls: 0.8),
                ),
              ),
              if (wide)
                IconButton(
                  tooltip: 'Validate training volume',
                  icon: Icon(
                    Icons.fact_check_outlined,
                    size: 18,
                    color: p.textFaint,
                  ),
                  onPressed: () => _showVolumeCheck(context, meso),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          const SizedBox(height: 6),
          wide ? _planSwitcherTitle(p, meso) : _planName(p, meso),
          const SizedBox(height: 4),
          Text(
            'Started ${DateFormat('d MMM yyyy').format(meso.startDate)}',
            style: SGText.body(13, color: p.textDim),
          ),
        ],
      ),
    );
  }

  Widget _planName(SGPalette p, Mesocycle meso) =>
      Text(meso.name, style: SGText.display(31, color: p.text));

  Widget _planSwitcherTitle(SGPalette p, Mesocycle meso) {
    return InkWell(
      borderRadius: BorderRadius.circular(SGRadius.btn),
      onTap: () => _showSwitcher(context),
      child: Row(
        children: [
          Expanded(child: _planName(p, meso)),
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: p.chipBg,
              borderRadius: BorderRadius.circular(SGRadius.card),
            ),
            child: Icon(Icons.expand_more, size: 18, color: p.textDim),
          ),
        ],
      ),
    );
  }

  Widget _planPane(
    SGPalette p,
    Mesocycle meso,
    double topPad,
    double bottomPad,
    String weekLabel,
    _MesoViz? fixedView,
    bool wide,
  ) {
    final view = fixedView ?? _viz;
    Widget scrollView([Widget? trailing]) => SingleChildScrollView(
      primary: fixedView == null ? null : false,
      padding: EdgeInsets.only(bottom: bottomPad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (fixedView == null) ...[
            SizedBox(height: topPad + 12),
            _planHeader(p, meso, weekLabel, wide),
            const SizedBox(height: 16),
          ],
          Padding(
            padding: _screenInsets,
            child: fixedView != null
                ? Text(
                    view == _MesoViz.calendar ? 'Calendar' : 'Timeline',
                    style: SGText.display(22, color: p.text),
                  )
                : SGToggle(
                    first: (_MesoViz.calendar, 'Calendar'),
                    second: (_MesoViz.timeline, 'Timeline'),
                    selected: _viz,
                    onChanged: (v) => setState(() => _viz = v),
                  ),
          ),
          const SizedBox(height: 16),
          if (view == _MesoViz.calendar)
            _CalendarView(meso: meso, onOpenLog: widget.onOpenLog)
          else
            _TimelineView(meso: meso),
          ?trailing,
        ],
      ),
    );
    if (fixedView == _MesoViz.timeline) return scrollView();
    return LayoutBuilder(
      builder: (context, constraints) {
        final pinned =
            wide || _leavesRoomForPlan(context, constraints, bottomPad);
        final actions = Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            _actionsGapAbove,
            20,
            pinned ? bottomPad : 0,
          ),
          child: wide ? _todayButton() : _planActions(meso),
        );
        return Column(
          children: [
            Expanded(child: scrollView(pinned ? null : actions)),
            if (pinned) actions,
          ],
        );
      },
    );
  }

  bool _leavesRoomForPlan(
    BuildContext context,
    BoxConstraints pane,
    double bottomPad,
  ) {
    final actionsHeight = _PlanActions.heightFor(
      context,
      pane.maxWidth - _screenInsets.horizontal,
    );
    final planHeight =
        pane.maxHeight - actionsHeight - _actionsGapAbove - bottomPad;
    return planHeight >= MediaQuery.textScalerOf(context).scale(_minPlanHeight);
  }

  Widget _todayButton() => SGButton.solid(
    label: "Today's session",
    fullWidth: true,
    onTap: () => widget.onOpenLog(null),
  );

  Widget _planActions(Mesocycle meso) => _PlanActions(
    onPlans: () => _showSwitcher(context),
    onCheckVolume: () => _showVolumeCheck(context, meso),
    onToday: () => widget.onOpenLog(null),
  );

  void _showVolumeCheck(BuildContext context, Mesocycle meso) {
    showSGSheet(context, child: VolumeValidationSheet(meso: meso));
  }

  void _showSwitcher(BuildContext context) {
    showSGSheet(
      context,
      isScrollControlled: true,
      maxHeightFraction: 0.75,
      child: const MesoSwitcher(),
    );
  }
}

enum _ActionArrangement { oneRow, todayBelow, stacked }

class _PlanActions extends StatelessWidget {
  const _PlanActions({
    required this.onPlans,
    required this.onCheckVolume,
    required this.onToday,
  });

  static const _plansLabel = 'Plans';
  static const _volumeLabel = 'Check volume';
  static const _todayLabel = "Today's session";
  static const _buttonPadding = EdgeInsets.symmetric(
    horizontal: 8,
    vertical: 13,
  );

  final VoidCallback onPlans;
  final VoidCallback onCheckVolume;
  final VoidCallback onToday;

  @override
  Widget build(BuildContext context) {
    final gap = _gap(context);
    return LayoutBuilder(
      builder: (context, constraints) =>
          switch (_arrangement(context, constraints.maxWidth)) {
            _ActionArrangement.oneRow => _oneRow(gap),
            _ActionArrangement.todayBelow => _todayBelow(gap),
            _ActionArrangement.stacked => _stacked(gap),
          },
    );
  }

  static double heightFor(BuildContext context, double width) {
    final gap = _gap(context);
    double height(String label, double buttonWidth) =>
        _buttonSize(context, label, buttonWidth).height;
    final plansWidth = _buttonSize(context, _plansLabel).width;
    return switch (_arrangement(context, width)) {
      _ActionArrangement.oneRow => height(_todayLabel, double.infinity),
      _ActionArrangement.todayBelow =>
        max(
              height(_plansLabel, plansWidth),
              height(_volumeLabel, width - plansWidth - gap),
            ) +
            gap +
            height(_todayLabel, width),
      _ActionArrangement.stacked =>
        height(_plansLabel, width) +
            height(_volumeLabel, width) +
            height(_todayLabel, width) +
            2 * gap,
    };
  }

  static double _gap(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(16) / 2;

  static _ActionArrangement _arrangement(BuildContext context, double width) {
    final gap = _gap(context);
    double natural(String label) => _buttonSize(context, label).width;
    final oneRow = [
      _plansLabel,
      _volumeLabel,
      _todayLabel,
    ].fold(2 * gap, (total, label) => total + natural(label));
    if (oneRow <= width) return _ActionArrangement.oneRow;
    final longestVolumeWord = _volumeLabel.split(' ').map(natural).reduce(max);
    return natural(_plansLabel) + gap + longestVolumeWord <= width
        ? _ActionArrangement.todayBelow
        : _ActionArrangement.stacked;
  }

  static Size _buttonSize(
    BuildContext context,
    String label, [
    double width = double.infinity,
  ]) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: DefaultTextStyle.of(
          context,
        ).style.merge(SGText.body(15, weight: FontWeight.w700)),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: max(0, width - _buttonPadding.horizontal));
    final size = Size(
      painter.width.ceilToDouble() + _buttonPadding.horizontal,
      painter.height + _buttonPadding.vertical,
    );
    painter.dispose();
    return size;
  }

  Widget _oneRow(double gap) => Row(
    spacing: gap,
    children: [
      _soft(_plansLabel, onPlans),
      _soft(_volumeLabel, onCheckVolume),
      Expanded(child: _today()),
    ],
  );

  Widget _todayBelow(double gap) => Column(
    mainAxisSize: MainAxisSize.min,
    spacing: gap,
    children: [
      IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: gap,
          children: [
            _soft(_plansLabel, onPlans),
            Expanded(child: _soft(_volumeLabel, onCheckVolume)),
          ],
        ),
      ),
      _today(),
    ],
  );

  Widget _stacked(double gap) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: gap,
    children: [
      _soft(_plansLabel, onPlans, fullWidth: true),
      _soft(_volumeLabel, onCheckVolume, fullWidth: true),
      _today(),
    ],
  );

  Widget _soft(String label, VoidCallback onTap, {bool fullWidth = false}) =>
      SGButton.soft(
        label: label,
        onTap: onTap,
        padding: _buttonPadding,
        fullWidth: fullWidth,
      );

  Widget _today() => SGButton.solid(
    label: _todayLabel,
    fullWidth: true,
    padding: _buttonPadding,
    onTap: onToday,
  );
}

class _CalendarView extends ConsumerStatefulWidget {
  final Mesocycle meso;

  final ValueChanged<DayKey> onOpenLog;

  const _CalendarView({required this.meso, required this.onOpenLog});

  @override
  ConsumerState<_CalendarView> createState() => _CalendarViewState();
}

class _CalendarViewState extends ConsumerState<_CalendarView> {
  static const _weekLabelWidth = 32.0;
  static const _minCellExtent = 44.0;
  static const _minLabelledGridInset = 6.0;
  static const _weekCellsWidth = 7 * _minCellExtent;
  static const _dayLabels = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
  static const _dayNames = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  static const _dayIndices = [0, 1, 2, 3, 4, 5, 6];

  final Set<int> _locallyDeletedWeeks = {};
  int _mesoNumWeeks = 0;

  @override
  void initState() {
    super.initState();
    _mesoNumWeeks = widget.meso.numWeeks;
  }

  @override
  void didUpdateWidget(_CalendarView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.meso.id != widget.meso.id ||
        oldWidget.meso.numWeeks != widget.meso.numWeeks) {
      _locallyDeletedWeeks.clear();
      _mesoNumWeeks = widget.meso.numWeeks;
    }
  }

  Future<void> _addWeek() async {
    final db = ref.read(dbProvider);
    await db.setMesoNumWeeks(widget.meso.id, widget.meso.numWeeks + 1);
    ref.invalidate(activeMesoProvider);
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final todayKey = ref.watch(todayKeyProvider);
    final completed = ref
        .watch(completedExercisesProvider(widget.meso.id))
        .value;
    final calendarGroupsAsync = ref.watch(
      calendarDayGroupsProvider((widget.meso.id, _mesoNumWeeks)),
    );
    final calendarGroups =
        calendarGroupsAsync.value ?? const <(int, int), MuscleGroup>{};

    final todayDayIdx = todayKey?.dayIdx;

    Widget grid(BuildContext context, BoxConstraints bounds) {
      final spare = bounds.maxWidth - _weekCellsWidth;
      final labelBeside = spare >= _weekLabelWidth + 2 * _minLabelledGridInset;
      final labelWidth = labelBeside ? _weekLabelWidth : 0.0;
      final inset = min(
        _MesoScreenState._screenInsets.left,
        max(0.0, (spare - labelWidth) / 2),
      );

      return Padding(
        padding: EdgeInsets.symmetric(horizontal: inset),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox(width: labelWidth),
                ..._dayLabels.map(
                  (l) => Expanded(
                    child: Center(
                      child: Text(l, style: SGText.mono(12, color: p.textDim)),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ...List.generate(_mesoNumWeeks, (weekIdx) {
              if (_locallyDeletedWeeks.contains(weekIdx)) {
                return const SizedBox.shrink();
              }

              final isDeload = ref.watch(
                isDeloadWeekProvider(WeekKey(widget.meso.id, weekIdx)),
              );
              final isCurrentWeek = todayKey?.weekIdx == weekIdx;
              final highlight = isCurrentWeek
                  ? p.accent.withValues(alpha: 0.1)
                  : Colors.transparent;
              final weekBackground = Color.alphaBlend(highlight, p.bg);

              final mesoId = widget.meso.id;
              final numWeeks = widget.meso.numWeeks;
              void openWeek() =>
                  _showWeekActions(this.context, ref, widget.meso, weekIdx);

              return Dismissible(
                key: ValueKey('week-$mesoId-$weekIdx-$numWeeks'),
                direction: isHistoryBlock(mesoId)
                    ? DismissDirection.none
                    : DismissDirection.endToStart,
                confirmDismiss: (_) async {
                  if (numWeeks <= 1 || _locallyDeletedWeeks.isNotEmpty) {
                    return false;
                  }
                  final confirmed = await _confirmDeleteWeek(context, weekIdx);
                  return confirmed &&
                      mounted &&
                      widget.meso.id == mesoId &&
                      widget.meso.numWeeks == numWeeks &&
                      _locallyDeletedWeeks.isEmpty;
                },
                onDismissed: (_) async {
                  setState(() => _locallyDeletedWeeks.add(weekIdx));
                  try {
                    await ref.read(dbProvider).deleteWeek(mesoId, weekIdx);
                  } catch (error) {
                    if (mounted && widget.meso.id == mesoId) {
                      setState(() => _locallyDeletedWeeks.remove(weekIdx));
                      _showDeleteWeekError(this.context, error);
                    }
                  }
                },
                background: Container(
                  color: p.warn,
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 20),
                  margin: const EdgeInsets.only(bottom: 4),
                  child: Icon(Icons.delete_outline, color: p.text),
                ),
                child: Container(
                  decoration: isCurrentWeek
                      ? BoxDecoration(
                          color: highlight,
                          borderRadius: BorderRadius.circular(SGRadius.card),
                        )
                      : null,
                  child: Flex(
                    direction: labelBeside ? Axis.horizontal : Axis.vertical,
                    crossAxisAlignment: labelBeside
                        ? CrossAxisAlignment.center
                        : CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Semantics(
                        button: true,
                        label: _weekOptionsLabel(weekIdx, isDeload),
                        onTap: openWeek,
                        excludeSemantics: true,
                        child: InkWell(
                          onTap: openWeek,
                          child: SizedBox(
                            width: labelBeside ? _weekLabelWidth : null,
                            height: _minCellExtent,
                            child: Center(
                              child: Text(
                                'W${weekIdx + 1}${isDeload ? ' D' : ''}',
                                style: SGText.mono(
                                  10,
                                  weight: isCurrentWeek
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                  color: isDeload
                                      ? p.warn
                                      : (isCurrentWeek ? p.text : p.textDim),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Flexible(
                        flex: labelBeside ? 1 : 0,
                        fit: FlexFit.tight,
                        child: Row(
                          children: [
                            ..._dayIndices.map((dayIdx) {
                              final group =
                                  calendarGroups[(weekIdx, dayIdx)] ??
                                  MuscleGroup.rest;
                              final isRest = group == MuscleGroup.rest;
                              final isToday =
                                  isCurrentWeek && dayIdx == todayDayIdx;

                              final done = completed?.containsKey((
                                weekIdx,
                                dayIdx,
                              ));
                              final logged = done ?? false;
                              Color dayColor(double strength) => isRest
                                  ? p.surface
                                  : Color.alphaBlend(
                                      group.color.withValues(alpha: strength),
                                      weekBackground,
                                    );
                              final pending = dayColor(0.36);
                              final complete = dayColor(1);
                              final markerColor = contrastForeground(
                                logged ? complete : pending,
                              );

                              return Expanded(
                                child: Semantics(
                                  button: true,
                                  label:
                                      'Week ${weekIdx + 1}, ${_dayNames[dayIdx]}, '
                                      '${logged ? 'sets logged' : group.label}'
                                      '${isDeload ? ', deload' : ''}',
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => widget.onOpenLog(
                                      DayKey(widget.meso.id, weekIdx, dayIdx),
                                    ),
                                    child: SizedBox(
                                      height: 44,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 3,
                                          vertical: 2.5,
                                        ),
                                        child: SGDoneFill(
                                          key: ValueKey(widget.meso.id),
                                          done: done,
                                          pending: pending,
                                          complete: complete,
                                          border: isToday
                                              ? Border.all(
                                                  color: p.text,
                                                  width: 2,
                                                )
                                              : null,
                                          child: Stack(
                                            children: [
                                              if (isDeload &&
                                                  !isRest &&
                                                  !logged)
                                                Center(
                                                  child: Text(
                                                    'D',
                                                    style: SGText.mono(
                                                      12,
                                                      weight: FontWeight.w800,
                                                      color: markerColor,
                                                    ),
                                                  ),
                                                ),
                                              Center(
                                                child: SGDoneMark(
                                                  done: done,
                                                  size: 16,
                                                  color: markerColor,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        RepaintBoundary(child: LayoutBuilder(builder: grid)),
        if (!isHistoryBlock(widget.meso.id))
          Padding(
            padding: _MesoScreenState._screenInsets,
            child: SGButton.ghost(
              label: '+ Add week',
              color: p.textDim,
              fullWidth: true,
              onTap: _addWeek,
            ),
          ),
        Padding(
          padding: _MesoScreenState._screenInsets,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  Text(
                    '✓  Sets logged',
                    style: SGText.body(12, color: p.textDim),
                  ),
                  Text('D  Deload', style: SGText.body(12, color: p.textDim)),
                  Text(
                    isHistoryBlock(widget.meso.id)
                        ? 'Tap a week number to mark a deload'
                        : 'Tap a week number for deload, current week or delete',
                    style: SGText.body(11, color: p.textDim),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Consumer(
                builder: (context, ref, _) {
                  final usedSplits = <(String, Color)>{};
                  for (final entry in calendarGroups.entries) {
                    final (week, day) = entry.key;
                    final group = entry.value;
                    if (_locallyDeletedWeeks.contains(week) ||
                        group == MuscleGroup.rest) {
                      continue;
                    }
                    final settings = ref.watch(
                      programDayProvider(ProgramDayKey(widget.meso.id, day)),
                    );
                    usedSplits.add((
                      settings.value?.label ?? group.label,
                      group.color,
                    ));
                  }
                  if (usedSplits.isEmpty) return const SizedBox.shrink();
                  final sortedSplits = usedSplits.toList()
                    ..sort((a, b) => a.$1.compareTo(b.$1));

                  return Wrap(
                    spacing: 12,
                    runSpacing: 6,
                    children: [
                      for (final (label, color) in sortedSplits)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: color,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              label,
                              style: SGText.mono(10, color: p.textDim),
                            ),
                          ],
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

String _weekOptionsLabel(int weekIdx, bool isDeload) =>
    'Week ${weekIdx + 1} options${isDeload ? ', deload' : ''}';

Future<bool> _confirmDeleteWeek(BuildContext context, int weekIdx) async {
  final confirmed = await showSGConfirmation(
    context,
    title: 'Delete week ${weekIdx + 1}?',
    message:
        'This removes the week from this plan, including its planned targets and logged session data.',
    confirmLabel: 'Delete week',
  );
  return confirmed == true;
}

void _showDeleteWeekError(BuildContext context, Object error) {
  ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text('Could not delete week: $error')));
}

Future<void> _showWeekActions(
  BuildContext context,
  WidgetRef ref,
  Mesocycle meso,
  int weekIdx,
) async {
  final db = ref.read(dbProvider);
  final container = ProviderScope.containerOf(context);
  final action = await showSGSheet<_WeekAction>(
    context,
    child: _WeekActionsSheet(
      weekIdx: weekIdx,
      isDeload: ref.read(isDeloadWeekProvider(WeekKey(meso.id, weekIdx))),
      canSetCurrent:
          !isHistoryBlock(meso.id) &&
          ref.read(todayKeyProvider)?.weekIdx != weekIdx,
      canDelete: !isHistoryBlock(meso.id) && meso.numWeeks > 1,
    ),
  );
  switch (action) {
    case null:
      return;
    case _WeekAction.toggleDeload:
      await db.toggleDeloadWeek(meso.id, weekIdx);
    case _WeekAction.setCurrent:
      await db.setMesoCurrentWeek(meso.id, weekIdx);
      container.invalidate(activeMesoProvider);
      container.invalidate(todayKeyProvider);
    case _WeekAction.delete:
      if (!context.mounted || !await _confirmDeleteWeek(context, weekIdx)) {
        return;
      }
      final current = container.read(activeMesoProvider).value;
      if (current?.id != meso.id || current?.numWeeks != meso.numWeeks) return;
      try {
        await db.deleteWeek(meso.id, weekIdx);
      } catch (error) {
        if (context.mounted) _showDeleteWeekError(context, error);
      }
  }
}

class _WeekActionsSheet extends StatelessWidget {
  const _WeekActionsSheet({
    required this.weekIdx,
    required this.isDeload,
    required this.canSetCurrent,
    required this.canDelete,
  });

  final int weekIdx;
  final bool isDeload;
  final bool canSetCurrent;
  final bool canDelete;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    Widget action(
      _WeekAction value,
      IconData icon,
      String label, {
      Color? color,
    }) => ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: color ?? p.text, size: 20),
      title: Text(label, style: SGText.body(15, color: color ?? p.text)),
      onTap: () => Navigator.pop(context, value),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Week ${weekIdx + 1}', style: SGText.display(18, color: p.text)),
        const SizedBox(height: 8),
        action(
          _WeekAction.toggleDeload,
          Icons.battery_charging_full,
          isDeload ? 'Unmark as deload' : 'Mark as deload',
        ),
        if (canSetCurrent)
          action(
            _WeekAction.setCurrent,
            Icons.calendar_today,
            'Set as current week',
          ),
        if (canDelete)
          action(
            _WeekAction.delete,
            Icons.delete_outline,
            'Delete week',
            color: p.warn,
          ),
      ],
    );
  }
}

class _SidewaysScroll extends StatefulWidget {
  const _SidewaysScroll({required this.builder});

  final WidgetBuilder builder;

  @override
  State<_SidewaysScroll> createState() => _SidewaysScrollState();
}

class _SidewaysScrollState extends State<_SidewaysScroll> {
  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        setState(() {});
        return false;
      },
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: _MesoScreenState._screenInsets,
        child: Builder(builder: widget.builder),
      ),
    );
  }
}

class _PinnedToViewport extends StatelessWidget {
  const _PinnedToViewport({required this.width, required this.child});

  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final position = Scrollable.of(context, axis: Axis.horizontal).position;
    return ListenableBuilder(
      listenable: position,
      child: SizedBox(width: width, child: child),
      builder: (context, child) => Transform.translate(
        offset: Offset(position.hasPixels ? position.pixels : 0, 0),
        child: child,
      ),
    );
  }
}

class _TimelineView extends ConsumerWidget {
  final Mesocycle meso;

  const _TimelineView({required this.meso});

  static const _trainingDays = [0, 1, 2, 3, 4, 5, 6];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = pal(context);
    final currentWeek = ref.watch(todayKeyProvider)?.weekIdx;
    final completed =
        ref.watch(completedExercisesProvider(meso.id)).value ?? const {};

    final allTargets = <int, Map<String, WeekTarget>>{};
    for (var w = 0; w < meso.numWeeks; w++) {
      final t = ref.watch(weekTargetsProvider(WeekKey(meso.id, w)));
      allTargets[w] = t.value ?? {};
    }

    Widget weeks(BuildContext context, double viewportWidth) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            ...List.generate(meso.numWeeks, (w) {
              final isDeload = ref.watch(
                isDeloadWeekProvider(WeekKey(meso.id, w)),
              );
              void openWeek() => _showWeekActions(context, ref, meso, w);
              return Semantics(
                button: true,
                label: _weekOptionsLabel(w, isDeload),
                onTap: openWeek,
                excludeSemantics: true,
                child: InkWell(
                  onTap: openWeek,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 44),
                    width: timelineCellWidth(context),
                    margin: const EdgeInsets.symmetric(
                      horizontal: kTimelineCellMargin,
                    ),
                    alignment: Alignment.center,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            isDeload ? 'W${w + 1} D' : 'W${w + 1}',
                            style: SGText.mono(
                              11,
                              color: isDeload
                                  ? p.warn
                                  : w == currentWeek
                                  ? p.text
                                  : p.textDim,
                            ),
                          ),
                          Icon(
                            Icons.arrow_drop_down,
                            size: 16,
                            color: p.textDim,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
          ],
        ),
        const SizedBox(height: 8),
        ..._trainingDays.map((dayIdx) {
          final groupAsync = ref.watch(
            dayGroupProvider(DayKey(meso.id, 0, dayIdx)),
          );
          final group = groupAsync.value ?? MuscleGroup.rest;
          final itemsAsync = ref.watch(
            programDayExercisesProvider(ProgramDayKey(meso.id, dayIdx)),
          );
          final daySettingsAsync = ref.watch(
            programDayProvider(ProgramDayKey(meso.id, dayIdx)),
          );
          final customLabel = daySettingsAsync.value?.label;

          return Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _PinnedToViewport(
                  width: viewportWidth,
                  child: _DayHeader(
                    meso: meso,
                    dayIdx: dayIdx,
                    title:
                        _dayName(dayIdx, full: true) +
                        (customLabel == null ? '' : ' · $customLabel'),
                    color: group.color,
                    onSwap: () =>
                        _showSwapPicker(context, ref, meso.id, dayIdx),
                  ),
                ),
                const SizedBox(height: 2),
                itemsAsync.when(
                  data: (items) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: items.map((item) {
                      final exerciseGroup = MuscleGroupX.fromString(item.group);
                      return _TimelineRow(
                        item: item,
                        mesoId: meso.id,
                        group: exerciseGroup,
                        numWeeks: meso.numWeeks,
                        allTargets: allTargets,
                        loggedWeeks: {
                          for (var w = 0; w < meso.numWeeks; w++)
                            if (completed[(w, dayIdx)] case final done?
                                when done.contains(item.slot.id) ||
                                    done.contains(item.exercise.id))
                              w,
                        },
                        palette: p,
                        currentWeek: currentWeek,
                        onNameTap: () => _showExerciseActions(
                          context,
                          ref,
                          exerciseGroup,
                          item,
                          dayIdx,
                          allTargets[0],
                        ),
                        onCellTap: (weekIdx, target) => _editCell(
                          context,
                          ref,
                          weekIdx: weekIdx,
                          item: item,
                          group: exerciseGroup,
                          target: target,
                        ),
                      );
                    }).toList(),
                  ),
                  loading: () => Text(
                    'Loading...',
                    style: SGText.body(12, color: p.textFaint),
                  ),
                  error: (err, _) => Text(
                    'Error: $err',
                    style: SGText.body(12, color: p.warn),
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) => _SidewaysScroll(
        builder: (context) => weeks(
          context,
          constraints.maxWidth - _MesoScreenState._screenInsets.horizontal,
        ),
      ),
    );
  }

  String _dayName(int dayIdx, {bool full = false}) {
    const shortDays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const fullDays = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    return full ? fullDays[dayIdx] : shortDays[dayIdx];
  }

  Future<void> _handleSwap(
    WidgetRef ref,
    String mesoId,
    int dayA,
    int dayB,
  ) async {
    final db = ref.read(dbProvider);
    await db.swapDays(mesoId, dayA, dayB);
    ref.invalidate(programDayExercisesProvider);
    ref.invalidate(dayPlanProvider);
    ref.invalidate(dayGroupProvider);
    ref.invalidate(programDayProvider);
    ref.invalidate(mesoSessionLogsProvider(mesoId));
  }

  Future<void> _showSwapPicker(
    BuildContext context,
    WidgetRef ref,
    String mesoId,
    int sourceIdx,
  ) async {
    final p = pal(context);
    final targetIdx = await showSGSheet<int>(
      context,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Swap with', style: SGText.display(18, color: p.text)),
          const SizedBox(height: 16),
          ...List.generate(7, (i) {
            if (i == sourceIdx) return const SizedBox.shrink();
            return Consumer(
              builder: (context, ref, _) {
                final daySettingsAsync = ref.watch(
                  programDayProvider(ProgramDayKey(mesoId, i)),
                );
                final label = daySettingsAsync.value?.label;
                final hasLabel = label != null && label.isNotEmpty;

                return ListTile(
                  title: RichText(
                    text: TextSpan(
                      style: SGText.body(16, color: p.text),
                      children: [
                        TextSpan(text: _dayName(i, full: true)),
                        if (hasLabel) ...[
                          const TextSpan(text: ' → '),
                          TextSpan(
                            text: label,
                            style: SGText.mono(14, color: p.textDim),
                          ),
                        ],
                      ],
                    ),
                  ),
                  onTap: () => Navigator.pop(context, i),
                );
              },
            );
          }),
          const SizedBox(height: 12),
          SGButton.ghost(
            label: 'Cancel',
            color: p.textDim,
            fullWidth: true,
            onTap: () => Navigator.pop(context),
          ),
        ],
      ),
    );

    if (targetIdx != null) {
      await _handleSwap(ref, mesoId, sourceIdx, targetIdx);
    }
  }

  void _showExerciseActions(
    BuildContext context,
    WidgetRef ref,
    MuscleGroup group,
    ExerciseSlotWithExercise item,
    int dayIdx,
    Map<String, WeekTarget>? week0Targets,
  ) {
    final p = pal(context);
    showSGSheet(
      context,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              SGGroupDot(group, size: 8),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  item.name,
                  style: SGText.display(18, color: p.text),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.trending_up, color: p.text, size: 20),
            title: Text(
              'Set progression arc',
              style: SGText.body(15, color: p.text),
            ),
            subtitle: Text(
              'Define per-set reps & weekly change',
              style: SGText.body(12, color: p.textDim),
            ),
            onTap: () {
              Navigator.pop(context);
              showExerciseProgressionWizard(
                context,
                mesoId: meso.id,
                numWeeks: meso.numWeeks,
                slotId: item.slot.id,
                exerciseName: item.name,
                group: group,
                initialTarget: week0Targets?[item.slot.id],
                deloadWeeks: meso.deloadWeeks
                    .split(',')
                    .where((s) => s.isNotEmpty)
                    .map(int.parse)
                    .toSet(),
              );
            },
          ),
          const Divider(height: 1),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.swap_horiz, color: p.text, size: 20),
            title: Text('Swap exercise', style: SGText.body(15, color: p.text)),
            subtitle: Text(
              'Replace with a different exercise',
              style: SGText.body(12, color: p.textDim),
            ),
            onTap: () {
              Navigator.pop(context);
              _programSwap(context, ref, group, item, dayIdx);
            },
          ),
        ],
      ),
    );
  }

  void _programSwap(
    BuildContext context,
    WidgetRef ref,
    MuscleGroup group,
    ExerciseSlotWithExercise item,
    int dayIdx,
  ) {
    showExercisePickerSheet(
      context,
      ExercisePicker(
        defaultGroup: group,
        excludeIds: const {},
        onSelected: (newEx) async {
          final db = ref.read(dbProvider);
          final key = ProgramDayKey(meso.id, dayIdx);

          final newSlot = await db.createExerciseSlot(meso.id, newEx.id);

          final oldTarget = await db.getWeekTarget(meso.id, 0, item.slot.id);
          if (oldTarget != null) {
            await db.applyWeekTargetForward(
              mesoId: meso.id,
              fromWeekIdx: 0,
              numWeeks: meso.numWeeks,
              slotId: newSlot.id,
              reps: oldTarget.reps,
              rir: oldTarget.rir,
            );
          }

          final current = await ref.read(
            programDayExercisesProvider(key).future,
          );
          final slotIds = current
              .map((e) => e.slot.id == item.slot.id ? newSlot.id : e.slot.id)
              .toList();

          await db.setWeekForwardOverride(
            meso.id,
            0,
            meso.numWeeks,
            dayIdx,
            slotIds,
          );
          await db.setDayOverride(meso.id, -1, dayIdx, slotIds);

          ref.invalidate(programDayExercisesProvider(key));
          for (int w = 0; w < meso.numWeeks; w++) {
            ref.invalidate(dayPlanProvider(DayKey(meso.id, w, dayIdx)));
            ref.invalidate(weekTargetsProvider(WeekKey(meso.id, w)));
          }
          if (!context.mounted) return;
          Navigator.pop(context);
        },
      ),
    );
  }

  void _editCell(
    BuildContext context,
    WidgetRef ref, {
    required int weekIdx,
    required ExerciseSlotWithExercise item,
    required MuscleGroup group,
    required WeekTarget? target,
  }) {
    showSGSheet(
      context,
      isScrollControlled: true,
      maxHeightFraction: 0.9,
      child: MesoEditSheet(
        mesoId: meso.id,
        weekIdx: weekIdx,
        numWeeks: meso.numWeeks,
        slotId: item.slot.id,
        exerciseName: item.name,
        group: group,
        initialTarget: target,
      ),
    );
  }
}

class _TimelineRow extends StatelessWidget {
  final ExerciseSlotWithExercise item;
  final String mesoId;
  final MuscleGroup group;
  final int numWeeks;
  final Map<int, Map<String, WeekTarget>> allTargets;
  final Set<int> loggedWeeks;
  final SGPalette palette;
  final int? currentWeek;
  final VoidCallback onNameTap;
  final void Function(int weekIdx, WeekTarget? target) onCellTap;

  const _TimelineRow({
    required this.item,
    required this.mesoId,
    required this.group,
    required this.numWeeks,
    required this.allTargets,
    required this.loggedWeeks,
    required this.palette,
    required this.currentWeek,
    required this.onNameTap,
    required this.onCellTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: onNameTap,
            borderRadius: BorderRadius.circular(SGRadius.card),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 260),
                child: Text(
                  item.name,
                  style: SGText.body(
                    15,
                    weight: FontWeight.w600,
                    color: palette.text,
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: List.generate(numWeeks, (w) {
              final target = allTargets[w]?[item.slot.id];
              return Consumer(
                builder: (context, ref, _) {
                  final isDeload = ref.watch(
                    isDeloadWeekProvider(WeekKey(mesoId, w)),
                  );
                  final isCurrent = w == currentWeek;
                  final logged = loggedWeeks.contains(w);
                  return TimelineCell(
                    label:
                        '${item.name}, week ${w + 1}'
                        '${logged ? ', sets logged' : ''}'
                        '${isDeload ? ', deload' : ''}',
                    logged: logged,
                    reps: target?.reps,
                    rir: target?.rir,
                    bgColor: isCurrent ? group.color : palette.surface,
                    borderColor: isDeload ? palette.warn : palette.border,
                    borderWidth: isDeload ? 1 : 0.5,
                    palette: palette,
                    onTap: () => onCellTap(w, target),
                  );
                },
              );
            }),
          ),
        ],
      ),
    );
  }
}

class _DayHeader extends StatelessWidget {
  const _DayHeader({
    required this.meso,
    required this.dayIdx,
    required this.title,
    required this.color,
    required this.onSwap,
  });

  final Mesocycle meso;
  final int dayIdx;
  final String title;
  final Color color;
  final VoidCallback onSwap;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Row(
      children: [
        Container(
          width: 4,
          height: 16,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(title, style: SGText.display(14, color: p.text)),
        ),
        TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size.square(44),
            foregroundColor: p.textDim,
          ),
          onPressed: () => showSGSheet(
            context,
            isScrollControlled: true,
            maxHeightFraction: 0.9,
            child: DayProgramEditor(meso: meso, dayIdx: dayIdx),
          ),
          child: Text(
            'Edit',
            semanticsLabel: 'Edit day plan',
            style: SGText.body(13, weight: FontWeight.w700, color: p.textDim),
          ),
        ),
        if (!isHistoryBlock(meso.id))
          _DayActionMenu(meso: meso, dayIdx: dayIdx, onSwap: onSwap),
      ],
    );
  }
}

class _DayActionMenu extends ConsumerWidget {
  final Mesocycle meso;
  final int dayIdx;
  final VoidCallback onSwap;

  const _DayActionMenu({
    required this.meso,
    required this.dayIdx,
    required this.onSwap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = pal(context);
    return PopupMenuButton<String>(
      tooltip: 'Day options',
      icon: Icon(Icons.more_vert, size: 18, color: p.textDim),
      onSelected: (val) => _handleAction(context, ref, val),
      color: p.surface,
      elevation: 8,
      shadowColor: Colors.black.withValues(alpha: 0.2),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SGRadius.btn),
        side: BorderSide(color: p.borderStrong, width: 0.5),
      ),
      offset: const Offset(0, 36),
      itemBuilder: (ctx) => [
        PopupMenuItem(
          value: 'swap',
          child: Text('Swap day', style: SGText.body(14, color: p.text)),
        ),
        PopupMenuItem(
          value: 'dup',
          child: Text('Duplicate to…', style: SGText.body(14, color: p.text)),
        ),
        PopupMenuItem(
          value: 'clear',
          child: Text('Clear day', style: SGText.body(14, color: p.accent)),
        ),
      ],
    );
  }

  Future<void> _handleAction(
    BuildContext context,
    WidgetRef ref,
    String action,
  ) async {
    final db = ref.read(dbProvider);

    if (action == 'swap') {
      onSwap();
      return;
    }
    if (action == 'up' || action == 'down') {
      final other = action == 'up' ? dayIdx - 1 : dayIdx + 1;
      await db.swapDays(meso.id, dayIdx, other);
    } else if (action == 'dup') {
      final targetIdx = await _showTargetPicker(context, ref);
      if (targetIdx != null) {
        await db.duplicateDay(meso.id, dayIdx, targetIdx);
      }
    } else if (action == 'clear') {
      final confirm = await showSGConfirmation(
        context,
        title: 'Clear day?',
        message:
            'Exercises and targets for this day will be removed across all weeks.',
        confirmLabel: 'Clear',
      );
      if (confirm == true) {
        await db.clearDay(meso.id, dayIdx);
      }
    }

    ref.invalidate(programDayExercisesProvider);
    ref.invalidate(dayPlanProvider);
    ref.invalidate(dayGroupProvider);
    ref.invalidate(programDayProvider);
    ref.invalidate(mesoSessionLogsProvider(meso.id));
  }

  Future<int?> _showTargetPicker(BuildContext context, WidgetRef ref) async {
    final p = pal(context);

    final restDays = <int>[];
    for (int i = 0; i < 7; i++) {
      if (i == dayIdx) continue;
      final items = await ref.read(
        programDayExercisesProvider(ProgramDayKey(meso.id, i)).future,
      );
      if (items.isEmpty) restDays.add(i);
    }

    if (restDays.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No rest days available to duplicate into.'),
          ),
        );
      }
      return null;
    }

    if (!context.mounted) return null;

    return showSGSheet<int>(
      context,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Select rest day', style: SGText.display(18, color: p.text)),
          const SizedBox(height: 16),
          ...restDays.map(
            (idx) => Consumer(
              builder: (context, ref, _) {
                final daySettingsAsync = ref.watch(
                  programDayProvider(ProgramDayKey(meso.id, idx)),
                );
                final label = daySettingsAsync.value?.label;
                final hasLabel = label != null && label.isNotEmpty;

                return ListTile(
                  title: RichText(
                    text: TextSpan(
                      style: SGText.body(16, color: p.text),
                      children: [
                        TextSpan(text: _dayName(idx)),
                        if (hasLabel) ...[
                          const TextSpan(text: ' → '),
                          TextSpan(
                            text: label,
                            style: SGText.mono(14, color: p.textDim),
                          ),
                        ],
                      ],
                    ),
                  ),
                  onTap: () => Navigator.pop(context, idx),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          SGButton.ghost(
            label: 'Cancel',
            color: p.textDim,
            fullWidth: true,
            onTap: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }

  String _dayName(int dayIdx) {
    const days = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    return days[dayIdx];
  }
}
