import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/main.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/screens/invitations_screen.dart';
import 'package:strength_guru/services/browser_sync.dart';
import 'package:strength_guru/theme/app_shell.dart';
import 'package:strength_guru/theme/sg_list.dart';
import 'package:strength_guru/theme/tokens.dart';
import 'package:strength_guru/widgets/about_sheet.dart';
import 'package:strength_guru/widgets/sync_status.dart';
import 'package:strength_guru/widgets/workout_action.dart';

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
    tester.view.physicalSize = const Size(393, 1800);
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

  testWidgets('only conflicts that can be repeated offer to keep the edit', (
    tester,
  ) async {
    final sync = _FakeSync()
      ..conflicts = 5
      ..rows = [
        for (final code in [
          'conflict',
          'program_changed',
          'deleted_reference',
          'plan_changed',
          'upgrade_required',
        ])
          {'id': code, 'resource': code, 'state': 'conflict', 'code': code},
      ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [syncClientProvider.overrideWithValue(sync)],
        child: AppShell(
          home: const Scaffold(body: Center(child: SyncStatus())),
        ),
      ),
    );
    await tester.tap(find.byType(SyncStatus));
    await tester.pumpAndSettle();
    expect(find.text('Use server version'), findsNWidgets(5));
    expect(find.text('Keep my edit'), findsOneWidget);
  });

  Finder stepButton(String label) => find.byWidgetPredicate(
    (widget) => widget is WorkoutAction && widget.label == label,
  );

  bool canTap(WidgetTester tester, String label) =>
      tester.widget<WorkoutAction>(stepButton(label)).onTap != null;

  Switch switchOf(WidgetTester tester, String title) => tester.widget<Switch>(
    find.descendant(
      of: find.ancestor(
        of: find.text(title),
        matching: find.byType(SGListItem),
      ),
      matching: find.byType(Switch),
    ),
  );

  Switch restSwitch(WidgetTester tester) => switchOf(tester, 'Rest timer');
  Switch soundSwitch(WidgetTester tester) => switchOf(tester, 'End sound');

  Future<void> press(WidgetTester tester, String label) async {
    await tester.tap(stepButton(label));
    await tester.pumpAndSettle();
  }

  const restControls = [
    'Decrease Compound rest',
    'Increase Compound rest',
    'Decrease Accessory rest',
    'Increase Accessory rest',
  ];

  testWidgets('profile sets the rest times in 15 second steps', (tester) async {
    final db = await openProfile(tester);
    expect(find.text('REST TIMER'), findsOneWidget);
    expect(restSwitch(tester).value, isTrue);
    expect(find.text('3:00'), findsOneWidget);
    expect(find.text('1:30'), findsOneWidget);

    await press(tester, 'Increase Compound rest');
    expect(await db.getSetting('rest_compound_seconds'), '195');
    expect(find.text('3:15'), findsOneWidget);

    await press(tester, 'Decrease Accessory rest');
    expect(await db.getSetting('rest_accessory_seconds'), '75');

    await tester.tap(find.text('3:15'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    await close(tester);
  });

  testWidgets('each rest time is announced with its name', (tester) async {
    await openProfile(tester);

    void announces(String label, String value) => expect(
      tester.getSemantics(find.bySemanticsLabel(label)),
      isSemantics(label: label, value: value, isLiveRegion: true),
    );

    announces('Compound rest', '3:00');
    announces('Accessory rest', '1:30');
    expect(find.bySemanticsLabel(RegExp(r'\d:\d\d')), findsNothing);

    await press(tester, 'Increase Compound rest');
    announces('Compound rest', '3:15');
    await press(tester, 'Decrease Accessory rest');
    announces('Accessory rest', '1:15');
    await close(tester);
  });

  testWidgets('rest times stop at their limits', (tester) async {
    final db = await openProfile(tester);
    await db.setSetting('rest_compound_seconds', '600');
    await db.setSetting('rest_accessory_seconds', '15');
    await tester.pumpAndSettle();
    expect(canTap(tester, 'Increase Compound rest'), isFalse);
    expect(canTap(tester, 'Decrease Compound rest'), isTrue);
    expect(canTap(tester, 'Decrease Accessory rest'), isFalse);
    expect(canTap(tester, 'Increase Accessory rest'), isTrue);
    await close(tester);
  });

  testWidgets('turning the rest timer off disables the rest times', (
    tester,
  ) async {
    final db = await openProfile(tester);
    restSwitch(tester).onChanged!(false);
    await tester.pumpAndSettle();
    expect(await db.getSetting('rest_timer'), 'off');
    expect(restSwitch(tester).value, isFalse);
    expect(find.text('3:00'), findsOneWidget);
    expect(find.text('1:30'), findsOneWidget);
    for (final label in restControls) {
      expect(canTap(tester, label), isFalse, reason: label);
    }
    await close(tester);
  });

  testWidgets('the end sound is off until it is turned on', (tester) async {
    final db = await openProfile(tester);
    expect(soundSwitch(tester).value, isFalse);
    expect(find.bySemanticsLabel(RegExp('^End sound')), findsWidgets);
    soundSwitch(tester).onChanged!(true);
    await tester.pumpAndSettle();
    expect(await db.getSetting('rest_sound'), 'on');
    expect(soundSwitch(tester).value, isTrue);

    db.mutationDispatcher = (type, payload) async =>
        throw StateError('offline');
    soundSwitch(tester).onChanged!(false);
    await tester.pumpAndSettle();
    expect(find.text('Could not save the rest timer setting.'), findsOneWidget);
    expect(soundSwitch(tester).value, isTrue);

    db.mutationDispatcher = null;
    restSwitch(tester).onChanged!(false);
    await tester.pumpAndSettle();
    expect(soundSwitch(tester).onChanged, isNull);
    await close(tester);
  });

  testWidgets('one rest change at a time is in flight', (tester) async {
    final db = await openProfile(tester);
    final reply = Completer<void>();
    final sent = <Object?>[];
    db.mutationDispatcher = (type, payload) {
      sent.add(payload['key']);
      return reply.future;
    };
    await press(tester, 'Increase Compound rest');
    expect(sent, ['rest_compound_seconds']);
    expect(restSwitch(tester).onChanged, isNull);
    for (final label in restControls) {
      expect(canTap(tester, label), isFalse, reason: label);
    }

    await tap(tester, 'Plan');
    await tap(tester, 'Profile');
    expect(restSwitch(tester).onChanged, isNull);

    reply.complete();
    await tester.pumpAndSettle();
    expect(restSwitch(tester).onChanged, isNotNull);
    for (final label in restControls) {
      expect(canTap(tester, label), isTrue, reason: label);
    }
    await close(tester);
  });

  testWidgets('a failed rest change keeps the old value', (tester) async {
    final db = await openProfile(tester);
    db.mutationDispatcher = (type, payload) async =>
        throw StateError('offline');
    await press(tester, 'Increase Compound rest');
    expect(find.text('Could not save the rest timer setting.'), findsOneWidget);
    expect(find.text('3:00'), findsOneWidget);
    expect(canTap(tester, 'Increase Compound rest'), isTrue);
    await close(tester);
  });
}
