import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:strength_guru/db/database.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/screens/body_weight_screen.dart';
import 'package:strength_guru/services/body_weight.dart';
import 'package:strength_guru/services/body_weight_native.dart';
import 'package:strength_guru/services/guidance_dismissal.dart';
import 'package:strength_guru/services/rest_timer.dart';
import 'package:strength_guru/services/llm_service.dart';
import 'package:strength_guru/theme/groups.dart';
import 'package:strength_guru/theme/sg_motion.dart';
import 'package:strength_guru/theme/tokens.dart';
import 'package:strength_guru/widgets/set_row_active.dart';
import 'package:strength_guru/widgets/set_target.dart';
import 'package:strength_guru/widgets/workout_action.dart';
import 'package:strength_guru_core/sync/client.dart';

final secretDate = DateTime(2001, 3, 4);
const secretWeight = 83.75;

BodyWeightStore memoryStore([Map<String, Object>? initial]) {
  Object stored = initial ?? <String, Object>{};
  return BodyWeightStore(
    readValue: () async => jsonDecode(jsonEncode(stored)),
    writeValue: (value) async => stored = value,
  );
}

Map<String, Object> turnedOn(List<BodyWeightMeasurement> entries) =>
    BodyWeightLog(enabled: true, measurements: entries).toJson();

BodyWeightMeasurement secretMeasurement() => BodyWeightMeasurement(
  date: secretDate,
  value: secretWeight,
  unit: WeightUnit.kg,
);

void expectNoMeasurement(Object? data) {
  final text = '$data';
  expect(text, isNot(contains('$secretWeight')));
  expect(text, isNot(contains(isoDay(secretDate))));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory documents;

  setUp(() {
    documents = Directory.systemTemp.createTempSync('body-weight-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => documents.path,
        );
  });

  tearDown(() => documents.deleteSync(recursive: true));

  Iterable<String> storedFiles() => documents
      .listSync(recursive: true)
      .whereType<File>()
      .map((file) => '${file.path}\n${file.readAsStringSync()}');

  test('keeps accounts apart and deletes what each one removes', () async {
    final first = localBodyWeightStore('first');
    final second = localBodyWeightStore('second');
    await first.write(
      BodyWeightLog(enabled: true, measurements: [secretMeasurement()]),
    );
    expect((await second.read()).enabled, isFalse);
    expect((await second.read()).measurements, isEmpty);
    expect((await first.read()).measurements.single.value, secretWeight);
    expect(storedFiles().single, contains('/private/'));

    await second.write(BodyWeightLog(enabled: true));
    expect((await first.read()).measurements, hasLength(1));

    await first.write(BodyWeightLog());
    expect((await first.read()).enabled, isFalse);
    storedFiles().forEach(expectNoMeasurement);
  });

  test('corrects and deletes single entries and exports them', () async {
    final container = ProviderContainer(
      overrides: [bodyWeightStoreProvider.overrideWithValue(memoryStore())],
    );
    addTearDown(container.dispose);
    final bodyWeight = container.read(bodyWeightProvider.notifier);
    await bodyWeight.turnOn();
    await bodyWeight.save(secretMeasurement());
    final corrected = BodyWeightMeasurement(
      date: DateTime(2001, 3, 5),
      value: 180,
      unit: WeightUnit.lb,
    );
    await bodyWeight.save(corrected, replacing: secretDate);
    final log = await container.read(bodyWeightProvider.future);
    expect(log.toCsv(), 'date,value,unit\n2001-03-05,180.0,lb\n');
    await bodyWeight.delete(corrected.date);
    expect(
      (await container.read(bodyWeightProvider.future)).toCsv(),
      'date,value,unit\n',
    );
  });

  test('turnOn keeps measurements saved by another tab', () async {
    final store = memoryStore();
    final first = ProviderContainer(
      overrides: [bodyWeightStoreProvider.overrideWithValue(store)],
    );
    final second = ProviderContainer(
      overrides: [bodyWeightStoreProvider.overrideWithValue(store)],
    );
    addTearDown(first.dispose);
    addTearDown(second.dispose);

    await first.read(bodyWeightProvider.notifier).turnOn();
    await first.read(bodyWeightProvider.notifier).save(secretMeasurement());

    await second.read(bodyWeightProvider.notifier).turnOn();
    final saved = await store.read();
    expect(saved.enabled, isTrue);
    expect(saved.measurements.single.value, secretWeight);
  });

  test('the backed-up database holds no measurement', () async {
    final file = File('${documents.path}/strength_guru.sqlite');
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    await db.customSelect('SELECT 1').get();
    await localBodyWeightStore(
      null,
    ).write(BodyWeightLog(enabled: true, measurements: [secretMeasurement()]));
    for (final table in db.allTables) {
      final rows = await db
          .customSelect('SELECT * FROM ${table.actualTableName}')
          .get();
      expectNoMeasurement(rows.map((row) => row.data).toList());
    }
  });

  test('an AI request holds no measurement', () async {
    await localBodyWeightStore(
      null,
    ).write(BodyWeightLog(enabled: true, measurements: [secretMeasurement()]));
    final bodies = <String>[];
    final api = ApiClient(
      Uri.parse('http://localhost'),
      client: MockClient((request) async {
        bodies.add(request.body);
        return http.Response('{"error":"stop"}', 500);
      }),
    );
    await expectLater(
      LlmService(api, null).interpretDescription('dips', 4, apiUrl: ''),
      throwsA(anything),
    );
    expect(bodies, isNotEmpty);
    expectNoMeasurement(bodies);
  });

  testWidgets('a logged set sends only the added load to sync', (tester) async {
    final commands = <(String, Map<String, dynamic>)>[];
    final db = AppDatabase(NativeDatabase.memory())
      ..mutationDispatcher = (type, payload) async {
        commands.add((type, payload));
        return null;
      };
    addTearDown(db.close);
    final previous = SetEntry(
      id: 'last',
      sessionId: 'previous',
      exerciseId: 'dips',
      setIndex: 0,
      weight: 20,
      reps: 8,
      rir: 2,
      loggedAt: DateTime.now().subtract(const Duration(days: 3)),
      done: true,
    );
    final store = memoryStore(
      turnedOn([
        secretMeasurement(),
        BodyWeightMeasurement(
          date: DateTime.now(),
          value: 73.75,
          unit: WeightUnit.kg,
        ),
      ]),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dbProvider.overrideWithValue(db),
          bodyWeightStoreProvider.overrideWithValue(store),
          suggestedSetProvider(
            const PrevSetKey('dips', 0),
          ).overrideWith((ref) => Stream.value(previous)),
          exerciseHistoryProvider(
            const PrevSetKey('dips', 0),
          ).overrideWith((ref) => Stream.value(const [])),
          guidanceDismissalStoreProvider.overrideWithValue(
            GuidanceDismissalStore(
              readValue: () async => null,
              writeValue: (_) async {},
            ),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SetRowActive(
                request: const SetTargetRequest(
                  setIndex: 0,
                  exerciseId: 'dips',
                  sessionId: null,
                  targetReps: 8,
                  targetRir: 2,
                  suggestedWeight: null,
                  fullBodyWeight: true,
                  group: MuscleGroup.chest,
                ),
                setCount: 3,
                onDraft: (_) {},
                onLogSet: (weight, reps, rir) => db.upsertSetEntry(
                  sessionId: 'session',
                  exerciseId: 'dips',
                  slotId: 'slot',
                  setIndex: 0,
                  weight: weight,
                  reps: reps,
                  rir: rir,
                  done: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('30 kg × 8 · 2 RIR'), findsOneWidget);
    await tester.tap(find.text('Why this target?'));
    await tester.pumpAndSettle();
    expect(find.textContaining('measured on 2001-03-04'), findsOneWidget);
    await tester.tap(find.byType(WorkoutAction));
    await tester.pumpAndSettle();
    expect(commands.single.$1, 'upsertSetEntry');
    expect(commands.single.$2['weight'], 30);
    expectNoMeasurement(jsonEncode(commands.single.$2));

    final container = ProviderScope.containerOf(
      tester.element(find.byType(SetRowActive)),
    );
    await container.read(bodyWeightProvider.notifier).turnOff();
    await tester.pumpAndSettle();
    expect(find.textContaining('measured on'), findsNothing);
    expect(find.text('20 kg × 8 · 2 RIR'), findsNWidgets(2));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  });

  Future<void> showScreen(
    WidgetTester tester,
    BodyWeightStore store, {
    Size size = const Size(393, 852),
    double scale = 1,
    Future<void> Function(Uint8List, String, String)? share,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [bodyWeightStoreProvider.overrideWithValue(store)],
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: BodyWeightScreen(share: share ?? (_, _, _) async {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.scrollUntilVisible(
      find.text(text),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  Future<void> revealField(WidgetTester tester) async {
    await tester.scrollUntilVisible(
      find.byType(TextField),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
  }

  for (final (size, scale) in [
    (const Size(393, 852), 1.0),
    (const Size(320, 640), 2.0),
  ]) {
    testWidgets('entry screen works at $size with ${scale}x text', (
      tester,
    ) async {
      final store = memoryStore();
      final shared = <String>[];
      await showScreen(
        tester,
        store,
        size: size,
        scale: scale,
        share: (bytes, name, mime) async => shared.add(utf8.decode(bytes)),
      );
      expect(find.byType(TextField), findsNothing);
      expect(find.text('What is stored'), findsOneWidget);
      await tapText(tester, 'Turn on body weight');
      expect((await store.read()).enabled, isTrue);

      await revealField(tester);
      await tapText(tester, 'Add measurement');
      await revealField(tester);
      expect(
        find.text('Enter a weight between 20 and 500 kg.'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField), '80,5');
      await tapText(tester, 'Add measurement');
      expect((await store.read()).measurements.single.value, 80.5);

      await tapText(tester, 'Export file');
      expect(shared.single, contains('80.5,kg'));

      Future<void> tapAction(String tooltip, double step) async {
        await tester.scrollUntilVisible(
          find.byTooltip(tooltip),
          step,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.byTooltip(tooltip));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip(tooltip));
        await tester.pumpAndSettle();
      }

      final day = isoDay(DateTime.now());
      await tapAction('Correct $day', -120);
      await revealField(tester);
      await tester.enterText(find.byType(TextField), '81');
      await tapText(tester, 'Save correction');
      expect((await store.read()).measurements.single.value, 81);

      await tapAction('Delete $day', 120);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect((await store.read()).measurements, isEmpty);

      await tapText(tester, 'Turn off and delete');
      await tester.tap(find.text('Turn off and delete').last);
      await tester.pumpAndSettle();
      expect((await store.read()).enabled, isFalse);
      expect((await store.read()).measurements, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the date picker keeps its limits and opens as a dialog', (
    tester,
  ) async {
    await showScreen(tester, memoryStore(turnedOn([])));
    final today = DateUtils.dateOnly(DateTime.now());
    final measuredToday = 'Measured on ${isoDay(today)}';
    await tester.scrollUntilVisible(
      find.text(measuredToday),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text(measuredToday));
    await tester.pump();
    final picker = find.byType(DatePickerDialog);
    final opening = ModalRoute.of(tester.element(picker))!.animation!;
    await tester.pump(SGMotion.scroll - const Duration(milliseconds: 10));
    expect(opening.status, AnimationStatus.forward);
    await tester.pumpAndSettle();
    final dialog = tester.widget<DatePickerDialog>(picker);
    expect(dialog.initialDate, today);
    expect(dialog.firstDate, DateTime(1900));
    expect(dialog.lastDate, today);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text(measuredToday), findsOneWidget);

    await tester.tap(find.text(measuredToday));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final firstOfMonth = DateTime(today.year, today.month);
    expect(find.text('Measured on ${isoDay(firstOfMonth)}'), findsOneWidget);
  });

  testWidgets('signing out confirms, deletes and then signs out', (
    tester,
  ) async {
    final store = memoryStore(turnedOn([secretMeasurement()]));
    var signedOut = false;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bodyWeightStoreProvider.overrideWithValue(store),
          restTimerStoreProvider.overrideWithValue(
            RestTimerStore(
              readValue: () async => null,
              writeValue: (_) async {},
            ),
          ),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => signOutForgettingBodyWeight(
                context,
                ref,
                () async => signedOut = true,
              ),
              child: const Text('Leave'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(signedOut, isFalse);
    expect((await store.read()).measurements, hasLength(1));

    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    expect(signedOut, isTrue);
    expect((await store.read()).enabled, isFalse);
  });

  for (final broken in [false, true]) {
    testWidgets('signing out clears the rest timer (broken: $broken)', (
      tester,
    ) async {
      Object? rest = RestTimer(
        day: const DayKey('plan', 0, 0),
        endsAt: DateTime.now().add(const Duration(minutes: 3)),
        totalSeconds: 180,
      ).toJson();
      var signedOut = false;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bodyWeightStoreProvider.overrideWithValue(memoryStore()),
            restTimerStoreProvider.overrideWithValue(
              RestTimerStore(
                readValue: () async => rest,
                writeValue: (value) async {
                  if (broken) throw StateError('closed');
                  rest = value;
                },
              ),
            ),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => signOutForgettingBodyWeight(
                  context,
                  ref,
                  () async => signedOut = true,
                ),
                child: const Text('Leave'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Leave'));
      await tester.pumpAndSettle();
      expect(signedOut, isTrue);
      if (!broken) expect(rest, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('signing out does not wait for a stuck rest timer write', (
    tester,
  ) async {
    var signedOut = false;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bodyWeightStoreProvider.overrideWithValue(memoryStore()),
          restTimerStoreProvider.overrideWithValue(
            RestTimerStore(
              readValue: () async => null,
              writeValue: (_) => Completer<void>().future,
            ),
          ),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => signOutForgettingBodyWeight(
                context,
                ref,
                () async => signedOut = true,
              ),
              child: const Text('Leave'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Leave'));
    await tester.pump(const Duration(seconds: 3));
    expect(signedOut, isTrue);
  });
}
