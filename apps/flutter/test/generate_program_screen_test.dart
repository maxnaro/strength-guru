import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/screens/generate_program_screen.dart';
import 'package:strength_guru/services/browser_sync.dart';
import 'package:strength_guru/theme/sg_atoms.dart';
import 'package:strength_guru/theme/sg_rolling_number.dart';

class _SlowDrafts extends Fake implements BrowserSync {
  static const delay = Duration(milliseconds: 100);

  @override
  String generationDraftKey() => 'draft';

  @override
  Future<dynamic> readDraft(String key) => Future.delayed(
    delay,
    () => <String, dynamic>{'numWeeks': 8, 'trainingDays': 6},
  );
}

void main() {
  testWidgets('a restored draft appears without rolling', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dbProvider.overrideWithValue(db),
          syncClientProvider.overrideWithValue(_SlowDrafts()),
        ],
        child: const MaterialApp(home: GenerateProgramScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(_SlowDrafts.delay);
    final numbers = find.byType(SGRollingNumber, skipOffstage: false);
    final texts = find.descendant(
      of: numbers,
      matching: find.byType(Text, skipOffstage: false),
      skipOffstage: false,
    );
    expect(tester.widgetList<Text>(texts).map((text) => text.data), ['6', '8']);
    await tester.pumpAndSettle();
  });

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
