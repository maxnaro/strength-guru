import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/models/meso_import_data.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/screens/generate_program_screen.dart';
import 'package:strength_guru/screens/meso_import_screen.dart';
import 'package:strength_guru/services/athlete_profile.dart';
import 'package:strength_guru/services/browser_sync.dart';
import 'package:strength_guru/services/llm_service.dart';
import 'package:strength_guru/theme/sg_atoms.dart';
import 'package:strength_guru/theme/sg_rolling_number.dart';

class _DeletedBasisDrafts extends Fake implements BrowserSync {
  @override
  String generationDraftKey() => 'draft';

  @override
  Future<dynamic> readDraft(String key) async => <String, dynamic>{
    'description': 'Upper/lower split',
    'basis': 'deleted-meso-id',
  };

  @override
  Future<void> writeDraft(String key, Object? value) async {}
}

class _FakeLlmService extends Fake implements LlmService {
  MesoImportData? seenPrior;

  @override
  bool get runsInBackground => false;

  @override
  Future<MesoImportData> interpretDescription(
    String description,
    int numWeeks, {
    required String apiUrl,
    String experienceLevel = 'intermediate',
    String goal = 'mix',
    int? trainingDays,
    String sportContext = '',
    List<({String name, String group})> exerciseLibrary = const [],
    MesoImportData? priorMeso,
    String basisMode = 'inspiration',
    JobView? view,
  }) async {
    seenPrior = priorMeso;
    return MesoImportData(
      name: 'Generated',
      numWeeks: numWeeks,
      days: [ImportDay(dayIdx: 0, label: 'Upper', exercises: [])],
    );
  }
}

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

    final generate = find.widgetWithText(SGButton, 'Generate plan');
    await tester.ensureVisible(generate);
    await tester.pumpAndSettle();
    await tester.tap(generate);
    await tester.pumpAndSettle();
    final error = find.text('Describe your plan to continue.');
    expect(error, findsOneWidget);
    final description = find.byType(TextField).first;
    expect(tester.widget<TextField>(description).focusNode!.hasFocus, isTrue);
    await tester.enterText(description, 'Upper/lower split');
    await tester.pumpAndSettle();
    expect(error, findsNothing);
  });

  testWidgets('ignores a basis plan id that no longer exists', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final llm = _FakeLlmService();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dbProvider.overrideWithValue(db),
          syncClientProvider.overrideWithValue(_DeletedBasisDrafts()),
          llmServiceProvider.overrideWithValue(llm),
          athleteProfileStoreProvider.overrideWithValue(
            AthleteProfileStore(
              readValue: () async => null,
              writeValue: (_) async {},
            ),
          ),
        ],
        child: const MaterialApp(home: GenerateProgramScreen()),
      ),
    );
    await tester.pumpAndSettle();
    final generate = find.widgetWithText(SGButton, 'Generate plan');
    await tester.ensureVisible(generate);
    await tester.pumpAndSettle();
    await tester.tap(generate);
    await tester.pumpAndSettle();

    expect(find.byType(MesoImportScreen), findsOneWidget);
    expect(llm.seenPrior, isNull);
  });
}
