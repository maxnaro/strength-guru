import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/screens/meso_screen.dart';
import 'package:strength_guru/screens/weekly_review_screen.dart';
import 'package:strength_guru/theme/groups.dart';

void main() {
  Future<AppDatabase> showPlan(WidgetTester tester, double width) async {
    await tester.binding.setSurfaceSize(Size(width, 650));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(NativeDatabase.memory());

    final meso = Mesocycle(
      id: 'test',
      name: 'Example',
      startDate: DateTime(2025),
      isActive: true,
      numWeeks: 6,
      deloadWeeks: '[]',
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dbProvider.overrideWithValue(db),
          activeMesoProvider.overrideWith((ref) => Stream.value(meso)),
          calendarDayGroupsProvider((
            'test',
            6,
          )).overrideWith((ref) => Stream.value({(1, 2): MuscleGroup.quads})),
        ],
        child: MaterialApp(home: MesoScreen(onOpenLog: (_) {})),
      ),
    );
    await tester.pumpAndSettle();
    return db;
  }

  testWidgets('mobile plan includes later weeks in legend and opens report', (
    tester,
  ) async {
    final db = await showPlan(tester, 393);
    expect(find.text('Quads'), findsOneWidget);
    await tester.tap(find.text('Timeline'));
    await tester.pumpAndSettle();
    expect(find.text('Quads'), findsNothing);
    await tester.tap(find.text('Calendar'));
    await tester.pumpAndSettle();
    final report = find.text('View block report');
    expect(report.hitTestable(), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.tap(report);
    await tester.pumpAndSettle();
    expect(find.byType(BlockReportScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await db.close();
  });

  testWidgets('wide plan scrolls the calendar independently of the timeline', (
    tester,
  ) async {
    final db = await showPlan(tester, 875);
    expect(find.byType(VerticalDivider), findsOneWidget);
    final timeline = find.text('Timeline');
    final before = tester.getCenter(timeline);
    final calendar = find.text('Calendar');
    final start = tester.getCenter(calendar);
    await tester.drag(calendar, const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(tester.getCenter(calendar).dy, lessThan(start.dy));
    expect(tester.getCenter(timeline), before);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await db.close();
  });
}
