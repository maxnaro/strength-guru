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

### One-handed workouts on phones

Below 900 px wide, the workout screen now puts the controls you use between sets within reach of your thumb. Wider screens keep their layout.

- **Log set**, the weight, reps and RIR fields and the rest timer stay at the bottom of the screen. **Log set** keeps its place from set to set, and the exercises are listed above it.
- **Changed:** the day is now chosen just above the tabs. The arrows move one day, and tapping the day opens the picker.
- **Swap** and **+ Set** take one tap. Before, both were in the exercise menu.
- Saved sets are in one row under the exercise list. Tap one to edit it.
- **Changed:** to delete a saved set, open it and tap **Delete**. It still asks first.
- After you log the last open set of a workout, that exercise stays selected, so you can add another set to it.
- Messages appear above the logging controls. On a very small phone with the keyboard open, they can cover the fields, but not **Log set** or the rest timer.

In landscape or with very large text, the whole workout scrolls instead. Scroll to the end to keep **Log set** and the rest timer clear of messages.

### Plan actions on phones

- **Changed:** below 900 px wide, **Plans**, **Check volume** and **Today's session** share a row above the tabs while the calendar or timeline scrolls. When they do not fit on one line, as on narrow phones or with large text, **Today's session** moves to its own line.
- **Changed:** on these screens, the volume check button and the plan switcher are no longer at the top of the Plan screen. **Check volume** and **Plans** replace them. Wider screens keep their layout.

### Estimated 1RM

- **Changed:** estimated 1RM now counts reps in reserve: load × (1 + (reps + RIR) ÷ 30). Past figures and records recalculate, and sets without RIR keep their previous estimate.
- Fatigue, plateau and deload signals count RIR too. The same load and reps with less in reserve is now a decline. See [training metrics](training-metrics.md#training-signals).
