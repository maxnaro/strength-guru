# Strength Guru coaching pilot corpus

| File | Rows | Scenario families | Rows per intent |
| --- | ---: | ---: | ---: |
| `data/train.jsonl` | 300 | 20 | 75 |
| `data/validation.jsonl` | 60 | 4 | 15 |
| `data/heldout.jsonl` | 60 | 4 | 15 |

Each line contains a scenario, scenario family, intent, ordered chat messages, and evidence IDs from [evidence.json](evidence.json). The final assistant message is the reference completion. Send only the preceding messages when evaluating prompted completion. For end-to-end evaluation through Strength Guru, use the `scenario` object and score the resulting plan and advisories independently of the reference completion. The scenario records the requested weekdays as zero-based indices with Monday at 0.

The four intent labels cover indexed and inferred weekly outlines, compact session generation for the first scheduled day, compact session generation with a selected day brief, and mesocycle critique. Both session intents use the production triplet format. Critiques cover valid plans and plans with a missing required exercise, failure to make an explicitly requested rep increase, or clearly excessive single-session volume. Examples include valid fixed rep and RIR targets when the user intends to progress load or band tension. Some scenarios provide an `exerciseLibrary` as a list of objects with `name` and `group`. Session references prefer exact spellings and matching groups for suitable entries. They use a custom movement when the requested exercise has no suitable catalog match. Scenarios cover 2–4 days per week, 3–8 weeks per block, three experience levels, three goals, and five equipment profiles.

## Provenance

The scenarios and responses come from hand-authored templates in [dataset.py](dataset.py). They use synthetic adult trainees and contain no user logs. The 2026 ACSM overview informs the goal-specific prescriptions and the use of recoverable resistance training across equipment types. The Pelland and Robinson meta-regressions inform exercise overlap, diminishing volume returns, and proximity-to-failure choices. [ACSM 2026 position stand](https://doi.org/10.1249/MSS.0000000000003897), [Pelland and colleagues](https://doi.org/10.1007/s40279-025-02344-w), [Robinson and colleagues](https://doi.org/10.1007/s40279-024-02069-2).

The specific RIR and set progressions, schedules, and fifth-week recovery targets are authored coaching defaults and app conventions. The sources do not establish a universally effective RIR, set count, or recovery-week interval. Evidence IDs belong in dataset metadata so app-format completions remain valid.

The validation and held-out splits reserve entire scenario families. Shared schemas, equipment catalogs, and generation logic still limit what this split measures. Keep the held-out prompts and completions out of training, adapter selection, and prompt tuning. Automated checks cover structure, generated targets, split membership, and reproducibility. Qualified strength-coach review of individual examples and blinded review of generated plans are pending.

## Reproduce

Run from the repository root:

```bash
python3 tool/gemma-pilot/dataset.py
python3 tool/gemma-pilot/dataset.py --check
```

The generator uses the Python standard library. Pass `--output-dir PATH` to generate or check a different location. The check rebuilds the corpus in memory and compares it byte for byte with the files.
