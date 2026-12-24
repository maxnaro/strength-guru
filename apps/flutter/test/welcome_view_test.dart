import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/main.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/screens/generate_program_screen.dart';
import 'package:strength_guru/screens/history_import_screen.dart';
import 'package:strength_guru/screens/starter_plans_screen.dart';
import 'package:strength_guru/services/ai_status.dart';
import 'package:strength_guru/services/api.dart';
import 'package:strength_guru/theme/app_shell.dart';
import 'package:strength_guru/widgets/ai_plan_option.dart';
import 'package:strength_guru/widgets/meso_switcher.dart';
import 'package:strength_guru/widgets/welcome_view.dart';
import 'package:strength_guru_core/models/history_import_data.dart';
import 'package:strength_guru_core/models/starter_plan.dart';
import 'package:strength_guru_core/seed/seeder.dart';
import 'package:strength_guru_core/sync/client.dart';

void main() {
  Future<AppDatabase> openApp(
    WidgetTester tester, {
    bool? aiAvailable = true,
    Future<void> Function(AppDatabase db)? prepare,
    Size size = const Size(393, 852),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(NativeDatabase.memory());
    await Seeder.seedExerciseLibrary(db);
    await prepare?.call(db);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dbProvider.overrideWithValue(db),
          aiAvailableProvider.overrideWith((ref) async => aiAvailable),
        ],
        child: const AppShell(home: RootScaffold()),
      ),
    );
    await tester.pumpAndSettle();
    return db;
  }

  Future<void> choose(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester, AppDatabase db) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await db.close();
  }

  testWidgets('a new account is welcomed on the session and plan tabs', (
    tester,
  ) async {
    final db = await openApp(tester);
    expect(find.byType(WelcomeView), findsOneWidget);
    expect(find.text('Import a plan CSV'), findsOneWidget);
    expect(find.text('Describe a plan'), findsOneWidget);
    expect(find.text('Create blank plan'), findsOneWidget);

    await tester.tap(find.text('Plan'));
    await tester.pumpAndSettle();
    expect(find.byType(WelcomeView), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester, db);
  });

  testWidgets('an account with only imported history is still welcomed', (
    tester,
  ) async {
    final db = await openApp(
      tester,
      prepare: (db) => db
          .into(db.mesocycles)
          .insert(
            MesocyclesCompanion.insert(
              id: historyBlockId(HistorySource.hevy, 2025),
              name: 'Hevy 2025',
              startDate: DateTime(2025),
              numWeeks: const Value(53),
            ),
          ),
    );
    expect(find.byType(WelcomeView), findsOneWidget);
    await choose(tester, 'View imported history');
    expect(find.text('Hevy 2025'), findsOneWidget);
    await close(tester, db);
  });

  testWidgets('starter plans open with the chosen goal and days', (
    tester,
  ) async {
    final db = await openApp(tester);
    await tester.tap(find.text('Strength'));
    await tester.tap(find.text('4'));
    await tester.pump();
    await choose(tester, 'Starter plans');

    final screen = tester.widget<StarterPlansScreen>(
      find.byType(StarterPlansScreen),
    );
    expect(screen.goal, StarterGoal.strength);
    expect(screen.daysPerWeek, 4);
    await close(tester, db);
  });

  testWidgets('describing a plan carries the goal and days through', (
    tester,
  ) async {
    final db = await openApp(tester);
    await tester.tap(find.text('Size'));
    await tester.tap(find.text('5'));
    await tester.pump();
    await choose(tester, 'Describe a plan');

    expect(find.byType(GenerateProgramScreen), findsOneWidget);
    expect(find.text('25 planned sessions'), findsOneWidget);
    await close(tester, db);
  });

  testWidgets('a blank block can be created from the welcome view', (
    tester,
  ) async {
    final db = await openApp(tester);
    await choose(tester, 'Create blank plan');
    await tester.tap(find.text('Create plan'));
    await tester.pumpAndSettle();

    expect((await db.getActiveMesocycle())!.name, 'Plan 1');
    expect(find.byType(WelcomeView), findsNothing);
    await close(tester, db);
  });

  testWidgets('a new account can import its training history', (tester) async {
    final db = await openApp(tester);
    await choose(tester, 'Import training history');

    expect(find.byType(HistoryImportScreen), findsOneWidget);
    await close(tester, db);
  });

  testWidgets('blocks without an active one keep the plain view', (
    tester,
  ) async {
    final db = await openApp(
      tester,
      prepare: (db) async {
        await db.createMeso('Paused');
        await db
            .update(db.mesocycles)
            .write(const MesocyclesCompanion(isActive: Value(false)));
      },
    );
    expect(find.text('No active plan.'), findsOneWidget);
    expect(find.text('New plan'), findsOneWidget);
    expect(find.byType(WelcomeView), findsNothing);
    await close(tester, db);
  });

  testWidgets('unavailable AI disables the programme options with a reason', (
    tester,
  ) async {
    final db = await openApp(tester, aiAvailable: false);
    expect(find.text(aiUnavailableReason), findsNWidgets(2));
    await choose(tester, 'Describe a plan');
    expect(find.byType(GenerateProgramScreen), findsNothing);
    await close(tester, db);
  });

  testWidgets('the block switcher disables the same options', (tester) async {
    final db = await openApp(
      tester,
      aiAvailable: false,
      prepare: (db) => db.createMeso('Current'),
    );
    await tester.tap(find.text('Plan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Current'));
    await tester.pumpAndSettle();
    expect(find.byType(MesoSwitcher), findsOneWidget);
    expect(find.text(aiUnavailableReason), findsNWidgets(2));
    await choose(tester, 'Describe a plan');
    expect(find.byType(GenerateProgramScreen), findsNothing);
    await close(tester, db);
  });

  testWidgets('the switcher closes on the active plan and lists AI last', (
    tester,
  ) async {
    final db = await openApp(tester, prepare: (db) => db.createMeso('Current'));
    await tester.tap(find.text('Plan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Current'));
    await tester.pumpAndSettle();

    final titles = [
      'Starter plans',
      'Create blank plan',
      'Import shared plan',
      'Import a plan CSV',
      'Describe a plan',
    ];
    final positions = [
      for (final title in titles) tester.getTopLeft(find.text(title)).dy,
    ];
    expect(positions, [...positions]..sort());

    await tester.tap(
      find.descendant(
        of: find.byType(MesoSwitcher),
        matching: find.text('Current'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(MesoSwitcher), findsNothing);
    await close(tester, db);
  });

  testWidgets('an unknown AI status leaves the options enabled', (
    tester,
  ) async {
    final db = await openApp(tester, aiAvailable: null);
    expect(find.text(aiUnavailableReason), findsNothing);
    await close(tester, db);
  });

  test('AI status is read from the server and unknown when offline', () async {
    Future<bool?> status(MockClientHandler handler) async {
      final container = ProviderContainer(
        overrides: [
          apiProvider.overrideWithValue(
            ApiClient(
              Uri.parse('http://server.test'),
              client: MockClient(handler),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(aiAvailableProvider, (_, _) {});
      return container.read(aiAvailableProvider.future);
    }

    expect(
      await status((request) async {
        expect(request.url.path, '/api/v1/ai/status');
        return http.Response('{"aiAvailable":false}', 200);
      }),
      isFalse,
    );
    expect(
      await status((_) async => http.Response('{"aiAvailable":true}', 200)),
      isTrue,
    );
    expect(await status((_) => throw http.ClientException('offline')), isNull);
  });
}
