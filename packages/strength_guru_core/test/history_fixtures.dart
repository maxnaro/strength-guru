const hevyHeader =
    '"title","start_time","end_time","description","exercise_title",'
    '"superset_id","exercise_notes","set_index","set_type","weight_kg","reps",'
    '"distance_km","duration_seconds","rpe"';

String _hevy(String start, String exercise, String values) =>
    '"Session","$start","$start","","$exercise",,"",$values';

final hevyExport = [
  hevyHeader,
  _hevy('2 Jan 2026, 08:00', 'Bench Press (Barbell)', '0,"normal",70,5,,,'),
  _hevy('28 Mar 2025, 19:00', 'Bench Press (Barbell)', '0,"normal",50,12,,,'),
  _hevy('28 Mar 2025, 17:29', 'Bench Press (Barbell)', '0,"warmup",40,10,,,'),
  _hevy('28 Mar 2025, 17:29', 'Bench Press (Barbell)', '1,"normal",62.5,8,,,8'),
  _hevy(
    '28 Mar 2025, 17:29',
    'Bench Press (Barbell)',
    '2,"normal",62.5,7,,,8.5',
  ),
  _hevy('28 Mar 2025, 17:29', 'Bench Press (Barbell)', '3,"failure",60,6,,,10'),
  _hevy('28 Mar 2025, 17:29', 'Plank', '0,"normal",,,,45,'),
  _hevy('28 Mar 2025, 17:29', 'Pull Up', '0,"normal",,9,,,'),
].join('\n');

const strongHeader =
    'Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,'
    'Seconds,Notes,Workout Notes,RPE';

final strongExport =
    '\uFEFF${[strongHeader, '2025-04-01 18:05:00,"Upper, A",1h 5m,"Bench Press (Barbell)",W,95,5,0,0,"","",', '2025-04-01 18:05:00,"Upper, A",1h 5m,"Bench Press (Barbell)",1,135,5,0,0,"Paused, ""slow""\r\nsecond line","",8', '2025-04-01 18:05:00,"Upper, A",1h 5m,"Bench Press (Barbell)",Rest Timer,0,0,0,120,"","",', '2025-04-01 18:05:00,"Upper, A",1h 5m,"Bench Press (Barbell)",Note,,,,,"Elbows in","",', '2025-04-01 18:05:00,"Upper, A",1h 5m,"Bench Press (Barbell)",D,225,3,0,0,"","",', '2025-04-01 18:05:00,"Upper, A",1h 5m,"Running (Treadmill)",1,0,0,3,1200,"","",'].join('\r\n')}\r\n';

const strongSemicolonExport =
    'Date;Workout Name;Exercise Name;Set Order;Weight;Weight Unit;Reps;RPE\n'
    '2025-04-02 07:00:00;Legs;Squat (Barbell);1;102,5;kg;5;7,5\n'
    '2025-04-02 07:00:00;Legs;Squat (Barbell);F;220;lbs;4;\n';
