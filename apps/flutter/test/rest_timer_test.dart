import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/services/rest_timer.dart';

const _monday = DayKey('plan', 0, 0);
const _tuesday = DayKey('plan', 0, 1);

void main() {
  late Object? stored;
  late int clears;
  late DateTime now;

  setUp(() {
    stored = null;
    clears = 0;
    now = DateTime(2026, 12, 25, 18);
  });

  RestTimerStore memoryStore() => RestTimerStore(
    readValue: () async => stored,
    writeValue: (value) async {
      stored = value;
      if (value == null) clears++;
    },
  );

  ProviderContainer open([RestTimerStore? store]) {
    final container = ProviderContainer(
      overrides: [
        restTimerStoreProvider.overrideWithValue(store ?? memoryStore()),
        restClockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  RestTimerController controller(ProviderContainer container) =>
      container.read(restTimerProvider.notifier);
  RestTimer? running(ProviderContainer container) =>
      container.read(restTimerProvider).value;

  test('a restart keeps the end time', () async {
    final before = open();
    await before.read(restTimerProvider.future);
    await controller(before).start(_monday, 180);
    now = now.add(const Duration(seconds: 40));

    final restored = await open().read(restTimerProvider.future);
    expect(restored!.day, _monday);
    expect(restored.endsAt, running(before)!.endsAt);
    expect(restored.totalSeconds, 180);
    expect(restored.secondsLeft(now), 140);
  });

  for (final (name, age) in [
    ('just ended', Duration(seconds: 180)),
    ('from yesterday', Duration(days: 1)),
  ]) {
    test('a stored timer $name reads as none', () async {
      await controller(open()).start(_monday, 180);
      now = now.add(age);
      expect(await open().read(restTimerProvider.future), isNull);
    });
  }

  for (final unreadable in [
    'rest',
    <Object?>[],
    <String, Object?>{},
    {
      'mesoId': 'plan',
      'weekIdx': 0,
      'dayIdx': 0,
      'endsAt': 'soon',
      'totalSeconds': 180,
    },
    {
      'mesoId': 'plan',
      'weekIdx': 0,
      'dayIdx': 0,
      'endsAt': 9007199254740991,
      'totalSeconds': 180,
    },
  ]) {
    test('unreadable stored data $unreadable reads as none', () async {
      stored = unreadable;
      expect(await open().read(restTimerProvider.future), isNull);
    });
  }

  test('a stored timer with more left than its total reads as none', () async {
    await controller(open()).start(_monday, 180);
    now = now.subtract(const Duration(minutes: 5));
    expect(await open().read(restTimerProvider.future), isNull);
  });

  test(
    'adding time moves the end and grows the total only when needed',
    () async {
      final container = open();
      await controller(container).start(_monday, 180);
      final endsAt = running(container)!.endsAt;
      now = now.add(const Duration(seconds: 60));

      await controller(container).adjust(15);
      expect(
        running(container)!.endsAt,
        endsAt.add(const Duration(seconds: 15)),
      );
      expect(running(container)!.totalSeconds, 180);

      now = now.subtract(const Duration(seconds: 60));
      await controller(container).adjust(15);
      expect(running(container)!.totalSeconds, 210);
      expect(
        (await open().read(restTimerProvider.future))!.endsAt,
        running(container)!.endsAt,
      );
    },
  );

  test('taking time off near zero ends the rest once', () async {
    final container = open();
    await controller(container).start(_monday, 180);
    now = now.add(const Duration(seconds: 170));

    await controller(container).adjust(-15);
    await controller(container).adjust(-15);
    expect(running(container), isNull);
    expect(stored, isNull);
    expect(clears, 1);
  });

  test('a new rest replaces the one on another day', () async {
    final container = open();
    await controller(container).start(_monday, 180);
    await controller(container).start(_tuesday, 90);
    expect(running(container)!.day, _tuesday);
    expect((await open().read(restTimerProvider.future))!.day, _tuesday);
  });

  test('a rest started while the stored one loads wins', () async {
    await controller(open()).start(_monday, 180);
    final old = stored;
    final loading = Completer<Object?>();
    final container = open(
      RestTimerStore(
        readValue: () => loading.future,
        writeValue: (value) async => stored = value,
      ),
    );
    container.listen(restTimerProvider, (_, _) {});
    await controller(container).start(_tuesday, 90);
    loading.complete(old);
    await pumpEventQueue();
    expect(running(container)!.day, _tuesday);
  });

  test('a rest cleared while the stored one loads stays cleared', () async {
    await controller(open()).start(_monday, 180);
    final container = open();
    await controller(container).clear();
    await pumpEventQueue();
    expect(running(container), isNull);
    expect(stored, isNull);
  });

  test('broken storage leaves the timer running', () async {
    final container = open(
      RestTimerStore(
        readValue: () async => throw StateError('closed'),
        writeValue: (_) async => throw StateError('closed'),
      ),
    );
    await controller(container).start(_monday, 180);
    await controller(container).adjust(15);
    await pumpEventQueue();
    expect(running(container)!.secondsLeft(now), 195);
    await controller(container).clear();
    expect(running(container), isNull);
  });

  test('changes are stored in order', () async {
    final slow = Completer<void>();
    var writes = 0;
    final container = open(
      RestTimerStore(
        readValue: () async => null,
        writeValue: (value) async {
          if (writes++ == 0) await slow.future;
          stored = value;
        },
      ),
    );
    final started = controller(container).start(_monday, 180);
    final cleared = controller(container).clear();
    await pumpEventQueue();
    slow.complete();
    await Future.wait([started, cleared]);
    expect(stored, isNull);
  });

  testWidgets('a write lands after one that never completes', (tester) async {
    var writes = 0;
    final container = open(
      RestTimerStore(
        readValue: () async => null,
        writeValue: (value) {
          if (writes++ == 0) return Completer<void>().future;
          stored = value;
          return Future.value();
        },
      ),
    );
    unawaited(controller(container).start(_monday, 180));
    unawaited(controller(container).start(_tuesday, 90));
    await tester.pump(const Duration(seconds: 3));
    expect(RestTimer.fromJson(stored)?.day, _tuesday);
    container.dispose();
  });

  testWidgets('a rest that ends keeps a newer one from another tab', (
    tester,
  ) async {
    final clock = tester.binding.clock;
    final container = ProviderContainer(
      overrides: [
        restTimerStoreProvider.overrideWithValue(memoryStore()),
        restClockProvider.overrideWithValue(clock.now),
      ],
    );
    unawaited(controller(container).start(_monday, 3));
    await tester.pump();
    final newer = RestTimer(
      day: _tuesday,
      endsAt: clock.now().add(const Duration(seconds: 90)),
      totalSeconds: 90,
    ).toJson();
    stored = newer;
    await tester.pump(const Duration(seconds: 5));
    expect(running(container), isNull);
    expect(stored, newer);
    container.dispose();
  });

  testWidgets('the timer ends by itself once', (tester) async {
    final clock = tester.binding.clock;
    final container = ProviderContainer(
      overrides: [
        restTimerStoreProvider.overrideWithValue(memoryStore()),
        restClockProvider.overrideWithValue(clock.now),
      ],
    );
    addTearDown(container.dispose);
    final seen = <int?>[];
    container.listen(restTimerProvider, (_, next) {
      seen.add(next.value?.secondsLeft(clock.now()));
    });
    await tester.pump();
    unawaited(controller(container).start(_monday, 3));
    await tester.pump();
    seen.clear();
    await tester.pump(const Duration(seconds: 10));
    expect(seen, [2, 1, null]);
    expect(clears, 1);
  });
}
