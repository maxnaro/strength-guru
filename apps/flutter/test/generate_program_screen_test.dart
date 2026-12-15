import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/screens/generate_program_screen.dart';
import 'package:strength_guru/theme/sg_atoms.dart';

void main() {
  testWidgets('updates the schedule and focuses an empty description', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(375, 812));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: const MaterialApp(home: GenerateProgramScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('20 planned sessions'), findsOneWidget);
    tester.widget<SGStepper>(find.byType(SGStepper).first).onChanged(3);
    await tester.pump();
    expect(find.text('15 planned sessions'), findsOneWidget);

    final generate = find.widgetWithText(SGButton, 'Generate Program');
    await tester.ensureVisible(generate);
    await tester.pumpAndSettle();
    await tester.tap(generate);
    await tester.pumpAndSettle();
    final error = find.text('Describe your program to continue.');
    expect(error, findsOneWidget);
    final description = find.byType(TextField).first;
    expect(tester.widget<TextField>(description).focusNode!.hasFocus, isTrue);
    await tester.enterText(description, 'Upper/lower split');
    await tester.pumpAndSettle();
    expect(error, findsNothing);
  });
}
