# Strength Guru · Issue 72

Open Strength-Guru.html locally in a browser. Everything is embedded. Use Try logger for a working simulation, or All views to browse the 161 proposed views across 22 groups. Open a view, tap a linked action or use the left and right arrow keys. Back retraces linked actions. The gallery is a design preview. The workout logger is the functional demo.

## Add the remaining views to Figma

1. Extract the ZIP. Open the Figma desktop app with edit access to https://www.figma.com/design/cVbQCVf1FuggeNYXYPoUSK on the original 1.0.0 · Mobile page.
2. In Plugins → Development → Import plugin from manifest, choose manifest.json. Keep code.js beside it.
3. Run Strength Guru • Complete view board. The plugin uses the original kettlebell artwork and Manrope. It needs no network access. It expects the original 00–03 frames in their existing order.
4. Review J01 at the viewport, then zoom out for groups J–U. V01 alongside the original frames describes timing, triggers and reduced motion. Review H06 for adjusted spacing. W01–W12 show the six palette families. See Themes.md for sources and behaviour. The plugin uses the original transparent logo PNG on the welcome, splash, appearance and account views, preserving the original reference frames.

The original four reference frames stay in place. A–I contain the 69 new frames written directly. The plugin adds 66 more mobile frames, six light and accessible layouts, three desktop frames, five watch frames, twelve appearance frames and one motion reference. It adjusts spacing in H06 and attempts to link actions on the new frames. Editors without the Interactivity API will get the layouts without native interactions. Use the HTML version for functional entry, timers and simulated sync. The plugin was checked against a local API simulation only. Live Figma execution was blocked by the Starter plan limit.

## Verification scenario

In Try logger, choose Reset demo, then enter 27.5 kg, 9 reps and 1 RIR. Switch to Dumbbell fly and back. Select Online to simulate disconnection. Log set 2 and edit the new row. Cancel, then select Offline to reconnect. Check that set 2 occurs once, the target remains 32 kg × 11 at 2 RIR, and one set syncs. This is a local simulation with sample data. No production services or training data are connected.

## Motion

Open #splash or select Replay splash. The kettlebell accelerates from the foreground, hits at 320 ms and settles by 640 ms. A brief shadow and pressure wave give the impact depth. The mark holds before the splash fades out. If the logger or gallery is still loading after 1.55 seconds, the logo gives a short, diminishing rumble every 1.84 seconds until ready. Select Preview long load or use #splash-long for a five-second demonstration. Tap or press a key to dismiss it. Automatic playback runs once per browser session. Reduced motion skips automatic playback and shows the centred still on replay.

Q01 uses the same motion in the gallery. The Figma package shows the settled position. Generation, saving and background jobs retain progress and status labels and display a smaller version of the rumbling logo on longer waits. Reduced motion leaves these marks still.

The logger uses a 250 ms disclosure, 320 ms exercise change, a 400 ms progress fill and a brief highlight on the saved row. The timer uses an absolute deadline. Reduced motion suppresses transitions while preserving status and elapsed time. The browser gallery animates sheet entry and data bars. The native Figma interaction plan uses short dissolves, sheet transitions and Smart Animate between matching states.

## Scope

The four-tab navigation follows issue 72's Figma direction. The Flutter invitation screen is under Profile. Proposed milestone flows are included alongside the current Flutter UI. P and U cover stretch ideas, with related preferences in Q. Calculations, sample performance, integrations, recovery, and permissions are illustrative. See Views.md for the frame inventory. Manrope is bundled under the included SIL Open Font License.

## Rebuild the prototype and plugin

The full issue archive includes the editable source files and local font. From the extracted archive, change into `source` and run `python3 build.py`. The script reads the bundled logo from the parent directory and produces `Strength-Guru.html` and `code.js` in `source`. The original files remain at the top level. To use the rebuilt plugin, put a copy of `manifest.json` beside the rebuilt `code.js`.

The optional browser checks use Node.js, Playwright and Chromium at `/usr/bin/chromium`. From the same directory, run `node checkthemes.cjs`, `node impactcheck.cjs`, `node rumblecheck.cjs` and `node verify.cjs`. These scripts exercise the prototype with sample data. They do not connect to the production training service.
