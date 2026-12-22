# Strength Guru 1.0.0 release checklist

For a person with a physical phone, against a disposable account on the build to be released. Note the phone, operating system, browser and revision first.

Phone: ______  OS: ______  Browser: ______  Revision: ______  Date: ______

| Check | Expected | Result |
| --- | --- | --- |
| First workout: sign in with a new account, pick a starter plan, log one set. Time it from the sign-in page. | Set saved in under two minutes. Time: ______ | |
| Add to Home Screen and open from the icon | Opens full screen, keyboard and safe areas do not hide controls | |
| Offline restart: turn on airplane mode, close the app completely, reopen | Today's workout opens with the logged sets | |
| Log, edit and delete a set while offline, then close and reopen again | Changes are still there and shown as pending | |
| Reconnect | Pending changes clear with no conflicts. A second device shows the same sets, none twice | |
| History review: calendar, a past day, Progress, Weekly review, Block report | Figures match what was logged | |
| Import a real Hevy or Strong export, then import it again | Totals and a few sets match the source app. The second import adds nothing | |
| Body weight: turn on, add an entry, open a dip or pull-up exercise with an earlier session | Suggestion and "Why this target?" make sense. Export works | |
| Reduced motion: turn on the system setting and use the logger and calendar | No slides or growing bars | |
| Back up from the phone (**Profile → About Strength Guru → Backup**) | A `.sqlite` file is saved | |
| Update from the previous build, then **Apply app update** | New version loads and earlier data is present | |

A failure in any row blocks the release until it is fixed or recorded under known limitations in the [release notes](release-notes-1.0.0.md).
