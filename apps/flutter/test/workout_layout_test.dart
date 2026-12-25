import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/services/workout_layout.dart';

void main() {
  WorkoutLayout choose(
    double height, {
    bool keyboardOpen = false,
    double scale = 1,
  }) => chooseWorkoutLayout(
    height: height,
    scaler: TextScaler.linear(scale),
    keyboardOpen: keyboardOpen,
  );

  test('the layout follows the space that is left for exercises', () {
    expect(choose(740), WorkoutLayout.full);
    expect(choose(536), WorkoutLayout.compact);
    expect(choose(553, keyboardOpen: true), WorkoutLayout.full);
    expect(choose(349, keyboardOpen: true), WorkoutLayout.loggingOnly);
    expect(choose(300), WorkoutLayout.scrolling);
  });

  test('each layout starts at the height its parts need', () {
    expect(choose(588), WorkoutLayout.full);
    expect(choose(587), WorkoutLayout.compact);
    expect(choose(482), WorkoutLayout.compact);
    expect(choose(481), WorkoutLayout.scrolling);
    expect(choose(422, keyboardOpen: true), WorkoutLayout.compact);
    expect(choose(421, keyboardOpen: true), WorkoutLayout.loggingOnly);
    expect(choose(248, keyboardOpen: true), WorkoutLayout.loggingOnly);
    expect(choose(247, keyboardOpen: true), WorkoutLayout.scrolling);
  });

  test('larger text needs more height and smaller text does not', () {
    expect(choose(740, scale: 1.5), WorkoutLayout.compact);
    expect(choose(740, scale: 2), WorkoutLayout.scrolling);
    expect(choose(588, scale: .8), WorkoutLayout.full);
    expect(choose(587, scale: .8), WorkoutLayout.compact);
  });

  test('messages go above the logging area when two lines fit', () {
    double? clearance(double height, [double scale = 1]) => messageClearance(
      layout: choose(height, keyboardOpen: true, scale: scale),
      height: height,
      scaler: TextScaler.linear(scale),
    );
    expect(clearance(330), 248);
    expect(clearance(329), 60);
    expect(clearance(247), isNull);
    expect(clearance(617, 2), 496);
    expect(clearance(616, 2), 120);
  });

  test('the logging area grows with the text', () {
    expect(loggingAreaExtent(TextScaler.noScaling), 248);
    expect(loggingAreaExtent(const TextScaler.linear(.8)), 248);
    expect(loggingAreaExtent(const TextScaler.linear(2)), 496);
  });
}
