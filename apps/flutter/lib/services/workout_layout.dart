import 'dart:math' show max;

import 'package:flutter/painting.dart';

enum WorkoutLayout { full, compact, loggingOnly, scrolling }

const restRowExtent = 52.0;
const setRowExtent = 58.0;
const setFieldsExtent = 78.0;
const logButtonExtent = 60.0;
const workoutRowExtent = 44.0;
const savedSetsGap = 8.0;

const _headerExtent = 86.0;
const _targetCardsExtent = 62.0;
const _savedSetsExtent = savedSetsGap + workoutRowExtent;

double workoutLayoutScale(TextScaler scaler) => max(1, scaler.scale(16) / 16);

double workoutInset(double width) => width <= 350 ? 12 : 20;

double loggingAreaExtent(TextScaler scaler) =>
    (restRowExtent + setRowExtent + setFieldsExtent + logButtonExtent) *
    workoutLayoutScale(scaler);

WorkoutLayout chooseWorkoutLayout({
  required double height,
  required TextScaler scaler,
  required bool keyboardOpen,
}) {
  final scale = workoutLayoutScale(scaler);
  final aboveLogging = height - loggingAreaExtent(scaler);
  final savedSets = keyboardOpen ? 0 : _savedSetsExtent;
  final list = aboveLogging - (_headerExtent + savedSets) * scale;
  final row = workoutRowExtent * scale;
  if (list - _targetCardsExtent * scale >= 3 * row) return WorkoutLayout.full;
  if (list >= 2 * row) return WorkoutLayout.compact;
  if (keyboardOpen && aboveLogging >= 0) return WorkoutLayout.loggingOnly;
  return WorkoutLayout.scrolling;
}
