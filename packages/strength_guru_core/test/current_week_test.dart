import 'package:drift/native.dart';
import 'package:strength_guru_core/db/database.dart';
import 'package:strength_guru_core/db/queries.dart';
import 'package:strength_guru_core/sync/protocol.dart';
import 'package:test/test.dart';

void main() {
  late AppDatabase db;
  late Mesocycle meso;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    meso = await db.createMeso('Block');
  });
  tearDown(() => db.close());

  Future<DateTime> startDate() async =>
      (await db.select(db.mesocycles).getSingle()).startDate;

  test('the start of the block comes from the date on this device', () async {
    late Map<String, dynamic> sent;
    db.mutationDispatcher = (_, payload) async => sent = payload;
    await db.setMesoCurrentWeek(meso.id, 2);
    db.mutationDispatcher = null;
    final start = DateTime.parse(sent['startDate'] as String).toLocal();
    final now = DateTime.now();
    expect(
      start,
      DateTime(now.year, now.month, now.day - 14 - now.weekday + 1, 12),
    );
  });

  test('the server stores the date it is given', () async {
    await executeCommand(db, 'setMesoCurrentWeek', {
      'id': meso.id,
      'targetWeekIdx': 2,
      'startDate': '2026-11-30T17:00:00.000Z',
    });
    expect((await startDate()).toUtc(), DateTime.utc(2026, 11, 30, 17));
    await expectLater(
      executeCommand(db, 'setMesoCurrentWeek', {
        'id': meso.id,
        'targetWeekIdx': 2,
        'startDate': 'yesterday',
      }),
      throwsA(isA<ProtocolException>()),
    );
  });

  test('an older app without a date still sets the week', () async {
    await executeCommand(db, 'setMesoCurrentWeek', {
      'id': meso.id,
      'targetWeekIdx': 0,
    });
    expect((await startDate()).weekday, DateTime.monday);
  });
}
