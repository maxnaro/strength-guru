import 'package:test/test.dart';
import 'package:strength_guru_core/services/csv_segmenter.dart';

void main() {
  group('CsvSegmenter', () {
    test('segments vertically-stacked week blocks', () {
      const csv = '''
Week 1,Exercise,Sets,Reps,RPE
DAY 1,,,
,Bench Press,3,8,7-8
,Squat,4,5,8-9
REST DAY,,,,
Week 2,Exercise,Sets,Reps,RPE
DAY 1,,,
,Bench Press,3,8,8-9
,Squat,4,5,9-10
REST DAY,,,,
''';
      final segs = CsvSegmenter.segment(csv.trim());
      expect(segs.length, 4);

      expect(segs[0].weekIdx, 0);
      expect(segs[0].dayIdx, 0);
      expect(segs[0].label, 'DAY 1');
      expect(segs[0].csvLines, contains('Bench Press'));

      expect(segs[1].weekIdx, 0);
      expect(segs[1].dayIdx, 1);
      expect(segs[1].label.toUpperCase(), contains('REST'));

      expect(segs[2].weekIdx, 1);
      expect(segs[2].dayIdx, 0);

      expect(segs[3].weekIdx, 1);
      expect(segs[3].dayIdx, 1);
    });

    test('REST DAY produces a segment with that label', () {
      const csv = '''
Week 1,Exercise,Sets,Reps,RPE
DAY 1,,,
,Bench Press,3,8,7-8
REST DAY,,,,
''';
      final segs = CsvSegmenter.segment(csv.trim());
      final restSeg = segs.firstWhere((s) => s.label.toUpperCase().contains('REST'));
      expect(restSeg.weekIdx, 0);
      expect(restSeg.label.toUpperCase(), contains('REST'));
    });

    test('falls back to single segment when no markers found', () {
      const csv = '''Exercise,Sets,Reps
Bench Press,3,8
Squat,4,5
''';
      final segs = CsvSegmenter.segment(csv.trim());
      expect(segs.length, 1);
      expect(segs.first.weekIdx, 0);
      expect(segs.first.dayIdx, 0);
      expect(segs.first.csvLines, contains('Bench Press'));
    });

    test('recognises UPPER / LOWER / PUSH / PULL / LEGS day headers', () {
      const csv = '''
Week 1,,,
UPPER,Exercise,Sets,Reps,RPE
,Bench Press,3,8,7-8
LOWER,Exercise,Sets,Reps,RPE
,Squat,4,5,8-9
''';
      final segs = CsvSegmenter.segment(csv.trim());
      expect(segs.length, 2);
      expect(segs[0].label, 'UPPER');
      expect(segs[1].label, 'LOWER');
    });

    test('handles day markers without preceding week marker', () {
      const csv = '''DAY 1,,,
,Bench Press,3,8,7-8
DAY 2,,,
,Squat,4,5,8-9
''';
      final segs = CsvSegmenter.segment(csv.trim());
      expect(segs.length, 2);
      expect(segs[0].weekIdx, 0);
      expect(segs[0].label, 'DAY 1');
      expect(segs[1].label, 'DAY 2');
    });

    test('exercises that start like a day name stay in their session', () {
      const csv = '''Exercise,Sets,Reps
Bench Press,3,8
Pull-ups,3,8
Push Press,3,5
Lower Back Extension,2,12
''';
      final segments = CsvSegmenter.segment(csv);
      expect(segments, hasLength(1));
      expect(segments.single.csvLines, contains('Bench Press'));

      const days = '''DAY 1,,
Bench Press,3,8
Pull-Up,3,10
DAY 2,,
Squat,3,5
Pull Day,60 min,
Row,3,8
Push A,75 min,
Dips,3x8,
Pull-through,3x12,
UPPER B,2027-01-04,
Row,3,8
PUSH - Overhead focus,,
Press,3,8
Upper Chest Focus,,
Fly,3,8
''';
      expect(CsvSegmenter.segment(days).map((day) => day.label), [
        'DAY 1',
        'DAY 2',
        'Pull Day',
        'Push A',
        'UPPER B',
        'PUSH - Overhead focus',
        'Upper Chest Focus',
      ]);
    });

    List<(int, int, String)> places(String csv) => [
      for (final day in CsvSegmenter.segment(csv))
        (day.weekIdx, day.dayIdx, day.label),
    ];

    test('a title above the first week is not a session', () {
      expect(
        places(
          'Push Pull Legs Program,,\nWeek 1\nDAY 1\nSquat,3,5\n'
          'DAY 2\nRow,3,5\nWeek 2\nDAY 1\nSquat,3,5',
        ),
        [(0, 0, 'DAY 1'), (0, 1, 'DAY 2'), (1, 0, 'DAY 1')],
      );
    });

    test('weeks are counted by their number', () {
      final long = CsvSegmenter.split(
        'Week 1,Day 1,Bench,3,8\nWeek 1,Day 1,Row,3,8\n'
        'Week 1,Day 2,Squat,3,5\nWeek 2,Day 1,Bench,3,9\n'
        'Week 2 is a deload,,',
      );
      expect(long.weeks, 2);
      expect(
        [for (final day in long.days) (day.weekIdx, day.dayIdx)],
        [(0, 0), (0, 1), (1, 0)],
      );
      expect(long.days.first.csvLines, contains('Bench'));
      expect(long.days.first.csvLines, contains('Row'));
      expect(
        places('Week 1 Day 1\nBench,3,8\nWeek 1 Day 2\nSquat,3,5\n'
            'Week 2 Day 1\nBench,3,9'),
        [(0, 0, 'Day 1'), (0, 1, 'Day 2'), (1, 0, 'Day 1')],
      );
      expect(
        CsvSegmenter.split('Week 1 Total\nWeek 1\nDAY 1\nSquat,3,5').weeks,
        1,
      );
      expect(CsvSegmenter.split('Squat,3,5').weeks, 0);
    });

    test('unnumbered weeks and gaps keep days in place', () {
      expect(
        places('Week 1\nDAY 1\na,3,5\nDAY 2\nb,3,5\nDAY 3\nc,3,5\n'
            'Week 2\nDAY 4\na,3,5\nDAY 6\nb,3,5').map((day) => day.$2),
        [0, 1, 2, 0, 1],
      );
      expect(
        places('Week 1\nDAY 1\na,3,5\nDAY 2\nb,3,5\nDAY 3\nc,3,5\n'
            'Week 2\nDAY 1\na,3,5\nDAY 3\nc,3,5\nWeek 3\nREST DAY'),
        [
          (0, 0, 'DAY 1'),
          (0, 1, 'DAY 2'),
          (0, 2, 'DAY 3'),
          (1, 0, 'DAY 1'),
          (1, 2, 'DAY 3'),
          (2, 0, 'REST DAY'),
        ],
      );
      expect(
        places('Week 1\nPUSH\na,3,5\nPULL\nb,3,5\nLEGS\nc,3,5\n'
            'Week 2\nPUSH\na,3,5\nLEGS\nc,3,5').map((day) => day.$2),
        [0, 1, 2, 0, 2],
      );
      expect(
        places('Week 1\nUPPER A\na,3,5\nLOWER A\nb,3,5\n'
            'Week 2\nUPPER B\na,3,5\nLOWER B\nb,3,5').map((day) => day.$2),
        [0, 1, 0, 1],
      );
    });

    test('sets of as many reps or a duration are exercises', () {
      for (final reps in ['AMRAP', '12 reps', '30s']) {
        expect(
          places('DAY 1\nSquat,3,5\nLower Back Extension,3,$reps'),
          [(0, 0, 'DAY 1')],
        );
      }
    });

    List<(int, int)> positions(String csv) => [
      for (final (week, day, _) in places(csv)) (week, day),
    ];

    test('weeks without days accept common ways to write sets', () {
      for (final (first, second) in [
        ('3X8', '4X8'),
        ('3 sets of 8', '4 sets of 8'),
        ('3,8 each', '4,8 each'),
        ('3,max', '4,max'),
        ('3xAMRAP', '4xAMRAP'),
        ('5/3/1', '5/5/5'),
        ('12-10-8', '10-8-6'),
        ('10-15-20', '15/20/25'),
        ('30-30-30', '12-15-20'),
        ('hold', 'BW'),
      ]) {
        final csv = 'Week 1\nSquat,$first\nWeek 2\nSquat,$second';
        expect(positions(csv), [(0, 0), (1, 0)], reason: first);
      }
    });

    test('week rows keep every exercise', () {
      final csv = CsvSegmenter.split(
        'Week 1,Bench,3,8\nWeek 1,Plank,3,max\nWeek 1,Lunge,3,10 each\n'
        'Week 1 Total,9,72\nWeek 2,Bench,3,9\nWeek 2,Plank,,hold',
      );
      expect(csv.weeks, 2);
      expect(csv.days, hasLength(2));
      expect(csv.days.first.csvLines, contains('Plank'));
      expect(csv.days.first.csvLines, contains('Lunge'));
      expect(csv.days.first.csvLines, isNot(contains('Total')));
      expect(csv.days.last.csvLines, contains('Plank'));
    });

    test('a day may list its exercises beside its name', () {
      expect(
        positions(
          'Push A,Bench 3x8,OHP 3x10\nPull A,Row 3x8,Curl 3x12\n'
          'Legs A,Squat 3x5,RDL 3x8',
        ),
        [(0, 0), (0, 1), (0, 2)],
      );
      expect(
        positions(
          'Upper A,Strength 5x5\nBench,5,5\nLower A,Strength 5x5\nSquat,5,5',
        ),
        [(0, 0), (0, 1)],
      );
      expect(positions('DAY 1\nSquat,3,5\nLower Back Extension,3X8'), [
        (0, 0),
      ]);
    });

    test('named days may hold their first exercise', () {
      expect(
        positions(
          'Upper A,Bench Press,3,8\n,Row,3,8\nLower A,Squat,3,5\n,RDL,3,8',
        ),
        [(0, 0), (0, 1)],
      );
      expect(
        positions(
          'Upper A,Bench Press,3,8\nUpper A,Row,3,8\n'
          'Lower A,Squat,3,5\nLower A,RDL,3,8',
        ),
        [(0, 0), (0, 1)],
      );
      expect(
        positions('Push,Bench,3,8\nPush,Dips,3,8\nPull,Row,3,8'),
        [(0, 0), (0, 1)],
      );
    });

    test('named days may say more beside their first exercise', () {
      for (final (push, pull) in [
        ('Push (Chest/Triceps)', 'Pull (Back/Biceps)'),
        ('Push - Chest & Triceps', 'Pull - Back & Biceps'),
        ('Upper (Heavy)', 'Lower (Volume)'),
        ('Upper Body Push', 'Lower Body Quads'),
      ]) {
        final week =
            '$push,Bench,4,8\n,OHP,3,10\n$pull,Row,4,8\n,Curl,3,10\n'
            'Legs,Squat,4,8\n,Leg Curl,3,10\n';
        expect(positions(week), [(0, 0), (0, 1), (0, 2)], reason: push);
        expect(
          positions('Week 1\n${week}Week 2\n$week'),
          [
            for (final week in [0, 1])
              for (final day in [0, 1, 2]) (week, day),
          ],
          reason: push,
        );
      }
      expect(
        positions(
          'Push (Heavy),Bench,4,8\nPull (Heavy),Row,4,8\nLegs,Squat,4,8',
        ),
        [(0, 0), (0, 1), (0, 2)],
      );
      expect(
        positions(
          'Day 1\nLegs Curl Machine,seated,3,10\nUpper Back Row,Cable,3,12',
        ),
        [(0, 0)],
      );
    });

    test('workouts below their own week row stay apart', () {
      for (final (first, second) in [
        ('Week 1 - Upper', 'Week 1 - Lower'),
        ('Week 1,Upper,,', 'Week 1,Lower,,'),
        ('Week 1', 'Week 1'),
        ('Week 1 - Workout A', 'Week 1 - Workout B'),
        ('Week 1 Session 1', 'Week 1 Session 2'),
        ('Week 1 - Workout A,Sets,Reps', 'Week 1 - Workout B,Sets,Reps'),
        ('Week 1,Workout A,,', 'Week 1,Workout B,,'),
        ('Week 1 - Workout A,60 min', 'Week 1 - Workout B,60 min'),
        ('Week 1 - Total Body A', 'Week 1 - Total Body B'),
      ]) {
        final week = '$first\nBench,3,8\n$second\nSquat,3,5\n';
        expect(
          positions('$week${week.replaceAll('Week 1', 'Week 2')}'),
          [(0, 0), (0, 1), (1, 0), (1, 1)],
          reason: first,
        );
      }
      final long = CsvSegmenter.segment(
        'Week 1,Upper A,Bench,3,8\nWeek 1,Upper A,Row,3,8\n'
        'Week 1,Lower A,Squat,3,5\nWeek 1,Lower Back Extension,3,12',
      );
      expect(long.map((day) => day.label), ['Upper A', 'Lower A']);
      expect(long.first.csvLines, contains('Row'));
      expect(long.last.csvLines, contains('Extension'));
      expect(places('Week 1 - Lower volume\nDAY 1\nSquat,3,5'), [
        (0, 0, 'DAY 1'),
      ]);
    });

    test('blocks that each start at week one follow each other', () {
      const block =
          'Week 1\nDAY 1\nSquat,3,5\nDAY 2\nBench,3,5';
      expect(positions('Block A\n$block\nBlock B\n$block'), [
        (0, 0),
        (0, 1),
        (1, 0),
        (1, 1),
      ]);
      expect(
        positions('Week 1\nDAY 1\nSquat,3,5\nWeek 1\nDAY 2\nBench,3,5'),
        [(0, 0), (0, 1)],
      );
    });

    test('week targets below an exercise are read as one table', () {
      const csv =
          'Squat,Sets,Reps\nWeek 1,3,5\nWeek 2,4,5\n'
          'Bench,Sets,Reps\nWeek 1,3,8\nWeek 2,4,8';
      final result = CsvSegmenter.split(csv);
      expect(result.days.single.csvLines, csv);
      expect(result.weeks, 0);
      expect(positions('Week 1,50%\nDAY 1\na,3,5\nWeek 2,60%\nDAY 1\na,3,5'), [
        (0, 0),
        (1, 0),
      ]);
    });

    test('rest days and sessions without amounts stay above week notes', () {
      List<String> labels(String csv) => [
        for (final day in CsvSegmenter.segment(csv)) day.label,
      ];
      expect(
        labels(
          'Push\nBench,3,8\nRest Day\nPull\nRow,3,8\n\nWeek 4 is a deload',
        ),
        ['Push', 'Rest Day', 'Pull'],
      );
      const weeks = 'Week 1: RPE 7\nWeek 2: RPE 8';
      expect(
        labels(
          'Day 1\nSquat,3,5\nRest Day\nDay 2\nBench,3,5\nRest Day\n'
          'Progression\n$weeks',
        ),
        ['Day 1', 'Rest Day', 'Day 2', 'Rest Day'],
      );
      expect(
        labels(
          'Day 1\nSquat,3,5\nDay 2: Cardio\nEasy run\nDay 3\nBench,3,5\n'
          '$weeks',
        ),
        ['Day 1', 'Day 2: Cardio', 'Day 3'],
      );
      expect(
        labels('Push Pull Legs Program\nWeek 1\nPush\nBench,3,8'),
        ['Push'],
      );
    });

    test('a week that repeats another trains its sessions', () {
      const first = 'Day 1\nBench,3,8\nDay 2\nSquat,3,8';
      const third = 'Day 1\nBench,4,8\nDay 2\nSquat,4,8';
      for (final (repeated, bench) in [
        ('Week 2\nSame as week 1', 'Bench,3,8'),
        ('Week 2,Same as week 1,', 'Bench,3,8'),
        ('Week 2: repeat last week +2.5kg', 'Bench,3,8'),
      ]) {
        final days = CsvSegmenter.segment(
          'Week 1\n$first\n$repeated\nWeek 3\n$third\nWeek 4: as week 1',
        );
        expect(
          [for (final day in days) (day.weekIdx, day.dayIdx)],
          [
            for (var week = 0; week < 4; week++)
              for (final day in [0, 1]) (week, day),
          ],
          reason: repeated,
        );
        expect(days[2].csvLines, contains(bench));
        expect(days[6].csvLines, contains('Bench,3,8'));
      }
      expect(
        positions('Week 1\n$first\nWeek 2\nWeek 3\n$third'),
        [(0, 0), (0, 1), (2, 0), (2, 1)],
      );
    });

    test('a repeated week copies the week it names', () {
      const light = 'Day 1\nBench,3,8\nDay 2\nSquat,3,8';
      const heavy = 'Day 1\nBench,5,5\nDay 2\nSquat,5,5';
      List<(int, String)> weeks(String csv) => [
        for (final day in CsvSegmenter.segment(csv))
          (day.weekIdx, day.csvLines.trim().split('\n').last),
      ];
      const lightDays = ['Bench,3,8', 'Squat,3,8'];
      const heavyDays = ['Bench,5,5', 'Squat,5,5'];
      List<(int, String)> expected(List<List<String>> byWeek) => [
        for (final (week, days) in byWeek.indexed)
          for (final day in days) (week, day),
      ];
      for (final row in [
        'Week 2',
        'Week 2 - Heavy',
        'Week 2,Heavy week',
        'Week 2,RPE 9',
        'Week 2,Jan 12',
      ]) {
        for (final note in [
          'Week 3: same as last week',
          'Week 3\nRepeat previous week',
          'Week 3: same as week 2',
        ]) {
          expect(
            weeks('Week 1\n$light\n$row\n$heavy\n$note'),
            expected([lightDays, heavyDays, heavyDays]),
            reason: '$row / $note',
          );
        }
      }
      for (final range in [
        'Week 2-4: same as week 1',
        'Weeks 2-4: same as week 1',
        'Weeks 2 to 4\nSame as week 1',
      ]) {
        expect(
          weeks('Week 1\n$light\n$range'),
          expected(List.filled(4, lightDays)),
          reason: range,
        );
      }
      expect(
        weeks(
          'Week 1\nDay 1\nBench,3,8\nWeek 1\nDay 2\nSquat,3,8\n'
          'Week 2: same as week 1',
        ),
        expected([lightDays, lightDays]),
      );
    });

    test('repeated weeks understand notes, dates, ranges and week rows', () {
      List<String> weeks(String csv) {
        final plan = CsvSegmenter.split(csv);
        return [
          for (var week = 0; week < plan.weeks; week++)
            [
              for (final day in plan.days)
                if (day.weekIdx == week)
                  '${day.dayIdx}:${RegExp(r'(Bench|Squat|Row),\d,\d').allMatches(day.csvLines).map((m) => m[0]).join('+')}',
            ].join(' '),
        ];
      }

      const light = 'Day 1\nBench,3,8\nDay 2\nSquat,3,5';
      const heavy = 'Day 1\nBench,5,5\nDay 2\nSquat,5,3';
      const a = '0:Bench,3,8 1:Squat,3,5';
      const b = '0:Bench,5,5 1:Squat,5,3';
      for (final csv in [
        'Week 1\n$light\nWeek 2\nSame as week 1\nAdd 2.5kg to each lift\n'
            'Week 3\n$heavy',
        'Week 1\n$light\nWeek 2: Same as week 1\n\nPhase 2\nWeek 3\n$heavy',
        'Week 1,Jan 5\n$light\nWeek 2,Jan 12,Same as week 1\n'
            'Week 3,Jan 19\n$heavy',
        'Week 1,70%\n$light\nWeek 2: same as week 1\nWeek 3,80%\n$heavy',
      ]) {
        expect(weeks(csv), [a, a, b], reason: csv);
      }
      for (final range in [
        'Week 3-4: Repeat week 1-2',
        'Weeks 3-4\nRepeat weeks 1 to 2',
      ]) {
        expect(
          weeks('Week 1\n$light\nWeek 2\n$heavy\n$range'),
          [a, b, a, b],
          reason: range,
        );
      }
      for (final day in ['Week 1 Day', 'Week 1 - Day', 'Week 1,Day']) {
        const days = '0:Bench,3,8 1:Squat,3,5 2:Row,3,5';
        expect(
          weeks(
            '$day 1\nBench,3,8\n$day 2\nSquat,3,5\n$day 3\nRow,3,5\n'
            'Week 2: same as week 1',
          ),
          [days, days],
          reason: day,
        );
      }
      expect(
        weeks('Week 1\n$light\nWeek 2\nSame as week 1 but\n$heavy'),
        [a, b],
      );
      for (final note in [
        'Week 2: Same as above',
        'Week 2\nSame as above',
        'Week 2: Repeat',
        'Week 2: Same',
        'Week 2,Same workouts as week 1',
        'Week 2: Same as W1',
        'Week 2: Copy of week 1',
        'Week 2: Build (same as week 1)',
      ]) {
        expect(
          weeks('Week 1\n$light\n$note\nWeek 3\n$heavy'),
          [a, a, b],
          reason: note,
        );
      }
      for (final range in ['Week 2 & 3', 'Weeks 2 and 3', 'Week 2+3']) {
        expect(
          weeks('Week 1\n$light\n$range: same as week 1'),
          [a, a, a],
          reason: range,
        );
      }
      expect(
        weeks('Week 1-2\n$light\nWeek 3-4\n$heavy\nWeek 5: same as week 4'),
        [a, b, b],
      );
      final unclear = CsvSegmenter.split(
        'Week 1\n$light\nWeek 2: Add 2.5kg to every lift\nWeek 3\n$heavy\n'
        'Week 4: Rest\nWeek 5\nWeek 6\n$heavy',
      );
      expect(unclear.unclearWeeks, ['Week 2: Add 2.5kg to every lift']);
      for (final (below, unclear) in [
        ('Add 2.5kg to every lift', ['Week 2: Add 2.5kg to every lift']),
        ('Rest', <String>[]),
        ('\nPhase 2', <String>[]),
      ]) {
        expect(
          CsvSegmenter.split(
            'Week 1\n$light\nWeek 2\n$below\nWeek 3\n$heavy',
          ).unclearWeeks,
          unclear,
          reason: below,
        );
      }
      expect(
        weeks('Week 1-4 (repeat)\n$light\nWeek 5-8 (repeat)\n$heavy'),
        [a, b],
      );
      expect(
        weeks(
          'Week 1\n$light\nWeek 2-4: Same as week 1 but heavy\n$heavy\n'
          'Week 5\n$light',
        ),
        [a, b, a],
      );
      for (final (rows, count) in [
        ('Week 2: same as week 1', 2),
        ('Weeks 2-4: same as week 1', 4),
        ('Week 2: same as week 1\nWeek 3: same as week 1', 3),
      ]) {
        final plan = CsvSegmenter.split('$light\n$rows');
        expect((plan.weeks, plan.isTemplate), (count, true), reason: rows);
      }
      for (final deload in [
        'Week 3 (Deload): same as week 1 at 60%',
        'Week 3 - Deload,Same as week 1',
        'Week 3 - Deload\nSame as week 1',
      ]) {
        expect(
          weeks('Week 1\n$light\nWeek 2\n$heavy\n$deload'),
          [a, b, a],
          reason: deload,
        );
      }
      expect(
        weeks(
          'Week 1\n$light\nWeek 2\n$heavy\n\nProgression\nWeek 1: RPE 7\n'
          'Week 2: Same as week 1 but +5 lb',
        ),
        [a, b],
      );
      expect(
        weeks(
          'Week 1\n$light\nPhase 2\nWeek 1\n$heavy\nWeek 2: same as week 1',
        ),
        [a, b, b],
      );
      expect(weeks('Week 1-4\n$light\nWeek 5-8: same as weeks 1-4'), [a, a]);
      expect(
        weeks('Week 1 - 70%\n$light\nWeek 2-4: same as week 1'),
        [a, a, a, a],
      );
      expect(
        weeks(
          'Week 1-2\n$light\nWeek 3-4\n$heavy\nWeek 5-6: same as week 1-2\n'
          'Week 7-8: same as week 3-4',
        ),
        [a, b, a, b],
      );
    });

    test('a date or note beside the day in a week row adds no day', () {
      for (final note in ['January 5', 'Jan 5', '5 Jan', '5th January', 'Gym']) {
        for (final day in ['Monday', 'Day 1']) {
          expect(
            places(
              'Week 1,$day,$note\nPush,,\nBench,3,8\nPull,,\nRow,3,8\n'
              'Week 2,$day,$note\nPush,,\nBench,3,8\nPull,,\nRow,3,8',
            ),
            [
              for (final week in [0, 1]) ...[
                (week, 0, 'Push'),
                (week, 1, 'Pull'),
              ],
            ],
            reason: '$day $note',
          );
        }
      }
      expect(
        positions('Day 1\nDecline 3x8\nDay 2\nMarch 3x20'),
        [(0, 0), (0, 1)],
      );
    });

    test('semicolons and tabs separate cells like commas', () {
      const table =
          'Week,Day,Exercise,Sets,Reps,Weight\n'
          'Week 1,Day 1,Bench,3,8,100\nWeek 1,Day 1,Row,3,8,80\n'
          'Week 1,Day 2,Squat,3,5,140\nWeek 2,Day 1,Bench,3,8,105\n'
          'Week 2,Day 1,Row,3,8,82\nWeek 2,Day 2,Squat,3,5,145';
      final expected = positions(table);
      expect(expected, [(0, 0), (0, 1), (1, 0), (1, 1)]);
      for (final separator in [';', '\t']) {
        final other = table.replaceAll(',', separator);
        expect(positions(other), expected);
        expect(positions(other.replaceAll('\n', '\r\n')), expected);
        final decimals = CsvSegmenter.segment(
          other.replaceAll('105', '102,5'),
        );
        expect(
          [for (final day in decimals) (day.weekIdx, day.dayIdx)],
          expected,
        );
        expect(decimals[2].csvLines, contains('Bench,3,8,102.5'));
      }
      const notes = 'Day 1\nBench,3,8\nWarm up; stretch; breathe\nRow,3,8';
      expect(CsvSegmenter.segment(notes).single.csvLines, notes);
    });

    test('a schedule above the weeks is not a week of its own', () {
      for (final [first, second] in [
        ['Upper,Mon,60 min', 'Lower,Wed,60 min'],
        ['Upper,12 sets', 'Lower,10 sets'],
      ]) {
        final plan = CsvSegmenter.split(
          '$first\n$second\n\nWeek 1\nUpper\nBench,3,8\nLower\nSquat,3,8\n'
          'Week 2\nUpper\nBench,3,9\nLower\nSquat,3,9',
        );
        expect(plan.weeks, 2, reason: first);
        expect(
          [for (final day in plan.days) (day.weekIdx, day.dayIdx)],
          [(0, 0), (0, 1), (1, 0), (1, 1)],
          reason: first,
        );
      }
    });

    test('a session in a week row counts without sets or reps', () {
      expect(
        positions(
          'Week,Day,Exercise,Sets,Reps\n'
          'Week 1,Day 1,Easy run,,\n,Day 2,Squat,3,5\n,,Bench,3,5\n'
          'Week 2,Day 1,Easy run,,\n,Day 2,Squat,3,5\n,,Bench,3,5',
        ),
        [(0, 0), (0, 1), (1, 0), (1, 1)],
      );
      expect(
        positions(
          'Week 1,Day 1,Heavy Squats\n,Day 2,Bench and Row\n,Day 3,Deadlift',
        ),
        [(0, 0), (0, 1), (0, 2)],
      );
      expect(
        positions('Week 1,Upper,Exercise,Sets\nUpper\nBench,3,8'),
        [(0, 0)],
      );
    });

    test('a table or warm-up beside a plan does not merge its days', () {
      const maxes = 'Lift,Current Max,Goal Max\nSquat,140,150\nBench,100,110';
      const warmUp = 'Warm Up\nRowing,1,5 min\nBird Dog,2,10';
      const volume = 'Muscle,Week 1,Week 2\nQuads,12,14';
      const week = 'Day 1\nSquat,3,5\nBench,3,5\nDay 2\nRow,3,5';
      for (final above in [maxes, warmUp, volume]) {
        expect(
          positions('$above\nWeek 1\n$week\nWeek 2\n$week'),
          [(0, 0), (0, 1), (1, 0), (1, 1)],
          reason: above,
        );
      }
      expect(positions('$maxes\n$week'), [(0, 0), (0, 1)]);
      expect(
        positions('Week 1\nWarm-up: bike,1,10 min\n$week\nWeek 2\n$week'),
        [(0, 0), (0, 1), (1, 0), (1, 1)],
      );
    });

    test('a session whose header is unclear is not lost', () {
      for (final table in [
        '1,Day 1,Bench,3,8\n,,OHP,3,8\n,Day 2,Squat,3,8\n,,RDL,3,8\n'
            '2,Day 1,Bench,3,8\n,,OHP,3,8\n,Day 2,Squat,3,8\n,,RDL,3,8',
        'Hypertrophy,Week 1,Day 1,Bench,3,8\n,,,OHP,3,8\n,,Day 2,Squat,3,8',
        '1/5/2026,Week 1,Day 1,Bench,3,8\n,,,OHP,3,8\n'
            '1/7/2026,,Day 2,Squat,3,8',
        'Base,1,Day 1,Bench,3,8\n,,,OHP,3,8\n,,Day 2,Squat,3,8',
        'Day 1\nWeek 1,Bench,3,8\nDay 2\nWeek 1,Squat,3,8',
        'Monday\nBench,3,8\nRest Day\nWednesday\nSquat,3,8',
      ]) {
        final sent = CsvSegmenter.segment(
          table,
        ).map((day) => day.csvLines).join('\n');
        for (final row in table.split('\n')) {
          expect(sent, contains(row));
        }
      }
    });

    test('named days with a remark may number their exercises', () {
      const days =
          'Push (Chest),1,Bench,3,8\n,2,OHP,3,8\n'
          'Pull (Back),1,Row,3,8\n,2,Curl,3,8\n';
      expect(positions('Day,#,Exercise,Sets,Reps\n$days'), [(0, 0), (0, 1)]);
      expect(
        positions('Week 1\n${days}Week 2\n$days'),
        [(0, 0), (0, 1), (1, 0), (1, 1)],
      );
    });

    test('merged exercise cells beside a week or day column stay whole', () {
      const weeks = [
        'Week 1,3,8,',
        'Week 2,3,9,',
        'Week 3,4,8,',
        'Week 4,2,8,Deload',
      ];
      for (final table in [
        'Exercise,Week,Sets,Reps,Notes\n'
            '${[for (final name in ['Squat', 'Bench', 'Row']) '$name,${weeks.join('\n,')}'].join('\n')}',
        'Bench,Week 1,3,8\n,Week 2,3,9\nRow,Week 1,3,8\n,Week 2,3,9',
        'Exercise,Day,Sets,Reps\nSquat,Day 1,3,5\n,Day 3,3,8\n'
            'Bench,Day 1,3,5\n,Day 2,3,8',
      ]) {
        expect(CsvSegmenter.segment(table).single.csvLines, table);
      }
    });

    test('merged week and day cells still separate days', () {
      expect(
        positions(
          'Week 1,Day 1,Bench,3,8\n,,Row,3,8\n,Day 2,Squat,3,5\n'
          'Week 2,Day 1,Bench,3,8\n,Day 2,Squat,3,5',
        ),
        [(0, 0), (0, 1), (1, 0), (1, 1)],
      );
      expect(
        positions('DAY 1\nSquat,3,5\n,Day 1,Day 2,Day 3'),
        [(0, 0)],
      );
    });

    test('notes after a blank cell are not headers', () {
      const days = 'DAY 1\nSquat,3,5\nNOTE\nRow,3,8\nDAY 2\nBench,3,5';
      for (final note in [
        ',,,Week 4 is a deload',
        ',Week 2: add 5 lb',
        ',Day 2 should feel easier',
        ',Day 2 - legs may be sore',
        ',Day 2: go lighter',
        ',Week 2: Lower the reps',
        ',Week 2 - deload',
        ',Day 2 - optional',
      ]) {
        final result = CsvSegmenter.split(
          'Week 1\n${days.replaceAll('NOTE', note)}',
        );
        expect(result.weeks, 1, reason: note);
        expect(result.days, hasLength(2), reason: note);
        expect(result.days.first.csvLines, contains('Row'), reason: note);
      }
    });

    test('exercise and sets may share a cell', () {
      for (final sets in [
        '5 @ 80%',
        '8/8/8',
        '100kg x 5',
        '5 reps',
        '5 5 5',
      ]) {
        expect(
          positions('Week 1\nSquat $sets\nWeek 2\nSquat $sets'),
          [(0, 0), (1, 0)],
          reason: sets,
        );
      }
    });

    test('numbers in a week row do not hide the week', () {
      for (final row in [
        'Week 1,1/5/2026,1/11/2026\nSquat,3,5',
        'Week 1,70%,5x5\nSquat,100kg\nBench,80kg',
        'Week 1\nSquat,3,5\nWeek 1 volume,3,15',
      ]) {
        final result = CsvSegmenter.split(
          '$row\n${row.replaceAll('Week 1', 'Week 2')}',
        );
        expect(result.weeks, 2, reason: row);
        expect(result.days, hasLength(2), reason: row);
      }
    });

    test('days named after a blank cell are separate', () {
      for (final (first, second) in [
        ('Day 1 - Chest & Back', 'Day 2 - Legs'),
        ('Day 1 Upper', 'Day 2 Lower'),
        ('Day 1: Monday', 'Day 2: Thursday'),
        ('Day 1 - Chest/Shoulders/Triceps', 'Day 2 - Legs'),
        ('Day 1 - Squat & Bench Focus', 'Day 2 Chest'),
        ('Day 1 - Push (heavy)', 'Day 2 - Pull (light)'),
      ]) {
        final days = CsvSegmenter.segment(
          ',$first,,\n,Bench,3,8\n,$second,,\n,Squat,3,5',
        );
        expect(days, hasLength(2), reason: first);
        expect(days.first.csvLines, contains('Bench'), reason: first);
      }
    });

    test('an exercise table may show a maximum beside each name', () {
      const csv =
          'Squat,1RM 140\nWeek 1,3,5\nWeek 2,4,5\n'
          'Bench,1RM 100\nWeek 1,3,8\nWeek 2,4,8';
      expect(CsvSegmenter.segment(csv).single.csvLines, csv);
    });

    test('a workout without numbers is kept', () {
      final days = CsvSegmenter.segment(
        'Week 1 - Workout A\nBench,3,8\n'
        'Week 1 - Workout B\nPlank,hold\nDips,BW',
      );
      expect(days, hasLength(2));
      expect(days.last.csvLines, contains('Plank'));
    });

    test('exercises without numbers stay in their week rows', () {
      final day = CsvSegmenter.segment(
        'Week 1,Bench,3,8\nWeek 1,Plank,,\nWeek 1,Squat,3,5',
      ).single;
      expect(day.csvLines, contains('Plank'));
      expect(day.csvLines, contains('Squat'));
    });

    test('a remark in the middle of a week does not split it', () {
      for (final remark in [
        'continued',
        '- felt good',
        ',Legs should be sore',
        ',Rest 2 min between sets',
      ]) {
        expect(
          positions('Week 1\nBench,3,8\nWeek 1 $remark\nSquat,3,5'),
          [(0, 0)],
          reason: remark,
        );
      }
    });

    test('a dated title is not a session', () {
      expect(
        places('Upper Lower Program,1/5/26\nWeek 1\nDAY 1\nSquat,3,5'),
        [(0, 0, 'DAY 1')],
      );
    });

    test('a day header may hold a date and a duration', () {
      expect(
        positions(
          'Upper A,1/5/2026,60 min\nBench,3,8\n'
          'Lower A,1/6/2026,60 min\nSquat,3,5',
        ),
        [(0, 0), (0, 1)],
      );
    });

    test('day headers replace a day named only in the week row', () {
      for (final header in ['Week 1 - Full Body', 'Week 1,Mon,Wed,Fri']) {
        expect(
          places('$header\nDAY 1\nSquat,3,5\nDAY 2\nBench,3,5'),
          [(0, 0, 'DAY 1'), (0, 1, 'DAY 2')],
          reason: header,
        );
      }
    });

    test('a week can hold three workouts below its own rows', () {
      const week =
          'Week 1\nBench,3,8\nWeek 1 - Workout B\nSquat,3,5\n'
          'Week 1 - Workout C\nRow,3,8\nWeek 1 - felt good\n';
      expect(
        positions('$week${week.replaceAll('Week 1', 'Week 2')}'),
        [(0, 0), (0, 1), (0, 2), (1, 0), (1, 1), (1, 2)],
      );
    });

    test('a rest day in a week row stays before the next day', () {
      for (final rest in ['Week 1,Day 1,Rest', 'Week 1 Day 1 (Rest)']) {
        expect(
          positions('$rest\nDay 2\nSquat,3,5'),
          [(0, 0), (0, 1)],
          reason: rest,
        );
      }
    });

    test('a workout without numbers stays before the next day', () {
      final days = CsvSegmenter.segment(
        'Week 1,Day 1\nPlank,hold\nDips,BW\nDay 2\nSquat,3,5',
      );
      expect(days, hasLength(2));
      expect(days.first.csvLines, contains('Plank'));
    });

    test('a day header right after a workout name takes its place', () {
      expect(
        places('Week 1\nBench,3,8\nWeek 1 - Workout B\nDAY 2\nSquat,3,5')
            .map((day) => day.$2),
        [0, 1],
      );
    });

    test('weekday names give days their place in the week', () {
      const week =
          'Week 1,Mon\nBench,3,8\nWeek 1,Thursday\nSquat,3,5\n';
      expect(
        positions(
          '$week${week.replaceAll('Week 1', 'Week 2')}Week 3,Thursday\nSquat,3,5',
        ),
        [(0, 0), (0, 3), (1, 0), (1, 3), (2, 3)],
      );
    });

    test('two sessions on one weekday stay separate', () {
      expect(
        positions('Week 1,Monday A,Bench,3,8\nWeek 1,Monday B,Squat,3,5'),
        [(0, 0), (0, 1)],
      );
    });

    test('exercise names may start like an amount', () {
      for (final name in [
        'Bodyweight Squat',
        'BW Lunges',
        'Hold and Press',
        '45 Degree Leg Press',
        '1-Arm Row',
      ]) {
        expect(
          positions('Week 1\n$name,3,10\nWeek 2\nBench,3,8'),
          [(0, 0), (1, 0)],
          reason: name,
        );
      }
    });

    test('day names in week rows ignore case', () {
      final result = CsvSegmenter.split(
        'Week 1,Day 1,Bench,3,8\nWeek 1,DAY 1,Row,3,8',
      );
      expect(result.weeks, 1);
      expect(result.days.single.csvLines, contains('Row'));
    });

    test('a note at the end of a week is not a workout', () {
      expect(
        positions('Week 1\nSquat,3,5\nWeek 1 - felt good\nWeek 2\nSquat,3,5'),
        [(0, 0), (1, 0)],
      );
    });

    test('a note in a week without days is not a session', () {
      final csv = CsvSegmenter.split(
        'Week 1\nSquat,3,5\nWeek 2\nDeload: rest for 7 days',
      );
      expect(csv.days, hasLength(1));
      expect(csv.weeks, 2);
    });

    test('weeks without day headers each become one session', () {
      final segments = CsvSegmenter.segment(
        'Exercise,Sets,Reps\n'
        'Week 1\nSquat,3,5\nWeek 2\nExercise,Sets,Reps\n'
        'Week 3\nExercise,Sets,Reps\nSquat,4,5\n'
        'Week 4\nExercise,Sets,Reps\nDAY 1\nBench,3,5',
      );
      expect(
        [
          for (final segment in segments)
            (segment.weekIdx, segment.dayIdx, segment.csvLines),
        ],
        [
          (0, 0, 'Squat,3,5'),
          (2, 0, 'Exercise,Sets,Reps\nSquat,4,5'),
          (3, 0, 'DAY 1\nBench,3,5'),
        ],
      );
    });

    test('numbered days keep their place in weeks that leave some out', () {
      List<List<(String, int)>> weeks(List<List<String>> labels) {
        final segments = CsvSegmenter.segment([
          for (final week in labels) ...[
            'Week ${labels.indexOf(week) + 1}',
            for (final label in week) '$label\nSquat,3,5',
          ],
        ].join('\n'));
        return [
          for (var week = 0; week < labels.length; week++)
            [
              for (final segment in segments)
                if (segment.weekIdx == week) (segment.label, segment.dayIdx),
            ],
        ];
      }

      expect(
        weeks([
          ['DAY 1', 'REST DAY', 'DAY 3'],
          ['DAY 1', 'DAY 2', 'DAY 3'],
          ['DAY 3'],
        ]),
        [
          [('DAY 1', 0), ('REST DAY', 1), ('DAY 3', 3)],
          [('DAY 1', 0), ('DAY 2', 2), ('DAY 3', 3)],
          [('DAY 3', 3)],
        ],
      );
      expect(
        weeks([
          ['DAY 1', 'DAY 2', 'DAY 1'],
          ['PUSH', 'PULL'],
        ]),
        [
          [('DAY 1', 0), ('DAY 2', 1), ('DAY 1', 2)],
          [('PUSH', 0), ('PULL', 1)],
        ],
      );
      expect(
        weeks([
          ['DAY 1', 'DAY 2'],
          ['PUSH', 'PULL'],
        ]),
        [
          [('DAY 1', 0), ('DAY 2', 1)],
          [('PUSH', 0), ('PULL', 1)],
        ],
      );
      expect(
        weeks([
          ['DAY 1', 'DAY 2'],
          ['DAY 8', 'DAY 9'],
        ]),
        [
          [('DAY 1', 0), ('DAY 2', 1)],
          [('DAY 8', 0), ('DAY 9', 1)],
        ],
      );
      expect(
        weeks([
          ['DAY 1', 'DAY 2'],
          ['DAY 3', 'DAY 4'],
        ]),
        [
          [('DAY 1', 0), ('DAY 2', 1)],
          [('DAY 3', 0), ('DAY 4', 1)],
        ],
      );
      expect(
        weeks([
          ['DAY 3'],
          ['DAY 1'],
        ]),
        [
          [('DAY 3', 1)],
          [('DAY 1', 0)],
        ],
      );
      expect(
        weeks([
          ['DAY 1'],
          ['DAY 3'],
        ]),
        [
          [('DAY 1', 0)],
          [('DAY 3', 1)],
        ],
      );
      final rests = weeks([
        ['DAY 1', 'REST DAY', 'DAY 2', 'REST DAY', 'DAY 3', 'REST DAY', 'REST DAY'],
        ['DAY 1', 'DAY 2', 'REST DAY', 'REST DAY', 'DAY 3', 'REST DAY', 'REST DAY'],
      ]);
      for (final week in rests) {
        expect(week.map((day) => day.$2), [0, 1, 2, 3, 4, 5, 6]);
      }
    });

    test('a list of used week numbers after the plan adds no weeks', () {
      const plan = 'Week 1\nDay 1\nBench,3,8\nWeek 2\nDay 1\nBench,3,9';
      for (final list in [
        'Notes\nWeek 1: RPE 7\nWeek 2: RPE 8',
        'Volume\nWeek 1,24,2400\nWeek 2,27,2700',
      ]) {
        final result = CsvSegmenter.split('$plan\n$list');
        expect(result.weeks, 2, reason: list);
        expect(result.days, hasLength(2), reason: list);
      }
      expect(CsvSegmenter.split('$plan\nWeek 3: Deload').weeks, 3);
      expect(
        CsvSegmenter.split('$plan\nWeek 1: RPE 7\nWeek 3: Deload').weeks,
        3,
      );
      expect(
        CsvSegmenter.split('$plan\nWeek 3: Deload\n$plan\nWeek 3: Deload')
            .weeks,
        6,
      );
    });

    test('a list of weeks above the days makes them a template', () {
      const days = 'Day 1\nBench,3,8\nDay 2\nSquat,3,5';
      for (final list in [
        'Week 1: RPE 7\nWeek 2: RPE 8\nWeek 3: RPE 9\nWeek 4: Deload',
        'Week,Load\nWeek 1,70%\nWeek 2,75%\nWeek 3,80%\nWeek 4,60%\n',
      ]) {
        final result = CsvSegmenter.split('$list\n$days');
        expect(result.isTemplate, isTrue, reason: list);
        expect(result.weeks, 4, reason: list);
        expect(
          [for (final day in result.days) (day.weekIdx, day.dayIdx)],
          [(0, 0), (0, 1)],
          reason: list,
        );
      }
    });

    test('weeks before the first session may be empty', () {
      const days = 'Day 1\nBench,3,8\nDay 2\nSquat,3,5';
      for (final weeks in [
        'Week 1: Rest\nWeek 2: Build\n$days',
        'Week 1: Off\nWeek 2: Build\n$days',
        'Week 1\nREST DAY\nWeek 2: Build\n$days',
        'Week 1\n\nWeek 2\n$days',
        'Week 1: Travel\nNo training\nWeek 2: Build\n$days',
        'Week 1: Travel\nWeek 2,Day 1,Bench,3,8\nWeek 2,Day 2,Squat,3,5',
      ]) {
        final result = CsvSegmenter.split(weeks);
        expect(result.isTemplate, isFalse, reason: weeks);
        expect(result.weeks, 2, reason: weeks);
        expect(result.days.last.weekIdx, 1, reason: weeks);
      }
    });

    test('week targets below the exercises of named days keep every day', () {
      const first = 'Day 1,Sets,Reps\nSquat,,\nWeek 1,3,5\nWeek 2,4,5';
      const second = 'Day 2,Sets,Reps\nBench,,\nWeek 1,3,8\nWeek 2,4,8';
      final days = CsvSegmenter.segment('$first\n$second');
      expect(days.map((day) => day.csvLines), [first, second]);
      expect(
        places(
          'Push Pull Program\n$first\nREST DAY,,\nPull\nCardio\n$second',
        ),
        [
          (0, 0, 'Day 1'),
          (0, 1, 'REST DAY'),
          (0, 2, 'Pull'),
          (0, 3, 'Day 2'),
        ],
      );
    });

    test('targets beside the week apply to the days below it', () {
      for (final title in ['', 'Push Pull Program\n']) {
        expect(
          positions(
            '${title}Week 1,3,5\nDay 1\nSquat\nDay 2\nBench\n'
            'Week 2,4,5\nDay 1\nSquat\nDay 2\nBench',
          ),
          [(0, 0), (0, 1), (1, 0), (1, 1)],
        );
      }
    });

    const notesByWeek = [
      ('Week 1,70%,RPE 7', 'Week 2,75%,RPE 8'),
      ('Week 1,3x8,RPE 7', 'Week 2,3x8,@RPE 8'),
      ('Week 1,12 sets,Moderate', 'Week 2,14 sets,Hard'),
      ('Week 1,20 min,Bike', 'Week 2,25 min,Bike'),
      ('Week 1,Volume,12 sets', 'Week 2,Strength,10 sets'),
      ('Week 1: RPE 7, stop 3 reps short', 'Week 2: RPE 8, 1 rep short'),
    ];
    List<(int, int, String)> days(List<RawDaySegment> segments) => [
      for (final day in segments) (day.weekIdx, day.dayIdx, day.label),
    ];

    test('week notes below days without weeks train them every week', () {
      const plan = 'Day 1\nBench,3,8\nDay 2\nSquat,3,5';
      for (final (first, second) in [
        ...notesByWeek,
        ('Week 1: RPE 7', 'Week 2: Deload'),
      ]) {
        final result = CsvSegmenter.split('$plan\nProgression\n$first\n$second');
        expect(
          days(result.days),
          [(0, 0, 'Day 1'), (0, 1, 'Day 2')],
          reason: first,
        );
        expect(result.isTemplate, isTrue, reason: first);
        expect(result.weeks, 2, reason: first);
      }
      for (final note in ['Week 2: Deload', 'Week 1: RPE 7\n\nWeek 2: RPE 8']) {
        final result = CsvSegmenter.split('$plan\n$note');
        expect(result.isTemplate, isFalse, reason: note);
        expect(result.weeks, 1, reason: note);
      }
    });

    test('week notes around a plan add no weeks or sessions', () {
      for (final plan in [
        'Week 1\nDay 1\nBench,3,8\nDay 2\nSquat,3,5\n'
            'Week 2\nDay 1\nBench,3,9\nDay 2\nSquat,3,6',
        'Week 1\nBench,3,8\nSquat,3,5\nWeek 2\nBench,3,9\nSquat,3,6',
        'Week 1,Day 1,Bench,3,8\nWeek 1,Day 2,Squat,3,5\n'
            'Week 2,Day 1,Bench,3,9\nWeek 2,Day 2,Squat,3,6',
      ]) {
        final expected = CsvSegmenter.split(plan);
        for (final (first, second) in notesByWeek) {
          for (final csv in [
            '$plan\nProgression\n$first\n$second',
            'Progression\n$first\n$second\n\n$plan',
          ]) {
            final result = CsvSegmenter.split(csv);
            expect(days(result.days), days(expected.days), reason: csv);
            expect(result.weeks, 2, reason: csv);
          }
        }
      }
    });

    test('week notes may go on after the last week of the plan', () {
      final result = CsvSegmenter.split(
        'Week 1\nDay 1\nBench,3,8\nWeek 2\nDay 1\nBench,3,9\nVolume\n'
        'Week 1,Chest,10 sets\nWeek 2,Chest,12 sets\nWeek 3,Chest,14 sets',
      );
      expect(days(result.days), [(0, 0, 'Day 1'), (1, 0, 'Day 1')]);
      expect(result.weeks, 3);
    });

    test('week rows with an exercise stay sessions', () {
      expect(
        positions(
          'Week 1,Bench,3,8\n,Squat,3,5\nWeek 2,Bench,3,8\nWeek 3,Rest\n'
          'Week 4,Bench,3,8',
        ),
        [(0, 0), (1, 0), (2, 0), (3, 0)],
      );
    });

    test('days without a week come before the weeks below them', () {
      expect(
        positions('Day 1\nBench,3,8\nWeek 2\nDay 1\nBench,3,9'),
        [(0, 0), (1, 0)],
      );
      expect(
        positions('Upper Lower Program\n4 days,60 min\nWeek 1\nDay 1\nBench,3,8'),
        [(0, 0)],
      );
    });

    test('week targets below exercises may hold a word or follow a maximum', () {
      for (final (max, word) in [('', ',Easy'), (',1RM 140', '')]) {
        final targets = 'Week 1,3,5$word\nWeek 2,4,5$word';
        final first = 'Day 1\nSquat$max\n$targets';
        final second = 'Day 2\nBench$max\n$targets';
        expect(
          CsvSegmenter.segment('$first\n$second').map((day) => day.csvLines),
          [first, second],
          reason: '$max$word',
        );
      }
    });

    test('week targets may hold an effort', () {
      for (final effort in ['RPE 7', 'RPE7', 'RIR 2', '@RPE 8', 'RPE 7-8']) {
        final targets = 'Week 1,3x8,$effort\nWeek 2,3x9,$effort';
        final first = 'Day 1\nBench\n$targets\nRow\n$targets';
        final second = 'Day 2\nSquat\n$targets';
        expect(
          CsvSegmenter.segment('$first\n$second').map((day) => day.csvLines),
          [first, second],
          reason: effort,
        );
      }
    });
  });
}
