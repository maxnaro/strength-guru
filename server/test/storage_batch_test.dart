import 'package:drift/native.dart';
import 'package:strength_guru_core/db/database.dart';
import 'package:strength_guru_core/db/queries.dart';
import 'package:strength_guru_core/sync/storage.dart';
import 'package:test/test.dart';

void main() {
  test(
    'raw batch preserves layout and write order and rejects bad rows',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.batch(
        (batch) => upsertRawRows(db, batch, 'settings', [
          {'key': 'alpha', 'value': 'first'},
          {'value': 'last', 'key': 'alpha'},
          {'key': 'beta', 'value': 'different'},
        ]),
      );
      expect(await db.getSetting('alpha'), 'last');
      expect(await db.getSetting('beta'), 'different');

      await expectLater(
        db.batch(
          (batch) => upsertRawRows(db, batch, 'settings', [
            {'key': 'alpha', 'value': 'uncommitted'},
            {'key': 'gamma', 'malformed': 'bad column'},
          ]),
        ),
        throwsArgumentError,
      );
      expect(await db.getSetting('alpha'), 'last');
      expect(await db.getSetting('gamma'), isNull);
    },
  );
}
