# Background AI jobs

## Intent

People should be able to start any AI job, carry on using the app, and hear when it is ready. The server already runs plan jobs in the background, but the app tells people to stay on the loading screen and never announces a finished job.

## Goals

- Plan generation, CSV import, volume fixes, AI revisions and the weekly interpretation never hold someone on a screen.
- A small in-app bar announces each finished or failed job once, with an action that opens it. It does not appear when the person is already watching that job.
- A plan job that finishes while the app is closed is announced the next time the app opens on the device that started it.
- Saved jobs shows clear names and live status, and remains the place to find missed results, cancel or retry.

## Non-goals

- System or push notifications. These wait for native app support.
- Announcing jobs on devices that did not start them.
- Workout history import, which does not use AI.

## Anti-goals

- Opening a result automatically or interrupting set logging.
- Applying a revision before it is accepted.

## Behaviour

- The progress screen says "You can leave. We'll tell you when it's ready." and offers **Continue in background**. Staying opens the review as before.
- Finished: `Plan ready · Review`. Failed: `Plan generation failed · View`. Other job kinds use matching wording.
- The revision dialog can be closed while it works. `Changes ready · Review` reopens the draft with the proposal waiting to be accepted or discarded.
- The week picker stays usable during a weekly interpretation. The answer is kept for its week while the app is open and announced if the person has left. The request takes at most 13 seconds, so it does not survive closing the app.

## Approaches

1. **In-app announcements from a watcher that follows the saved job records (chosen).** It reuses the existing job API and on-device records. Alerts need the app to be open.
2. **Push notifications.** They reach a closed app, but need permission prompts, server keys, home-screen installation on iPhone and a third-party push service. Deferred until native support.
3. **Only correct the wording on the loading screen.** It is the smallest change, but people would still have to check Saved jobs themselves.

## Left to the builder

The watcher's structure, polling interval, and how announced jobs are recorded on the device.
