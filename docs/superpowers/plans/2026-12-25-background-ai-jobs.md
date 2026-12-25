# Background AI Jobs Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let every AI job run while the person uses the rest of the app, and announce it once with a small in-app bar.

**Architecture:** Each plan job gets a `track:<workflow>` record on the device holding its kind, input, a `notify` flag and any revision context. Screens watch a job through a `JobView`; an `AiJobMonitor` polls tracked jobs nobody is watching and reports each outcome once. An `AiAlerts` widget around the signed-in app turns outcomes into snack bars.

**Tech Stack:** Flutter 3.50.4, Riverpod, Playwright.

**Spec:** `docs/superpowers/specs/2026-12-25-background-ai-jobs-design.md`

## Global Constraints

- In-app alerts only. No system or push notifications.
- Progress copy: `You can leave. We'll tell you when it's ready.` and `Continue in background`.
- Alert copy: `Plan ready` / `Plan generation failed`, `Import ready` / `CSV import failed`, `Plan fixes ready` / `Plan fixes failed`, `Changes ready` / `Plan changes failed`. Actions: `Review` / `View`.
- Never open a result or apply a revision automatically.
- No code comments. Reuse `lib/theme` and `lib/widgets` controls.

## Review Focus

- Jobs saved before this release have no track record: they must not all be announced after the update.
- The connection drops while a job is polled: the job keeps running and no failure is announced.
- A failed job is retried from its alert: it starts a new job instead of re-reading the failed one.
- The app is in the background when a job finishes: the alert waits until the app is visible.
- A saved job is cancelled while the monitor is checking it: its record must not come back.

### Task 1: Tracked jobs and the monitor

**Files:** Create `lib/models/ai_job.dart`, `lib/services/ai_job_monitor.dart`; modify `lib/services/llm_service.dart`; test `test/ai_job_monitor_test.dart` (all under `apps/flutter`).

**Interfaces:**
- `enum AiJobKind { generate, csv, fix, revision }` with `title`, `ready`, `failed`
- `JobView({onProgress, onReasoning})` with `String? workflow`, `bool closed`, `void close()`
- `LlmService.resumeWorkflow(id, [JobView])`, `retryWorkflow(id, view, {required bool restart})`, `savedRevision(id)`, `discardWorkflow(id)`, `isWatched(id)`, `runsInBackground`
- `AiJobMonitor(api, drafts, llm, onFinished).poll()`

- [ ] Write tests: announces a finished job once; stays quiet while watched; ignores untracked jobs; waits out connection errors; does not revive a cleared job; restart submits a new job; a revision restores its original, requests and proposal.
- [ ] Run `flutter test test/ai_job_monitor_test.dart`; expect compile failure.
- [ ] Implement, rerun, expect pass, commit.

### Task 2: Screens that can be left, and alerts

**Files:** Create `lib/widgets/ai_alerts.dart`; modify `meso_import_screen.dart`, `generate_program_screen.dart`, `plan_revision_dialog.dart`, `volume_validation_sheet.dart`, `ai_jobs_sheet.dart`, `main.dart`; test `test/ai_alerts_test.dart`, `test/plan_revision_dialog_test.dart`.

**Interfaces:** `MesoImportScreen(workflow: id)` reopens any saved job; `PlanRevisionDialog(onBackground, saved, pending)`; `AiAlerts(child)`; `aiAlertsProvider`.

- [ ] Write tests: leaving generation then finishing shows `Plan ready`, and `Review` opens the draft; a left revision reopens with its proposal unapplied; the dialog offers `Continue in background` while working.
- [ ] Run, expect failure; implement; rerun, expect pass; commit.

### Task 3: Weekly interpretation

**Files:** Create `lib/services/weekly_interpretation.dart`; modify `weekly_review_screen.dart`; test `test/weekly_interpretation_test.dart`.

- [ ] Write tests: the week picker works while waiting; the answer stays with its week; leaving announces `Week 3 interpretation ready`.
- [ ] Run, expect failure; implement; rerun, expect pass; commit.

### Task 4: Browser flow and docs

**Files:** Modify `tool/browser/tests/flutter-plan-review.spec.ts`, `docs/self-hosting.md`, `docs/frontend-parity.md`.

- [ ] Add a browser test: leave generation, see `Plan ready`, open the review; also announce after a reload.
- [ ] Run the full Flutter suite, `flutter analyze` and the Chromium suite; correct the docs; commit.
