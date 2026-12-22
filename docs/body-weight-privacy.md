# Body weight privacy review

**Draft for the controller's review. This is not legal advice and it does not complete a data protection assessment.**

It covers the optional body weight used for dips and pull-ups (issue #84). References:

- [Regulation (EU) 2016/679 (GDPR)](https://eur-lex.europa.eu/eli/reg/2016/679/oj)
- [Apple App Review Guidelines, health and health research](https://developer.apple.com/app-store/review/guidelines/#health-and-health-research)

## Purpose

Suggest the added load for full-body-weight movements. The estimate adds the body weight on or before the previous session to that session's added load, converts it to the planned reps and RIR, subtracts the current body weight and never goes below zero. No other purpose is implemented. Entering body weight is optional and logging works without it.

Supported exercises are the library names Dips, Dips (Chest-focused), Dips (Triceps-focused), Pull-ups, Chin-ups, Neutral-grip Pull-ups, Weighted Pull-ups, Wide-grip Pull-ups, Chin-ups (Biceps Focus) and Towel Pull-ups. Assisted, partial and unknown movements are excluded.

## Data stored

| Item | Detail |
| --- | --- |
| Opt-in state | Whether the feature is on |
| Measurements | Weight, unit (kg or lb) and measurement date, at most one per date |

No other health data is read. There is no HealthKit access.

The added load of a logged set is ordinary training data. It is stored and synced like any other set. A suggestion that was derived from body weight and then logged can allow a rough inference about a change in body weight.

## Location

| Platform | Location |
| --- | --- |
| Browser | IndexedDB database `strength-guru-workflows`, under a key namespaced by account |
| Native builds | `private/<account database name>-body-weight.json` in the app's documents directory. Android backup rules and the iOS backup exclusion attribute cover the `private` folder |

The data is not encrypted by the app. Anyone with access to the unlocked device or browser profile may be able to read it. Account namespacing separates accounts in the app and is not a security boundary against that access.

## Retention

Measurements stay until the user deletes them, turns the feature off, signs out, clears the browser's data or removes the app. There is no automatic expiry. An expired or revoked session does not delete them, and neither does disabling the account on the server, because no sign-out runs on the device.

Signing out deletes them because other on-device files and the browser's training copy remain after sign-out, and a shared device should not keep health data for a user who has left.

## Data flows

| Destination | Measurements sent |
| --- | --- |
| Sync and offline command queue | No |
| Server database and server backups | No |
| App backup files | No |
| AI requests | No |
| Logs, analytics and error reports | No. The app has no analytics or error reporting service |
| Export file | Yes, only when the user chooses Export file. The user then controls the file |

Suggestions are calculated on the device. The server never receives the inputs. "Why this target?" shows the weights and dates on screen and does not store that text.

## Controller roles

Measurements stay on the user's device, but the operator ships the code that processes them.

| Deployment | Likely position, to be confirmed |
| --- | --- |
| Hosted | The service operator decides the purpose and means of the processing and is the likely controller, even though it does not receive the measurements |
| Self-hosted for one person | The household exemption in Article 2(2)(c) may apply |
| Self-hosted for others | Whoever runs the instance for those users is the likely controller |

The project supplies software and receives no measurements.

## User controls

- Explanation of storage, use and deletion before an explicit choice to turn the feature on
- Correct or delete a single measurement
- Export all measurements as a CSV file
- Turn the feature off, which deletes every measurement after confirmation
- Sign out, which deletes every measurement after confirmation
- Dismiss a suggestion, or turn off Target guidance, to stop body weight affecting targets

## Open decisions for the controller

These are not decided by this draft.

1. Whether GDPR applies to each deployment, and who the controller is.
2. The Article 6 legal basis.
3. Whether measurements are health data under Article 4(15), and if so which Article 9 exception applies. The turn-on button has not been reviewed as explicit consent, and no record of consent is kept.
4. The privacy notice, contact details and how to handle data subject requests.
5. Whether a data protection impact assessment is needed.
6. Whether old measurements should expire or stop being used. Today a measurement of any age is used.
7. Whether app-level encryption or a device lock requirement is needed.
8. Whether losing measurements at sign-out is acceptable for users with a private device.
9. App store privacy declarations before any native release, and a separate review before HealthKit access (issue #68) or any server storage.
