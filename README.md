<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/logo-dark.svg">
    <img src="docs/brand/logo.svg" width="220" alt="Strength Guru">
  </picture>
</p>

<p align="center">
  <strong>Plan the block. Log the set. Know what to lift next.</strong>
</p>

<p align="center">
  A strength tracker for lifters who train in blocks, running on your own server.<br>
  It opens in the browser on your phone and desktop, and keeps logging when the gym has no signal.
</p>

<p align="center">
  <a href="#quick-start">Quick start</a> ·
  <a href="docs/self-hosting.md">Self-hosting guide</a> ·
  <a href="docs/training-metrics.md">Training metrics</a> ·
  <a href="docs/release-notes-1.0.0.md">1.0.0 release notes</a> ·
  <a href="https://github.com/sponsors/maxnaro">Sponsor</a>
</p>

<p align="center">
  <a href="docs/screenshots/workout-log.png"><img src="docs/screenshots/workout-log.png" width="31%" alt="Workout screen with the target, a logged set, the rest timer and the next set ready to log"></a>
  <a href="docs/screenshots/session-calendar.png"><img src="docs/screenshots/session-calendar.png" width="31%" alt="Nine-week block calendar with a check mark on Monday and deloads in weeks four and nine"></a>
  <a href="docs/screenshots/progress.png"><img src="docs/screenshots/progress.png" width="31%" alt="Weekly volume screen comparing completed and planned sets for each muscle group"></a>
</p>

## At the gym

<img align="right" src="docs/screenshots/workflow.gif" width="28%" alt="Opening a planned session from the calendar, logging a set, and returning to see the day checked off">

Open today's session and the next set is waiting, with its target reps, its reps in reserve (RIR) and what you lifted last time. Adjust the numbers, tap **Log set**, and the rest timer starts. On a phone, the fields, the rest timer and the day arrows sit at the bottom of the screen, and **Log set** stays in the same place from set to set.

- **Works offline.** Sets save on your device and sync when you reconnect. Open the app online once first; offline access then lasts until your seven-day session expires.
- **Type a set the way you'd say it.** Long-press **Log set**, or choose **Type a set** in the exercise menu on a phone, and enter `80 kg for 8 at 2 RIR`. You check the fields before anything is saved.
- **Loads based on your own sets.** Suggestions use your recent sets and the planned reps and RIR. After a deload, they go back to the last set you did before it.
- **Dips and pull-ups that add up.** Enter your body weight, if you like, and suggested loads account for it. Measurements stay on that device.
- **Supersets.** Join exercises for every week in **Edit training day**, or group two during a workout, even offline. The app moves you through the round and starts the rest timer after the last exercise.
- **Your setup, remembered.** Keep a note such as "seat 4, narrow grip" with each exercise and see it whenever you log.
- **Rack taken?** **Swap** offers up to three alternatives.

<br clear="right">

## Plans that run for weeks

Lay out a whole training block with targets for every set, week by week, and deloads where you want them. The calendar shows where you are; the timeline shows how each lift progresses.

<a href="docs/screenshots/desktop-plan.png"><img src="docs/screenshots/desktop-plan.png" alt="Desktop plan view with the block calendar beside a timeline of sets, reps and RIR for each exercise"></a>

There are several ways to begin:

| Start from | What you get |
| --- | --- |
| **A starter plan** | 14 plans for two to five days a week, covering strength, size or both. One needs only dumbbells, another only a pull-up bar. |
| **A blank block** | Your own days, exercises and targets. |
| **A friend's plan** | An independent copy from a shared file. Shared plans leave out logged sets, weights and dates. |
| **A description or CSV** | A draft from the optional AI, ready to review and revise before you accept it. |

Coming from **Hevy** or **Strong**? [Import your CSV export](docs/self-hosting.md#import-workout-history). You preview the matches first, and your old sets count toward records and suggestions.

## Progress you can check

- **Weekly review** compares planned and logged sets, then suggests changes for next week. Accept, edit or dismiss each one.
- **Fatigue and plateau signals** come from your logged performance. When your lifts keep falling, the review can propose a deload, which you preview first and can undo until you log a set in that week.
- **Plan reports** cover adherence, working sets, and estimated 1RM, load and reps for each exercise. Records compare lifts across every plan.
- **The formulas are public.** [Training metrics](docs/training-metrics.md) explains how sets are counted and what triggers each signal.

## Your server, your data

Training data lives in SQLite on your server, with a separate database for each account. The app has no analytics or error reporting service. You can back up and restore each account from the app.

AI is optional, and planning, logging and progress all work without it. If you have a suitable NVIDIA GPU, a local model can draft programs, read CSVs, revise plans and explain your weekly review. Your prompts and training history stay on your server. When drafting a program, the server also searches Europe PMC for training research, using a preset query that contains none of your data.

## Make it yours

Choose from six palettes in light or dark, or set your own accent colour.

<p align="center">
  <a href="docs/screenshots/appearance.png"><img src="docs/screenshots/appearance.png" width="29%" alt="Appearance settings with six palettes and a custom accent colour"></a>
  <a href="docs/screenshots/kimbie.png"><img src="docs/screenshots/kimbie.png" width="29%" alt="Strength Guru in the dark Kimbie palette"></a>
  <a href="docs/screenshots/kimbie-light.png"><img src="docs/screenshots/kimbie-light.png" width="29%" alt="Strength Guru in the light Kimbie palette"></a>
</p>

## Quick start

You need a Linux x86-64 server with Docker Compose, a private HTTPS address, and an OpenID Connect provider for sign-in.

```sh
git clone https://github.com/maxnaro/strength-guru.git
cd strength-guru
cp .env.example .env
# Set APP_ORIGIN and the OIDC settings in .env, then:
docker compose up --pull always -d
```

Point your HTTPS proxy at `http://127.0.0.1:8080` and sign in. Everyone you authorize at your provider gets a private account on first sign-in. On iPhone, use **Share → Add to Home Screen** in Safari.

The [self-hosting guide](docs/self-hosting.md) covers the sign-in settings, proxy, backups and AI setup.

## Support the project

Strength Guru is free, and sponsorship does not unlock features. If it helps your training, you can [sponsor its development on GitHub](https://github.com/sponsors/maxnaro). The first goal is to cover the yearly Apple Developer membership needed to distribute a [native iPhone app](https://github.com/maxnaro/strength-guru/issues/106).

## Project status

Version 1.0.0 is the first release. The web app is tested automatically in Chromium, Firefox and WebKit, and the maintainer has checked it on a physical phone. See the [release notes](docs/release-notes-1.0.0.md) for new features, upgrade steps and known limitations.

Strength Guru is free software under the [GNU GPL v3.0](LICENSE).
