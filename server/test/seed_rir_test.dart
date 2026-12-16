import 'package:drift/native.dart';
import 'package:strength_guru_core/db/database.dart';
import 'package:strength_guru_core/seed/seeder.dart';
import 'package:test/test.dart';

void main() {
  test(
    'starter plan separates accessory effort from compound progression',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await Seeder.seedIfEmpty(db);

      final names = {
        for (final e in await db.select(db.exercises).get()) e.id: e.name,
      };
      final slots = {
        for (final s in await db.select(db.exerciseSlots).get())
          s.id: names[s.exerciseId],
      };
      final targets = {
        for (final t in await db.select(db.weekTargets).get())
          (slots[t.slotId], t.weekIdx): t.rir,
      };

      for (final week in [-1, 0, 2, 7]) {
        expect(targets[('Cable Chest Flyes', week)], [1, 1, 0]);
        expect(targets[('Quad Extensions', week)], [1, 0]);
      }
      expect(targets[('Dips', 0)], [2, 2, 2, 2]);
      expect(targets[('Dips', 2)], [1, 1, 1, 1]);
      for (final week in [3, 8]) {
        expect(targets[('Cable Chest Flyes', week)], [4, 4, 4]);
        expect(targets[('Dips', week)], [4, 4, 4, 4]);
      }
    },
  );
}
