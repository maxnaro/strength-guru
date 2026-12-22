# Strength Guru

Strength Guru is a private, self-hosted strength tracker for desktop and mobile. Plan training blocks, log sets at the gym, and use reps in reserve (RIR) to guide progression.

| Session with a logged set | Mesocycle calendar |
| --- | --- |
| <a href="docs/screenshots/workout-log.png"><img src="docs/screenshots/workout-log.png" width="260" alt="Session screen showing a logged set and the next set ready"></a> | <a href="docs/screenshots/session-calendar.png"><img src="docs/screenshots/session-calendar.png" width="260" alt="Mesocycle calendar with a check mark on the Monday session after logging a set"></a> |

*Flutter web screenshots from an emulated iPhone 16.*

- Log sets offline and sync them when you reconnect.
- Long-press **Log set** or **Save changes** to enter a single set like `80 kg for 8 at 2 RIR`. Review the fields before saving.
- Plan multiweek blocks with per-set targets and deload weeks.
- Start a new plan by describing it (optional AI inference on your own server), importing a CSV, or building it by hand.
- Revisit logged sessions from the calendar and edit your program in **Plan**.
- In **Profile → Appearance**, preview six palettes, switch between light, dark and system mode, or set a custom accent. The saved theme stays on this device.

## Coaching tools

- Open **Athlete profile** in Generate Program to save equipment, preferred and excluded exercises, movement limitations, and a session time limit. The profile stays on this device for your account. Generation and repair requests from this screen include those details.
- Use **Revise with AI** while reviewing a generated or imported plan. Ask for changes, refine the proposal, and check the cumulative differences before accepting. The number of weeks and day slots stays fixed.
- Open **Swap exercise** for up to three alternatives. The app infers movements and equipment from exercise names. Check each suggestion against your equipment and limitations.
- Open **Validate training volume** from **Plan** to see the share of weekly muscle group checks within the selected range. Deloads and specialized blocks can lower this percentage.
- Open **Progress** or choose **Weekly review** from a day’s menu in **Plan**. Compare planned and logged sets, then accept, edit, or dismiss suggestions for the next week. The browser needs a connection to save decisions. The optional AI explanation sends the summary, including flagged exercise names, to your configured inference service.
- See [Training metrics](docs/training-metrics.md) for how sets, adherence, estimated 1RM and records are calculated.

## Workflow demo

Pick a session from the calendar, log a set, and see the session marked as started.

<img src="docs/screenshots/workflow.gif" width="260" alt="Workflow demo showing how to open a planned session, enter a weight, log a set, and see the check mark on the calendar">

## Quick start

Set up an OpenID Connect client and configure Docker Compose using the self-hosting guide. Anyone authorized for the OpenID Connect client gets a private Strength Guru account on first sign-in.

The guide also covers private HTTPS access, iPhone Home Screen installation, NVIDIA inference, and [importing Hevy or Strong history](docs/self-hosting.md#import-workout-history). [Self-hosting guide](docs/self-hosting.md)

Upgrading? Read the [1.0.0 release notes](docs/release-notes-1.0.0.md) (draft).
