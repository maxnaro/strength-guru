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
            'Week 1',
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
  });
}
