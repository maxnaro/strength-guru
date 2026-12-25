# Strength Guru 1.1.0 release notes

> **Draft.** 1.1.0 is not released. There is no tag. These notes describe the source they are committed with, and grow as the work lands.

## What is new

This list compares against 1.0.0.

### Rest times

- **Changed:** compounds now rest 3:00 and accessories 1:30. Before, every set rested 2:00. Set your own times in **Profile → Rest timer**, from 0:15 to 10:00 in steps of 15 seconds.
- Built-in exercises are already marked as compound or accessory. Your own and imported exercises count as accessories. To change one, open the exercise menu on Workout and choose **Rest as compound** or **Rest as accessory**. The choice applies to that exercise in every plan.
- While you rest, **−15** and **+15** change the time left and **Skip** ends it. This also works offline.
- The timer carries on after a reload or restart. Signing out deletes it.
- Turn the timer off in **Profile → Rest timer**. The workout then shows the set target in its place.
- Editing a saved set and logging the last set of a workout do not start a rest.

Rest times and exercise kinds sync with your account and need a connection to change. The running timer stays on the device.

### Estimated 1RM

- **Changed:** estimated 1RM now counts reps in reserve: load × (1 + (reps + RIR) ÷ 30). Past figures and records recalculate, and sets without RIR keep their previous estimate.
- Fatigue, plateau and deload signals count RIR too. The same load and reps with less in reserve is now a decline. See [training metrics](training-metrics.md#training-signals).
