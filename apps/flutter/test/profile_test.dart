import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/main.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/screens/invitations_screen.dart';
import 'package:strength_guru/services/browser_sync.dart';
import 'package:strength_guru/theme/app_shell.dart';
import 'package:strength_guru/theme/tokens.dart';
import 'package:strength_guru/widgets/about_sheet.dart';
import 'package:strength_guru/widgets/sync_status.dart';

import 'workout_logger_test.dart' show seedWorkout;

class _FakeSync extends Fake implements BrowserSync {
  @override
  final events = StreamController<void>.broadcast();
  @override
  int conflicts = 0;
  @override
  int pending = 0;
  @override
  bool connected = true;
  @override
  String? message;
  List<Map<String, dynamic>> rows = [];
  @override
  Future<List<Map<String, dynamic>>> pendingRows() async => rows;
}

void main() {
  setUp(
    () => PackageInfo.setMockInitialValues(
      appName: 'Strength Guru',
      packageName: 'strength_guru',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    ),
  );

  Future<AppDatabase> openProfile(WidgetTester tester) async {
    tester.view.physicalSize = const Size(393, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await seedWorkout(db);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: const AppShell(home: RootScaffold()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    return db;
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  testWidgets('profile starts with the account card and holds data actions', (
    tester,
  ) async {
    await openProfile(tester);
    expect(find.byType(AppBar), findsNothing);
    expect(find.byType(ThemePicker), findsNothing);
    expect(find.bySemanticsLabel('Profile'), findsWidgets);
    for (final title in ['Backup', 'Restore', 'Re-seed', 'Wipe data']) {
      expect(find.text(title), findsOneWidget);
    }
    await tap(tester, 'About Strength Guru');
    expect(find.byType(AboutSheet), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AboutSheet),
        matching: find.text('Backup'),
      ),
      findsNothing,
    );
    await close(tester);
  });

  testWidgets('wiping and re-seeding wait for confirmation', (tester) async {
    final db = await openProfile(tester);
    Future<int> plans() async => (await db.select(db.mesocycles).get()).length;

    await tap(tester, 'Wipe data');
    expect(find.textContaining('cannot be undone'), findsOneWidget);
    await tap(tester, 'Cancel');
    expect(await plans(), 1);

    await tap(tester, 'Wipe data');
    await tap(tester, 'Delete all data');
    expect(await plans(), 0);
    expect(await db.select(db.setEntries).get(), isEmpty);

    await tap(tester, 'Re-seed');
    await tap(tester, 'Delete and re-seed');
    expect(await plans(), 1);
    await close(tester);
  });

  testWidgets('the plan tab no longer offers account actions', (tester) async {
    await openProfile(tester);
    await tap(tester, 'Plan');
    expect(find.text('Re-seed'), findsNothing);
    expect(find.text('Wipe data'), findsNothing);
    expect(find.byTooltip('About Strength Guru'), findsNothing);
    await close(tester);
  });

  testWidgets('invitations has one header that leads back to profile', (
    tester,
  ) async {
    var backs = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(home: InvitationsScreen(onBack: () => backs++)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BackButton), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    expect(backs, 1);
  });

  testWidgets('sync status uses one short vocabulary', (tester) async {
    final sync = _FakeSync();
    addTearDown(sync.events.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [syncClientProvider.overrideWithValue(sync)],
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: const Scaffold(body: Center(child: SyncStatus())),
        ),
      ),
    );

    Future<void> shows(String label) async {
      sync.events.add(null);
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
      expect(
        tester.getSemantics(find.byType(InkWell)),
        isSemantics(label: label, isButton: true, hasTapAction: true),
      );
    }

    await shows('Synced');
    sync.connected = false;
    await shows('Offline');
    sync.pending = 2;
    await shows('2 pending');
    sync.conflicts = 3;
    await shows('3 conflicts');
  });

  testWidgets('sync review names pending workout settings', (tester) async {
    final sync = _FakeSync()
      ..pending = 2
      ..rows = [
        for (final key in ['rest_sound', 'exercise_kind:squat'])
          {'id': key, 'resource': 'setting:$key', 'state': 'pending'},
      ];
    addTearDown(sync.events.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [syncClientProvider.overrideWithValue(sync)],
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: const Scaffold(body: Center(child: SyncStatus())),
        ),
      ),
    );
    await tester.tap(find.byType(SyncStatus));
    await tester.pumpAndSettle();
    expect(find.text('Workout setting · Pending'), findsNWidgets(2));
  });
}
