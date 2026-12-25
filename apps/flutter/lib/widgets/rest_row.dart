import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/default_exercises.dart';
import '../providers.dart';
import '../services/rest_settings.dart';
import '../services/rest_timer.dart';
import '../services/workout_layout.dart';
import '../theme/sg_motion.dart';
import '../theme/tokens.dart';
import 'workout_action.dart';

const _barHeight = 2.0;

class RestRow extends ConsumerWidget {
  const RestRow({
    super.key,
    required this.day,
    required this.kind,
    required this.idleTarget,
    this.showTarget = false,
    this.stripInset,
  });

  final DayKey day;
  final ExerciseKind kind;
  final String idleTarget;
  final bool showTarget;
  final double? stripInset;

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
    final running = timer?.day == day ? timer : null;
    return SizedBox(
      height:
          restRowExtent * workoutLayoutScale(MediaQuery.textScalerOf(context)),
      child: stripInset == null
          ? _card(context, ref, running)
          : _strip(context, ref, running),
    );
  }

  Widget _card(BuildContext context, WidgetRef ref, RestTimer? running) => Card(
    margin: EdgeInsets.zero,
    elevation: 0,
    clipBehavior: Clip.antiAlias,
    child: running == null
        ? _idle(context, ref, inset: 12)
        : _RunningRest(running),
  );

  Widget _strip(BuildContext context, WidgetRef ref, RestTimer? running) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _RestProgress(running),
          Expanded(
            child: running == null
                ? _idle(context, ref, inset: stripInset!)
                : _RunningStrip(running, inset: stripInset!),
          ),
        ],
      );

  Widget _idle(BuildContext context, WidgetRef ref, {required double inset}) {
    final settings = ref.watch(restSettingsProvider).value;
    return Container(
      alignment: Alignment.centerLeft,
      padding: EdgeInsets.symmetric(horizontal: inset),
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
        _RestProgress(timer),
      ],
    );
  }
}

class _RunningStrip extends ConsumerWidget {
  const _RunningStrip(this.timer, {required this.inset});

  final RestTimer timer;
  final double inset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final left = timer.secondsLeft(ref.watch(restClockProvider)());
    final controller = ref.read(restTimerProvider.notifier);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: inset),
      child: Row(
        spacing: 5,
        children: [
          Expanded(child: _TimeLeft(formatRest(left), caption: 'REST')),
          WorkoutTextAction(
            text: '−15',
            label: 'Take 15 seconds off rest',
            onTap: () => controller.adjust(-restStepSeconds),
          ),
          WorkoutTextAction(
            text: '+15',
            label: 'Add 15 seconds of rest',
            onTap: () => controller.adjust(restStepSeconds),
          ),
          WorkoutTextAction(
            text: 'Skip',
            label: 'Skip rest',
            onTap: controller.clear,
          ),
        ],
      ),
    );
  }
}

class _RestProgress extends ConsumerWidget {
  const _RestProgress(this.timer);

  final RestTimer? timer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = pal(context);
    final now = ref.watch(restClockProvider)();
    return SGBar.horizontal(
      fraction: AlwaysStoppedAnimation(switch (timer) {
        final timer? => timer.secondsLeft(now) / timer.totalSeconds,
        null => 0,
      }),
      color: p.accent,
      track: p.railBg,
      height: _barHeight,
    );
  }
}

class _TimeLeft extends StatelessWidget {
  const _TimeLeft(this.time, {this.caption});

  final String time;
  final String? caption;

  double get _timeSize => caption == null ? 17 : 20;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: 'Rest time left',
    value: time,
    excludeSemantics: true,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        spacing: 14,
        children: [
          Text(
            time,
            style: SGText.display(_timeSize, color: pal(context).text),
          ),
          if (caption case final caption?)
            Text(
              caption,
              style: SGText.mono(
                11,
                weight: FontWeight.w800,
                ls: 1.2,
                color: pal(context).accentText,
              ),
            ),
        ],
      ),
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
