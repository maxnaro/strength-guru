import 'dart:math' show max;

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';

import '../db/database.dart';
import '../services/workout_layout.dart';
import '../theme/fitted_font_size.dart';
import '../theme/sg_motion.dart';
import '../theme/tokens.dart';
import 'set_row_done.dart';
import 'set_target.dart';
import 'workout_action.dart';

enum SetSync {
  queued('Queued', 'pending', Icons.schedule),
  conflict('Needs review', 'needs review', Icons.error_outline);

  const SetSync(this.label, this.spoken, this.icon);

  final String label;
  final String spoken;
  final IconData icon;
}

typedef SavedSetCue = ({int setIndex, SGCue cue, SGCue check});

String savedSetResource(SetEntry entry) =>
    'set:${entry.sessionId}:${entry.slotId}:${entry.setIndex}';

class SavedSetsRow extends StatelessWidget {
  const SavedSetsRow({
    super.key,
    required this.entries,
    required this.pending,
    required this.editingIndex,
    required this.perHand,
    required this.savedSet,
    required this.onEdit,
  });

  final List<SetEntry> entries;
  final Map<String, SetSync> pending;
  final int? editingIndex;
  final bool perHand;
  final SavedSetCue? savedSet;
  final ValueChanged<int> onEdit;

  @override
  Widget build(BuildContext context) {
    final saved = entries
        .where((entry) => entry.done)
        .sortedBy((entry) => entry.setIndex);
    return SizedBox(
      height:
          workoutRowExtent *
          workoutLayoutScale(MediaQuery.textScalerOf(context)),
      child: KeyedSubtree(
        key: ValueKey((
          saved.firstOrNull?.sessionId,
          saved.firstOrNull?.slotId,
        )),
        child: switch (saved) {
          [] => const _NoSets(),
          [final entry] => _set(entry, (sync) => _wideContent(entry, sync)),
          _ => _SetCells(
            entries: saved,
            editingIndex: editingIndex,
            cellBuilder: (entry) =>
                _set(entry, (sync) => _cellContent(entry, sync)),
          ),
        },
      ),
    );
  }

  SGCue? _check(SetEntry entry) =>
      savedSet?.setIndex == entry.setIndex ? savedSet!.check : null;

  Widget _wideContent(SetEntry entry, SetSync? sync) => _WideSet(
    entry: entry,
    perHand: perHand,
    sync: sync,
    check: _check(entry),
  );

  Widget _cellContent(SetEntry entry, SetSync? sync) =>
      _CellSet(entry: entry, sync: sync, check: _check(entry));

  Widget _set(SetEntry entry, Widget Function(SetSync? sync) content) {
    final sync = pending[savedSetResource(entry)];
    return SGCueMotion(
      key: ValueKey(entry.setIndex),
      cue: savedSet?.setIndex == entry.setIndex ? savedSet!.cue : null,
      child: _SetSurface(
        label: _spokenSet(entry, perHand: perHand, sync: sync),
        editing: entry.setIndex == editingIndex,
        onTap: () => onEdit(entry.setIndex),
        child: content(sync),
      ),
    );
  }
}

String _spokenSet(
  SetEntry entry, {
  required bool perHand,
  required SetSync? sync,
}) {
  final parts = [
    'Set ${entry.setIndex + 1}',
    if (entry.weight case final weight?)
      '${formatWeight(weight)} ${weight == 1 ? 'kilogram' : 'kilograms'}'
          '${perHand ? ' per hand' : ''}',
    if (entry.reps case final reps?) '$reps ${reps == 1 ? 'rep' : 'reps'}',
    if (entry.rir case final rir?) '$rir RIR',
    ?sync?.spoken,
  ];
  return '${parts.join(', ')}. Edit.';
}

String _cellText(SetEntry entry) {
  final reps = entry.reps ?? '—';
  return switch (entry.weight) {
    final weight? => '${formatWeight(weight)} × $reps',
    null => '$reps reps',
  };
}

class _NoSets extends StatelessWidget {
  const _NoSets();

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Container(
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        border: Border.all(color: p.border),
        borderRadius: BorderRadius.circular(SGRadius.card),
      ),
      child: FittedText(
        'No sets saved yet',
        style: SGText.body(12, color: p.textDim),
      ),
    );
  }
}

class _SetSurface extends StatelessWidget {
  const _SetSurface({
    required this.label,
    required this.editing,
    required this.onTap,
    required this.child,
  });

  final String label;
  final bool editing;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return WorkoutAction(
      label: label,
      color: editing ? p.surface2 : p.surface,
      selected: editing,
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: editing ? p.accent : p.border),
          borderRadius: BorderRadius.circular(SGRadius.btn),
        ),
        child: SizedBox.expand(child: child),
      ),
    );
  }
}

class _WideSet extends StatelessWidget {
  const _WideSet({
    required this.entry,
    required this.perHand,
    required this.sync,
    required this.check,
  });

  final SetEntry entry;
  final bool perHand;
  final SetSync? sync;
  final SGCue? check;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final emphasis = SGText.body(14, weight: FontWeight.w800, color: p.text);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        spacing: 8,
        children: [
          SGDrawnCheck(cue: check, size: 14, color: p.accentText),
          Text('Set ${entry.setIndex + 1}', style: emphasis),
          Expanded(
            child: FittedText(
              savedSetSummary(entry, perHand: perHand),
              maxLines: 3,
              style: SGText.body(12, color: p.textDim),
            ),
          ),
          if (sync case final sync?) _SyncMark(sync, size: 16),
          Text('Edit', style: emphasis),
        ],
      ),
    );
  }
}

class _CellSet extends StatelessWidget {
  const _CellSet({
    required this.entry,
    required this.sync,
    required this.check,
  });

  static const _padding = 8.0;
  static const _checkSize = 14.0;
  static const _checkGap = 4.0;
  static const chromeWidth = 2 * _padding + _checkSize + _checkGap;

  static TextStyle style(SGPalette p) =>
      SGText.body(12, weight: FontWeight.w700, color: p.text);

  final SetEntry entry;
  final SetSync? sync;
  final SGCue? check;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: _padding),
          child: Row(
            spacing: _checkGap,
            children: [
              SGDrawnCheck(cue: check, size: _checkSize, color: p.accentText),
              Expanded(
                child: Text(
                  _cellText(entry),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style(p),
                ),
              ),
            ],
          ),
        ),
        if (sync case final sync?)
          PositionedDirectional(
            top: 2,
            end: 3,
            child: _SyncMark(sync, size: 12),
          ),
      ],
    );
  }
}

class _SyncMark extends StatelessWidget {
  const _SyncMark(this.sync, {required this.size});

  final SetSync sync;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Icon(
      sync.icon,
      size: size,
      color: switch (sync) {
        SetSync.queued => p.textDim,
        SetSync.conflict => p.warn,
      },
    );
  }
}

class _SetCells extends StatefulWidget {
  const _SetCells({
    required this.entries,
    required this.editingIndex,
    required this.cellBuilder,
  });

  final List<SetEntry> entries;
  final int? editingIndex;
  final Widget Function(SetEntry entry) cellBuilder;

  @override
  State<_SetCells> createState() => _SetCellsState();
}

class _SetCellsState extends State<_SetCells> {
  static const _gap = 8.0;
  static const _olderSlice = 20.0;

  final _controller = ScrollController();
  double _cellWidth = 0;
  int _wholeCells = 1;

  @override
  void initState() {
    super.initState();
    _revealSet(widget.editingIndex, animate: false);
  }

  @override
  void didUpdateWidget(_SetCells oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = {for (final entry in oldWidget.entries) entry.setIndex};
    final added = widget.entries.lastWhereOrNull(
      (entry) => !before.contains(entry.setIndex),
    );
    final edited = widget.editingIndex == oldWidget.editingIndex
        ? null
        : widget.editingIndex;
    _revealSet(added?.setIndex ?? edited, animate: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _revealSet(int? setIndex, {required bool animate}) {
    final position = widget.entries.indexWhere(
      (entry) => entry.setIndex == setIndex,
    );
    if (position < 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _reveal(widget.entries.length - 1 - position, animate: animate);
    });
  }

  void _reveal(int cellsAfter, {required bool animate}) {
    final position = _controller.position;
    final step = _cellWidth + _gap;
    final nearest = position.pixels.clamp(
      (cellsAfter + 1 - _wholeCells) * step,
      cellsAfter * step,
    );
    final offset = nearest.clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (offset == position.pixels) return;
    if (!animate || MediaQuery.disableAnimationsOf(context)) {
      position.jumpTo(offset);
    } else {
      position.animateTo(
        offset,
        duration: SGMotion.scroll,
        curve: Curves.easeOut,
      );
    }
  }

  double _contentWidth(BuildContext context) {
    final style = _CellSet.style(pal(context));
    final text = widget.entries
        .map((entry) => textWidth(context, _cellText(entry), style))
        .max;
    return max(workoutRowExtent, text.ceilToDouble() + _CellSet.chromeWidth);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final count = widget.entries.length;
      final share = (bounds.maxWidth - _gap * (count - 1)) / count;
      final content = _contentWidth(context);
      final fits = share >= content;
      final beforeSlice = bounds.maxWidth - _olderSlice;
      _wholeCells = fits ? count : max(1, beforeSlice ~/ (content + _gap));
      _cellWidth = fits ? share : beforeSlice / _wholeCells - _gap;
      return SingleChildScrollView(
        controller: _controller,
        scrollDirection: Axis.horizontal,
        reverse: true,
        primary: false,
        clipBehavior: fits ? Clip.none : Clip.hardEdge,
        physics: const AlwaysScrollableScrollPhysics(
          parent: ClampingScrollPhysics(),
        ),
        child: Row(
          spacing: _gap,
          children: [
            for (final entry in widget.entries)
              SizedBox(
                key: ValueKey(entry.setIndex),
                width: _cellWidth,
                child: widget.cellBuilder(entry),
              ),
          ],
        ),
      );
    },
  );
}
