#!/usr/bin/env python3
"""Build or verify the deterministic Strength Guru coaching pilot corpus."""

import argparse
import copy
import json
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent
INTENTS = ("outline", "compact", "session", "critique")
GROUPS = set("chest back shoulders biceps triceps forearms quads hamstrings glutes abs calves other".split())

# family, equipment, goal, experience, requested priority, sport, user context
FAMILIES = {
    "train": [
        ("new-gym-membership", "gym", "mix", "beginner", "squat", "", "I'm new to the gym and want a repeatable whole-body routine."),
        ("garage-bench-strength", "barbell", "strength", "intermediate", "push", "", "I'm building bench press strength in my garage."),
        ("dumbbell-size", "dumbbell", "hypertrophy", "intermediate", "push", "", "I only have adjustable dumbbells and a bench. Chest size matters most."),
        ("cable-gym", "machine", "hypertrophy", "beginner", "pull", "", "I prefer the selectorized stations and want more upper-back work."),
        ("trail-running-support", "dumbbell", "mix", "intermediate", "squat", "Trail running", "Keep my legs fresh enough for regular trail runs."),
        ("climbing-push-balance", "gym", "mix", "intermediate", "push", "Indoor climbing", "Give pressing a priority alongside my climbing."),
        ("squat-specificity", "gym", "strength", "advanced", "squat", "", "I want to get stronger at the back squat before a future testing block."),
        ("long-term-home-lifting", "dumbbell", "mix", "advanced", "hinge", "", "My home gym has adjustable dumbbells and a bench. Keep a strong hip-hinge slot."),
        ("overhead-press-focus", "barbell", "strength", "intermediate", "vertical", "", "I have a rack, barbell, bench and pull-up bar. Overhead pressing is the priority."),
        ("minimal-band-kit", "band", "mix", "beginner", "pull", "", "My apartment setup is a pair of resistance bands and a secure door anchor."),
        ("deadlift-strength", "barbell", "strength", "advanced", "hinge", "", "Prioritize my deadlift without turning every other exercise into a max effort."),
        ("rowing-support", "machine", "mix", "intermediate", "push", "Recreational rowing", "Use machines to complement my rowing with strength work."),
        ("glute-focused-bulk", "gym", "hypertrophy", "intermediate", "hinge", "", "I want more hip-extension work while keeping a balanced programme."),
        ("basic-free-weight-technique", "barbell", "mix", "beginner", "squat", "", "Use the rack and free weights so I can practice the basic lifts."),
        ("stressful-work-block", "dumbbell", "mix", "intermediate", "pull", "", "Work stress is high. I can fit short dumbbell sessions at home."),
        ("first-machine-block", "machine", "mix", "beginner", "squat", "", "I am learning the machine circuit and prefer straightforward progression."),
        ("pressing-volume-review", "gym", "hypertrophy", "advanced", "vertical", "", "I'd like more shoulder work, but my pressing already counts toward it."),
        ("basketball-in-season", "dumbbell", "strength", "intermediate", "squat", "Basketball", "I play weekly and want strength work that leaves room for practice."),
        ("back-strength-block", "gym", "strength", "intermediate", "pull", "", "Make my row the lead movement so I can track strength gains."),
        ("return-after-holiday", "gym", "mix", "beginner", "hinge", "", "I'm healthy and back after a few weeks away. Let me ease back in."),
    ],
    "validation": [
        ("hotel-gym", "dumbbell", "mix", "intermediate", "push", "", "The hotel gym has dumbbells and a bench. Keep each session easy to set up."),
        ("cable-only-off-hours", "machine", "hypertrophy", "advanced", "vertical", "", "I train at quiet hours and use the machine and cable area. Shoulders are the priority."),
        ("powerlifting-offseason", "barbell", "strength", "advanced", "hinge", "Powerlifting", "Conventional deadlift strength matters most in this off-season block."),
        ("new-band-training", "band", "mix", "beginner", "squat", "", "I have loop bands and a secure anchor, and I'm learning resistance training."),
    ],
    "heldout": [
        ("garage-squat-return", "barbell", "strength", "intermediate", "squat", "", "I am returning to garage lifting after a month off and want to rebuild squat strength."),
        ("dumbbell-row-priority", "dumbbell", "hypertrophy", "advanced", "pull", "", "The house setup has dumbbells and an incline bench. I want upper-back size."),
        ("commuter-cyclist", "machine", "mix", "intermediate", "hinge", "Commuter cycling", "I ride to work most days. I want complementary whole-body training with machines."),
        ("bands-on-the-road", "band", "mix", "beginner", "vertical", "", "I have an anchored band kit for travel and want to practice overhead pressing."),
    ],
}

# Two named alternatives for each movement pattern and each equipment profile.
EXERCISES = {
    "gym": [
        ("Barbell Back Squat", "Leg Press"), ("Conventional Deadlift", "Dumbbell Romanian Deadlift"),
        ("Barbell Bench Press", "Incline Dumbbell Press"), ("Chest-Supported Dumbbell Row", "Seated Cable Row"),
        ("Standing Barbell Overhead Press", "Machine Shoulder Press"), ("Lat Pulldown", "Assisted Pull-Up"),
        ("Cable Crunch", "Hanging Knee Raise"), ("Standing Calf Raise", "Seated Calf Raise"),
    ],
    "barbell": [
        ("Barbell Back Squat", "Barbell Front Squat"), ("Conventional Deadlift", "Barbell Romanian Deadlift"),
        ("Barbell Bench Press", "Close-Grip Barbell Bench Press"), ("Barbell Bent-Over Row", "Pendlay Row"),
        ("Standing Barbell Overhead Press", "Seated Barbell Overhead Press"), ("Pull-Up", "Chin-Up"),
        ("Reverse Crunch", "Dead Bug"), ("Standing Barbell Calf Raise", "Single-Leg Bodyweight Calf Raise"),
    ],
    "dumbbell": [
        ("Dumbbell Goblet Squat", "Dumbbell Split Squat"), ("Dumbbell Romanian Deadlift", "Dumbbell Hip Thrust"),
        ("Flat Dumbbell Bench Press", "Incline Dumbbell Press"), ("One-Arm Dumbbell Row", "Chest-Supported Dumbbell Row"),
        ("Standing Dumbbell Overhead Press", "Seated Dumbbell Shoulder Press"), ("Dumbbell Pullover", "Bent-Over Dumbbell Reverse Fly"),
        ("Dead Bug", "Reverse Crunch"), ("Standing Dumbbell Calf Raise", "Seated Dumbbell Calf Raise"),
    ],
    "machine": [
        ("Leg Press", "Hack Squat Machine"), ("Machine Hip Thrust", "Cable Pull-Through"),
        ("Machine Chest Press", "Incline Machine Chest Press"), ("Seated Cable Row", "Chest-Supported Machine Row"),
        ("Machine Shoulder Press", "Cable Shoulder Press"), ("Lat Pulldown", "Neutral-Grip Lat Pulldown"),
        ("Cable Crunch", "Cable Pallof Press"), ("Leg Press Calf Raise", "Seated Calf Raise"),
    ],
    "band": [
        ("Band Front Squat", "Band Split Squat"), ("Band Romanian Deadlift", "Band Good Morning"),
        ("Standing Band Chest Press", "Band-Resisted Push-Up"), ("Standing Band Row", "Seated Band Row"),
        ("Standing Band Overhead Press", "Half-Kneeling Band Overhead Press"), ("Kneeling Band Lat Pulldown", "Standing Band Lat Pulldown"),
        ("Band Pallof Press", "Band Dead Bug"), ("Band Standing Calf Raise", "Single-Leg Bodyweight Calf Raise"),
    ],
}
PATTERNS = ("squat", "hinge", "push", "pull", "vertical", "lat", "core", "calf")
PRIMARY_GROUP = ("quads", "hamstrings", "chest", "back", "shoulders", "back", "abs", "calves")
EQUIPMENT = {
    "gym": "commercial gym with free weights and machines",
    "barbell": "barbell, rack, bench and pull-up bar",
    "dumbbell": "adjustable dumbbells and adjustable bench",
    "machine": "machines and cables",
    "band": "resistance bands and a secure anchor",
}
SCHEDULES = {2: [0, 3], 3: [0, 2, 4], 4: [0, 1, 3, 5]}
WEEKDAYS = ("Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday")
SYSTEM = (
    "You are Strength Guru, a resistance-training coach for healthy adults. Honor the user's "
    "schedule, equipment, goal and explicitly requested movements. Use challenging, recoverable "
    "work and sensible progression. Return exactly one JSON object in the requested schema."
)


def packed(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"))


def exercise_group(name, position):
    if name in {"Dumbbell Hip Thrust", "Machine Hip Thrust"}:
        return "glutes"
    if name == "Bent-Over Dumbbell Reverse Fly":
        return "shoulders"
    return PRIMARY_GROUP[position]


def exercise(equipment, pattern, variant, weeks, goal, experience, primary, progression):
    position = PATTERNS.index(pattern)
    name = EXERCISES[equipment][position][variant]
    group = exercise_group(name, position)
    sets = 2 if experience == "beginner" or not primary else 3
    if not primary and goal == "hypertrophy" and experience != "beginner":
        sets = 3
    if primary:
        base_reps = 4 if goal == "strength" and equipment != "band" else 8
    else:
        base_reps = 10
    start_rir = 3
    end_rir = 2 if experience == "beginner" or goal == "strength" else 1
    targets = []
    for week in range(weeks):
        # Follow the app's fifth-week recovery convention.
        if (week + 1) % 5 == 0:
            targets.append([week, min(2, sets), base_reps, 4])
        else:
            step = week % 5
            if progression == "load":
                reps, rir = base_reps, start_rir
            elif progression == "reps":
                reps, rir = base_reps + step, start_rir
            else:
                reps = base_reps + max(0, step - (start_rir - end_rir))
                rir = max(end_rir, start_rir - step)
            targets.append([week, sets, reps, rir])
    return {"name": name, "group": group, "weekTargets": targets}


def sessions(equipment, goal, experience, priority, schedule, weeks, variation, progression):
    lower = priority in {"squat", "hinge"}
    if len(schedule) == 4:
        upper_patterns = ("push", "pull", "vertical", "lat")
        lower_patterns = ("squat", "hinge", "core", "calf")
        labels_and_patterns = [
            ("Upper A", upper_patterns), ("Lower A", lower_patterns),
            ("Upper B", upper_patterns), ("Lower B", lower_patterns),
        ]
        if lower:
            labels_and_patterns = [labels_and_patterns[i] for i in (1, 0, 3, 2)]
    else:
        labels_and_patterns = [
            ("Full Body A", ("squat", "push", "pull", "hinge")),
            ("Full Body B", ("hinge", "vertical", "lat", "squat")),
            ("Full Body C", ("pull", "squat", "push", "hinge")),
        ]
        if priority not in labels_and_patterns[0][1]:
            pattern_list = list(labels_and_patterns[0][1])
            pattern_list[1] = priority
            labels_and_patterns[0] = ("Full Body A", tuple(pattern_list))
            labels_and_patterns[1] = ("Full Body B", ("hinge", "push", "lat", "squat"))

    output = []
    used_leads = set()
    for index, (day, (label, patterns)) in enumerate(zip(schedule, labels_and_patterns)):
        lead = priority if index == 0 else patterns[0]
        variant = 0 if index == 0 else (index + variation) % 2
        if (lead, variant) in used_leads:
            variant = 1 - variant
        if (lead, variant) in used_leads:
            lead = next(
                pattern for pattern in patterns if (pattern, variant) not in used_leads
            )
        used_leads.add((lead, variant))
        ordered = [lead] + [pattern for pattern in patterns if pattern != lead]
        exercises = [
            exercise(equipment, pattern, variant, weeks, goal, experience, offset == 0, progression)
            for offset, pattern in enumerate(ordered)
        ]
        output.append({"dayIdx": day, "label": label, "exercises": exercises})
    return output


CATALOG_TAGS = {
    "gym": "Main Floor",
    "barbell": "Garage Rack",
    "dumbbell": "Adjustable DB",
    "machine": "Machine Circuit",
    "band": "Travel Kit",
}


def exercise_catalog(days, equipment, catalog_case):
    if catalog_case == 0:
        return []
    names = {}
    custom_name = days[0]["exercises"][0]["name"] if catalog_case == 2 else None
    tag = CATALOG_TAGS[equipment]
    for day in days:
        for movement in day["exercises"]:
            original = movement["name"]
            if original == custom_name:
                # The user requested this movement, but it has no catalog entry.
                continue
            name = f"{original} ({tag})"
            movement["name"] = name
            names[name] = movement["group"]

    for position, variants in enumerate(EXERCISES[equipment]):
        for name in variants:
            if name == custom_name or name in names or f"{name} ({tag})" in names:
                continue
            names[name] = exercise_group(name, position)
    return [{"name": name, "group": group} for name, group in sorted(names.items())]


def outline(days, family):
    briefs = []
    for day in days:
        budget = Counter()
        for movement in day["exercises"]:
            budget[movement["group"]] += movement["weekTargets"][0][1]
        briefs.append({
            "dayIdx": day["dayIdx"],
            "label": day["label"],
            "muscles": list(budget),
            "setBudget": dict(budget),
            "primaryCompounds": [day["exercises"][0]["name"]],
        })
    return {"name": family.replace("-", " ").title(), "briefs": briefs}


def critique(days, require_name, case):
    proposed = copy.deepcopy(days)
    day = proposed[0]
    lead = day["exercises"][0]
    advisories = []
    if case == 1:
        day["exercises"].pop(0)
        advisories.append({
            "severity": "warn",
            "scope": "constraints",
            "message": f"{day['label']} omits the required {require_name}. Restore it as the first exercise.",
        })
    if case == 2:
        lead["weekTargets"][1][1:] = lead["weekTargets"][0][1:]
        advisories.append({
            "severity": "warn",
            "scope": "progression",
            "message": f"{lead['name']} repeats its W1 reps in W2. Add the requested rep per set in W2.",
        })
    if case == 3:
        sets = lead["weekTargets"][0][1]
        lead["weekTargets"][0][1] = 20
        advisories.append({
            "severity": "warn",
            "scope": "volume",
            "message": f"W1 assigns 20 working sets of {lead['name']} to one session. Start closer to {sets} sets and adjust to recovery.",
        })
    input_plan = "\n".join(
        row["label"] + ":\n" + "\n".join(
            f"  {move['name']} ({move['group']}) — " + ", ".join(
                f"W{idx + 1}: {sets}×{reps}@RIR{rir}"
                for idx, sets, reps, rir in move["weekTargets"]
            )
            for move in row["exercises"]
        )
        for row in proposed
    )
    return input_plan, {"advisories": advisories}

SCHEDULE_REQUESTS = (
    "Train on {days}.",
    "My available lifting days are {days}.",
    "Please schedule the workouts for {days}.",
)
EVIDENCE_CONTEXT = (
    "Use goal-specific resistance training. Use heavier work where feasible for strength, "
    "size training with enough recoverable work, and some reps in reserve by default. "
    "Account for muscle overlap when allocating volume."
)
OUTLINE_SCHEMA = (
    '{"name":"<string>","briefs":[{"dayIdx":0,"label":"<string>","muscles":["<group>"],'
    '"setBudget":{"<group>":2},"primaryCompounds":["<name>"]}]}'
)
SESSION_SCHEMA = (
    '{"label":"<string>","exercises":[{"name":"<string>","group":"<group>",'
    '"weekTargets":[[0,2,8,3],[1,2,8,2]]}]}'
)
CRITIC_SCHEMA = '{"advisories":[{"severity":"warn","scope":"<topic>","message":"<issue>"}]}'


def make_row(family, number, intent):
    family_id, equipment, goal, experience, priority, sport, context = family
    day_count = 2 + number % 3
    weeks = (3, 4, 5, 6, 8)[number // 3]
    schedule = SCHEDULES[day_count]
    weekday_list = ", ".join(WEEKDAYS[day] for day in schedule)
    critique_case = number // 3 % 4
    if intent == "critique" and critique_case == 2:
        progression = "reps"
    else:
        progression = "load" if number % 2 == 0 else "mixed"
    plan = sessions(equipment, goal, experience, priority, schedule, weeks, number // 3, progression)
    required_name = plan[0]["exercises"][0]["name"]
    catalog = exercise_catalog(plan, equipment, number // 3 % 3)
    request = SCHEDULE_REQUESTS[number // 5].format(days=weekday_list)
    description = (
        f"{context} Available equipment: {EQUIPMENT[equipment]}. {request} "
        f"Start the {WEEKDAYS[schedule[0]]} session with {required_name}."
    )
    if progression == "load":
        load = "band tension" if equipment == "band" else "load"
        description += (
            f" Keep my reps and RIR steady in normal weeks. Increase {load} as I can "
            "while maintaining the prescribed reps and RIR."
        )
    elif progression == "reps":
        description += f" Add one rep per set to {required_name} in week 2 compared with week 1."
    scenario = {
        "description": description,
        "numWeeks": weeks,
        "trainingDays": day_count,
        "weekdays": schedule,
        "goal": goal,
        "experienceLevel": experience,
        "sportContext": sport,
        "requiredMovements": [required_name.lower()],
        "exerciseLibrary": catalog,
    }
    details = (
        f"Description: {description}\nWeeks: {weeks}\nExperience: {experience}\nGoal: {goal}\n"
        f"Training days/week: {day_count}\nSport/context: {sport or 'general'}"
    )
    summary = outline(plan, family_id)
    if intent == "outline":
        inferred = (number // 3) % 2 == 0
        if inferred:
            details = details.replace(f"Training days/week: {day_count}", "Training days/week: inferred")
            schema = OUTLINE_SCHEMA.replace('"briefs"', '"days":["<Monday label>","...","<Sunday label>"],"briefs"')
            weekdays = ["Rest"] * 7
            for day in plan:
                weekdays[day["dayIdx"]] = day["label"]
            summary = {"name": summary["name"], "days": weekdays, "briefs": summary["briefs"]}
            task = "Design a seven-entry Monday-to-Sunday weekly template. Mark omitted days Rest."
        else:
            schema = OUTLINE_SCHEMA
            task = f"Design a weekly template with exactly {day_count} indexed training briefs. Omit rest days."
        prompt = (
            f"{details}\n{EVIDENCE_CONTEXT}\n{task}\nDay indices start at Monday = 0. "
            "Provide starting direct set allocations per day and one or two distinct primary compound names. "
            f"Use this schema: {schema}"
        )
        completion = summary
    elif intent in {"compact", "session"}:
        selected = number % day_count if intent == "session" else 0
        day = plan[selected]
        brief = summary["briefs"][selected]
        lead = brief["primaryCompounds"][0]
        catalog_prompt = (
            f"Exercise library: {packed(catalog)}\n"
            "Prefer suitable existing entries. Use their exact name and catalog group. "
            "Use a custom exercise when no suitable entry is present.\n"
            if catalog else ""
        )
        prompt = (
            f'{details}\n{EVIDENCE_CONTEXT}\nDesign the "{day["label"]}" session of the mesocycle.'
            f"\nDAY BRIEF: {packed(brief)}\n"
            f"{catalog_prompt}"
            f"Start this session with {lead}. Use four to six exercises and preserve the requested equipment. "
            "Finish with accessories as needed. Give one weekTargets entry for every week, starting at week 0. "
            "Encode each as [weekIdx,sets,reps,rir], with extra sets,reps,rir triplets only for distinct targets. "
            "Prescribe progression suited to the request. Reps and RIR may stay constant when load progresses. "
            "Use 2 sets and RIR 4 every fifth week. "
            f"Return compact JSON with this schema: {SESSION_SCHEMA}"
        )
        completion = {"label": day["label"], "exercises": day["exercises"]}
    else:
        plan_text, completion = critique(plan, required_name, critique_case)
        prompt = (
            f"You are reviewing a generated mesocycle.\n{details}\n\nPLAN:\n{plan_text}\n\n"
            "Identify up to five concrete issues with explicit constraints, sport specificity, excessive volume "
            "or progression that conflicts with the stated goal. Fixed targets can be valid when load increases. "
            "Every fifth week is a recovery week. "
            "Use warn for concrete problems and info for optional suggestions. Do not flag split style or add "
            "unrequested tests. Return an empty advisories array if the plan is sound. "
            f"Use this schema: {CRITIC_SCHEMA}"
        )
    return {
        "id": f"{family_id}-{number + 1:02d}",
        "scenario_family": family_id,
        "intent": intent,
        "scenario": scenario,
        "messages": [
            {"role": "system", "content": SYSTEM},
            {"role": "user", "content": prompt},
            {"role": "assistant", "content": packed(completion)},
        ],
        "evidence_ids": ["acsm-2026", "pelland-volume-frequency", "robinson-proximity"],
    }


def build_rows():
    for split, families in FAMILIES.items():
        rows = [
            make_row(family, number, INTENTS[(number + family_index) % len(INTENTS)])
            for family_index, family in enumerate(families)
            for number in range(15)
        ]
        yield split, rows


def check_row(row, evidence):
    try:
        assert row["evidence_ids"] and set(row["evidence_ids"]) <= evidence.keys()
        assert [message["role"] for message in row["messages"]] == ["system", "user", "assistant"]
        assert all(message["content"].strip() for message in row["messages"])
        completion_text = row["messages"][-1]["content"]
        completion = json.loads(completion_text)
        assert completion_text == packed(completion)
        scenario = row["scenario"]
        catalog = scenario["exerciseLibrary"]
        catalog_groups = {entry["name"]: entry["group"] for entry in catalog}
        assert len(catalog_groups) == len(catalog)
        assert all(group in GROUPS for group in catalog_groups.values())
        assert all(set(entry) == {"name", "group"} and entry["name"] for entry in catalog)
        if row["intent"] == "outline":
            assert set(completion) in ({"name", "briefs"}, {"name", "days", "briefs"})
            briefs = completion["briefs"]
            days = [brief["dayIdx"] for brief in briefs]
            assert days == scenario["weekdays"]
            assert len(days) == scenario["trainingDays"] == len(set(days))
            assert all(0 <= day <= 6 for day in days)
            if "days" in completion:
                assert len(completion["days"]) == 7
                assert days == [idx for idx, label in enumerate(completion["days"]) if label != "Rest"]
                assert all(completion["days"][brief["dayIdx"]] == brief["label"] for brief in briefs)
            compounds = [name for brief in briefs for name in brief["primaryCompounds"]]
            assert len(compounds) == len(set(compounds))
            assert all(movement in compounds[0].lower() for movement in scenario["requiredMovements"])
            for brief in briefs:
                assert set(brief) == {"dayIdx", "label", "muscles", "setBudget", "primaryCompounds"}
                assert set(brief["muscles"]) == brief["setBudget"].keys() <= GROUPS
                assert all(type(value) is int and value > 0 for value in brief["setBudget"].values())
        elif row["intent"] in {"compact", "session"}:
            assert set(completion) == {"label", "exercises"}
            assert 4 <= len(completion["exercises"]) <= 6
            names = [entry["name"] for entry in completion["exercises"]]
            label = completion["label"]
            prompt = row["messages"][1]["content"]
            assert len(names) == len(set(names))
            assert f'Design the "{label}" session' in prompt
            assert f"Start this session with {names[0]}." in prompt
            for exercise_data in completion["exercises"]:
                assert set(exercise_data) == {"name", "group", "weekTargets"}
                assert exercise_data["group"] in GROUPS
                name = exercise_data["name"]
                if catalog:
                    if name in catalog_groups:
                        assert exercise_data["group"] == catalog_groups[name]
                    else:
                        assert name.lower() in scenario["requiredMovements"]
                assert len(exercise_data["weekTargets"]) == scenario["numWeeks"]
                previous = None
                for index, target in enumerate(exercise_data["weekTargets"]):
                    assert len(target) == 4 and all(type(value) is int for value in target)
                    week, sets, reps, rir = target
                    assert week == index and 1 <= sets <= 5 and 1 <= reps <= 20 and 0 <= rir <= 5
                    if (index + 1) % 5 == 0:
                        assert sets == 2 and rir == 4
                        previous = None
                    else:
                        if previous is not None:
                            if "Keep my reps and RIR steady" in scenario["description"]:
                                assert (reps, rir) == previous
                            else:
                                assert reps > previous[0] or rir < previous[1]
                        previous = (reps, rir)
        else:
            assert row["intent"] == "critique"
            assert set(completion) == {"advisories"}
            assert len(completion["advisories"]) <= 5
            for advisory in completion["advisories"]:
                assert set(advisory) == {"severity", "scope", "message"}
                assert advisory["severity"] in {"warn", "info"}
                assert advisory["scope"] and advisory["message"]
    except (AssertionError, KeyError, TypeError, ValueError) as err:
        raise ValueError(f"Invalid row {row.get('id', '<unknown>')}") from err


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Verify committed files without updating them")
    parser.add_argument("--output-dir", type=Path, default=ROOT / "data")
    args = parser.parse_args()
    evidence = json.loads((ROOT / "evidence.json").read_text(encoding="utf-8"))
    seen_ids = set()
    seen_families = set()
    seen_prompts = set()
    for split, rows in build_rows():
        families = {row["scenario_family"] for row in rows}
        assert not seen_families & families
        seen_families.update(families)
        expected = 75 if split == "train" else 15
        counts = Counter(row["intent"] for row in rows)
        assert counts == dict.fromkeys(INTENTS, expected)
        for row in rows:
            check_row(row, evidence)
            prompt = row["messages"][1]["content"]
            assert row["id"] not in seen_ids and prompt not in seen_prompts
            seen_ids.add(row["id"])
            seen_prompts.add(prompt)
        path = args.output_dir / f"{split}.jsonl"
        expected_bytes = ("\n".join(packed(row) for row in rows) + "\n").encode("utf-8")
        if args.check:
            if path.read_bytes() != expected_bytes:
                parser.exit(1, f"{path} differs from the generated corpus\n")
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(expected_bytes)
        print(f"{split}: {len(rows)} rows, {len(families)} families, {expected} per intent")


if __name__ == "__main__":
    main()
