import 'dart:math' show max;

import 'package:flutter/widgets.dart';

enum WorkoutLayout { full, compact, loggingOnly, scrolling }

const restRowExtent = 52.0;
const setRowExtent = 58.0;
const setFieldsExtent = 78.0;
const logButtonExtent = 60.0;
const workoutRowExtent = 44.0;
const savedSetsGap = 8.0;
const headerExtent = 86.0;
const targetCardsExtent = 62.0;
const dayControlExtent = 48.0;

const _messageFrame = 43.0;
const _messageLine = 19.5;
const _savedSetsExtent = 2 * savedSetsGap + workoutRowExtent;

bool isPhoneWorkout(BuildContext context) =>
    MediaQuery.sizeOf(context).width < 900;

double workoutLayoutScale(TextScaler scaler) => max(1, scaler.scale(16) / 16);

double workoutInset(double width) => width <= 350 ? 12 : 20;

double loggingAreaExtent(TextScaler scaler) =>
    (restRowExtent + setRowExtent + setFieldsExtent + logButtonExtent) *
    workoutLayoutScale(scaler);

double? messageClearance({
  required WorkoutLayout layout,
  required double height,
  required TextScaler scaler,
}) {
  if (layout == WorkoutLayout.scrolling) return null;
  final scale = workoutLayoutScale(scaler);
  final loggingArea = loggingAreaExtent(scaler);
  return height - loggingArea < _messageExtent(scale, lines: 2)
      ? logButtonExtent * scale
      : loggingArea;
}

double scrollingMessageRoom(TextScaler scaler) {
  final scale = workoutLayoutScale(scaler);
  return _messageExtent(scale, lines: 4) + dayControlExtent * (scale - 1);
}

double _messageExtent(double scale, {required int lines}) =>
    _messageFrame + lines * _messageLine * scale;

WorkoutLayout chooseWorkoutLayout({
  required double height,
  required TextScaler scaler,
  required bool keyboardOpen,
}) {
  final scale = workoutLayoutScale(scaler);
  final aboveLogging = height - loggingAreaExtent(scaler);
  final savedSets = keyboardOpen ? 0 : _savedSetsExtent;
  final list = aboveLogging - (headerExtent + savedSets) * scale;
  final row = workoutRowExtent * scale;
  if (list - targetCardsExtent * scale >= 3 * row) return WorkoutLayout.full;
  if (list >= 2 * row) return WorkoutLayout.compact;
  if (keyboardOpen && aboveLogging >= 0) return WorkoutLayout.loggingOnly;
  return WorkoutLayout.scrolling;
}
