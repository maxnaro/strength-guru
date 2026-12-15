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
- Revisit logged sessions from the calendar and edit the program in Meso.

## Workflow demo

Pick a session from the calendar, log a set, and see the session marked as started.

<img src="docs/screenshots/workflow.gif" width="260" alt="Workflow demo showing how to open a planned session, enter a weight, log a set, and see the check mark on the calendar">

## Quick start

Set up an OpenID Connect client and configure Docker Compose using the self-hosting guide. Anyone authorized for the OpenID Connect client gets a private Strength Guru account on first sign-in.

The guide also covers private HTTPS access, iPhone Home Screen installation, and NVIDIA inference. [Self-hosting guide](docs/self-hosting.md)
