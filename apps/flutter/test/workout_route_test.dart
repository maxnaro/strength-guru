import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/models/workout_route.dart';
import 'package:strength_guru/providers.dart';

void main() {
  test('reopening a session clears the selected day and set', () {
    const today = DayKey('active', 2, 4);
    final previous = WorkoutRoute(Uri.parse('/?meso=old&w=0&d=1&set=row:2'));
    final reopened = WorkoutRoute(previous.reopenDestination!);
    expect(reopened.mesoId, isNull);
    expect(reopened.day('active', 5, today), today);
    expect(reopened.set, isNull);
    expect(reopened.day('active', 5, null), isNull);
  });

  test('reopening other screens preserves their routes', () {
    for (final path in [
      '/plan',
      '/profile',
      '/progress',
      '/settings/invitations',
      '/guide',
      '/swap',
    ]) {
      expect(WorkoutRoute(Uri.parse(path)).reopenDestination, isNull);
    }
  });

  test(
    'retired screen links replace the path and preserve workout parameters',
    () {
      for (final path in [
        '/today',
        '/overview',
        '/history',
        '/history/squat',
      ]) {
        final route = WorkoutRoute(Uri.parse('$path?meso=old&w=2&d=3'));
        expect(route.retiredDestination, Uri.parse('/?meso=old&w=2&d=3'));
      }
      expect(WorkoutRoute(Uri.parse('/log')).retiredDestination, isNull);
      expect(WorkoutRoute(Uri.parse('/plan')).tab, 1);
      expect(WorkoutRoute(Uri.parse('/progress')).tab, 2);
      expect(WorkoutRoute(Uri.parse('/profile')).tab, 3);
      expect(WorkoutRoute(Uri.parse('/settings/invitations')).tab, 3);
    },
  );

  test('legacy session links preserve their day and active saved set', () {
    final route = WorkoutRoute(
      Uri.parse('/log?meso=old&week=2&day=3&slot=bench:1'),
    );
    expect(route.tab, 0);
    expect(route.mesoId, 'old');
    expect(route.day('old', 5, null), const DayKey('old', 2, 3));
    expect(route.set, (slotId: 'bench', setIndex: 1));
  });

  test('out-of-bounds links fall back to today or the plan boundary', () {
    final route = WorkoutRoute(Uri.parse('/?w=9&d=-1&set=slot:-1'));
    expect(
      route.day('plan', 5, const DayKey('plan', 2, 6)),
      const DayKey('plan', 2, 6),
    );
    expect(route.day('plan', 5, null), isNull);
    expect(route.set, isNull);
  });

  test('a link to an exercise without a set survives a panel', () {
    const day = DayKey('plan', 0, 0);
    final route = WorkoutRoute(WorkoutRoute.session(day, slot: 'bench'));
    expect(route.set, (slotId: 'bench', setIndex: null));
    final panel = WorkoutRoute(route.openPanel('swap', day, 'bench'));
    expect(panel.panelSlot, 'bench');
    expect(panel.set, (slotId: 'bench', setIndex: null));
  });

  test('session links round-trip to a session in an inactive plan', () {
    final route = WorkoutRoute(
      WorkoutRoute.session(
        const DayKey('old plan', 4, 6),
        slot: 'front squat',
        set: 2,
      ),
    );
    expect(route.mesoId, 'old plan');
    expect(route.day('old plan', 5, null), const DayKey('old plan', 4, 6));
    expect(route.set, (slotId: 'front squat', setIndex: 2));
  });

  test(
    'guide and swap preserve the original set independently of their slot',
    () {
      final original = WorkoutRoute(Uri.parse('/?w=0&d=2&set=bench:1'));
      final guide = WorkoutRoute(
        original.openPanel('guide', const DayKey('block', 0, 2), 'squat'),
      );
      expect(guide.panel, 'guide');
      expect(guide.panelSlot, 'squat');
      expect(guide.day('block', 5, null), const DayKey('block', 0, 2));
      expect(guide.set, (slotId: 'bench', setIndex: 1));
      expect(WorkoutRoute(Uri.parse('/swap?w=0&d=2&slot=squat')).set, isNull);
    },
  );
}
