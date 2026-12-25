import 'dart:math' show max;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/default_exercises.dart';
import '../providers.dart';
import '../services/rest_settings.dart';
import '../services/rest_timer.dart';
import '../theme/sg_motion.dart';
import '../theme/tokens.dart';
import 'workout_action.dart';

const _rowHeight = 52.0;
const _barHeight = 2.0;

class RestRow extends ConsumerWidget {
  const RestRow({
    super.key,
    required this.day,
    required this.kind,
    required this.idleTarget,
    this.showTarget = false,
  });

  final DayKey day;
  final ExerciseKind kind;
  final String idleTarget;
  final bool showTarget;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(restTimerProvider, (previous, next) {
      if (previous?.value?.day == day && next.value == null) {
        SemanticsService.sendAnnouncement(
          View.of(context),
          'Rest over',
          Directionality.of(context),
        );
      }
    });
    final timer = ref.watch(restTimerProvider).value;
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    return SizedBox(
      height: _rowHeight * max(1, textScale),
      child: Card(
        margin: EdgeInsets.zero,
        elevation: 0,
        clipBehavior: Clip.antiAlias,
        child: timer?.day == day ? _RunningRest(timer!) : _idle(context, ref),
      ),
    );
  }

  Widget _idle(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(restSettingsProvider).value;
    return Container(
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Text(
        settings == null ? '' : _idleText(settings),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: SGText.body(14, color: pal(context).textDim),
      ),
    );
  }

  String _idleText(RestSettings settings) {
    if (showTarget || !settings.enabled) return idleTarget;
    final label = switch (kind) {
      ExerciseKind.compound => 'Compound',
      ExerciseKind.accessory => 'Accessory',
    };
    final rest = formatRest(restSecondsFor(settings, kind));
    return '$label · $rest rest after this set';
  }
}

class _RunningRest extends ConsumerWidget {
  const _RunningRest(this.timer);

  final RestTimer timer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = pal(context);
    final left = timer.secondsLeft(ref.watch(restClockProvider)());
    final controller = ref.read(restTimerProvider.notifier);
    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(left: 12, right: 4),
            child: Row(
              children: [
                Expanded(child: _TimeLeft(formatRest(left))),
                _RestAction(
                  text: '−15',
                  label: 'Take 15 seconds off rest',
                  onTap: () => controller.adjust(-restStepSeconds),
                ),
                _RestAction(
                  text: '+15',
                  label: 'Add 15 seconds of rest',
                  onTap: () => controller.adjust(restStepSeconds),
                ),
                _RestAction(
                  text: 'Skip',
                  label: 'Skip rest',
                  onTap: controller.clear,
                ),
              ],
            ),
          ),
        ),
        SGBar.horizontal(
          fraction: AlwaysStoppedAnimation(left / timer.totalSeconds),
          color: p.accent,
          track: p.railBg,
          height: _barHeight,
        ),
      ],
    );
  }
}

class _TimeLeft extends StatelessWidget {
  const _TimeLeft(this.time);

  final String time;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: 'Rest time left',
    value: time,
    excludeSemantics: true,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(time, style: SGText.display(17, color: pal(context).text)),
    ),
  );
}

class _RestAction extends StatelessWidget {
  const _RestAction({
    required this.text,
    required this.label,
    required this.onTap,
  });

  final String text;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: WorkoutAction(
      label: label,
      color: Colors.transparent,
      onTap: onTap,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          text,
          style: SGText.body(
            14,
            weight: FontWeight.w700,
            color: pal(context).accentText,
          ),
        ),
      ),
    ),
  );
}
