import 'dart:math' show max, min;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../providers.dart';
import '../theme/groups.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_motion.dart';
import '../theme/tokens.dart';

bool isDeloadWeek(Mesocycle meso, int weekIdx) =>
    meso.deloadWeeks.split(',').contains('$weekIdx');

Future<void> showDayPicker(
  BuildContext context, {
  required Mesocycle meso,
  required DayKey day,
  required ValueChanged<DayKey> onChoose,
  VoidCallback? onToday,
  String? title,
}) => showSGSheet<void>(
  context,
  horizontalPadding: _stripInset(MediaQuery.sizeOf(context).width, 20),
  child: Builder(
    builder: (context) {
      void close(VoidCallback then) {
        Navigator.pop(context);
        then();
      }

      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null) _PickerTitle(title),
          DayPickerStrip(
            meso: meso,
            effective: day,
            onDaySelected: (week, weekday) =>
                close(() => onChoose(DayKey(meso.id, week, weekday))),
          ),
          if (onToday != null)
            title == null
                ? SGButton.ghost(label: 'Today', onTap: () => close(onToday))
                : SGButton.soft(
                    label: 'Today',
                    fullWidth: true,
                    onTap: () => close(onToday),
                  ),
        ],
      );
    },
  ),
);

class _PickerTitle extends StatelessWidget {
  const _PickerTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(start: 16, end: 4, bottom: 8),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: SGText.display(20, color: pal(context).text),
          ),
        ),
        const CloseButton(),
      ],
    ),
  );
}

const _minDayChipExtent = 44.0;

double _stripInset(double width, double preferred) =>
    min(preferred, max(0, (width - 7 * _minDayChipExtent) / 2));

class DayPickerStrip extends ConsumerStatefulWidget {
  final Mesocycle meso;
  final DayKey effective;
  final void Function(int weekIdx, int dayIdx) onDaySelected;

  const DayPickerStrip({
    super.key,
    required this.meso,
    required this.effective,
    required this.onDaySelected,
  });

  @override
  ConsumerState<DayPickerStrip> createState() => _DayPickerStripState();
}

class _DayPickerStripState extends ConsumerState<DayPickerStrip> {
  final List<GlobalKey> _weekKeys = [];

  @override
  void initState() {
    super.initState();
    _updateKeys();
    _scrollToActive();
  }

  @override
  void didUpdateWidget(DayPickerStrip oldWidget) {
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
                    final deload = isDeloadWeek(widget.meso, i);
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
            final inset = _stripInset(bounds.maxWidth, 16);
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
