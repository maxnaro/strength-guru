import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/db/queries.dart';
import 'package:strength_guru/platform/rest_presence.dart';
import 'package:strength_guru/providers.dart';
import 'package:strength_guru/services/rest_timer.dart';

import 'phone_harness.dart';

const _compoundRest = Duration(seconds: 180);
const _wide = Size(1200, 900);

class _FakePresence implements RestPresence {
  final calls = <String>[];
  int stops = 0;

  bool get awake =>
      calls.lastWhere(
        (call) => call == 'awake' || call == 'release',
        orElse: () => 'release',
      ) ==
      'awake';

  int count(String call) => calls.where((made) => made == call).length;

  @override
  Future<void> keepAwake() async => calls.add('awake');

  @override
  Future<void> release() async => calls.add('release');

  @override
  void prepareSound() => calls.add('prepare');

  @override
  void playEnd() => calls.add('play');

  @override
  void stopSound() => stops++;
}

class _BrokenPresence implements RestPresence {
  int calls = 0;

  Never _fail() {
    calls++;
    throw StateError('refused');
  }

  @override
  Future<void> keepAwake() => _fail();

  @override
  Future<void> release() async => _fail();

  @override
  void prepareSound() => _fail();

  @override
  void playEnd() => _fail();

  @override
  void stopSound() => _fail();
}

void main() {
  late _FakePresence presence;

  setUp(() => presence = _FakePresence());

  Future<PhoneHarness> open(
    WidgetTester tester, {
    bool sound = false,
    Size size = phone,
    Object? storedRest,
  }) async {
    final harness = PhoneHarness(tester)
      ..presence = presence
      ..storedRest = storedRest;
    await harness.open(size: size, fullApp: true);
    if (sound) {
      await harness.db.setSetting('rest_sound', 'on');
      await harness.settle();
    }
    return harness;
  }

  void enter(WidgetTester tester, List<AppLifecycleState> states) {
    for (final state in states) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  void hide(WidgetTester tester) {
    enter(tester, [AppLifecycleState.inactive, AppLifecycleState.hidden]);
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
  }

  void show(WidgetTester tester) =>
      enter(tester, [AppLifecycleState.inactive, AppLifecycleState.resumed]);

  RestTimer? timer(PhoneHarness harness) =>
      harness.container.read(restTimerProvider).value;

  RestTimerController controller(PhoneHarness harness) =>
      harness.container.read(restTimerProvider.notifier);

  Future<void> selectTab(PhoneHarness harness, int tab) async {
    harness.container.read(tabIndexProvider.notifier).state = tab;
    await harness.settle();
  }

  group('screen', () {
    for (final (name, size) in [('phone', phone), ('wide screen', _wide)]) {
      testWidgets('stays awake once per rest on a $name', (tester) async {
        final harness = await open(tester, size: size);
        expect(presence.calls, isEmpty);
        await harness.log(1);
        expect(presence.calls, ['awake']);
        await controller(harness).adjust(-15);
        await controller(harness).adjust(15);
        await harness.settle();
        expect(presence.calls, ['awake']);
        await tester.pump(_compoundRest);
        expect(timer(harness), isNull);
        expect(presence.calls, ['awake', 'release']);
        await harness.close();
      });
    }

    testWidgets('is asked for again by the next set, not by an adjustment', (
      tester,
    ) async {
      final harness = await open(tester);
      await harness.log(1);
      await harness.tap(button('Add 15 seconds of rest'));
      await harness.tap(button('Take 15 seconds off rest'));
      expect(presence.calls, ['awake']);
      await harness.log(2);
      expect(presence.calls, ['awake', 'awake']);
      await harness.tap(button('Skip rest'));
      expect(presence.calls, ['awake', 'awake', 'release']);
      await harness.close();
    });

    testWidgets('is released when rest is skipped or the workout closes', (
      tester,
    ) async {
      final harness = await open(tester);
      await harness.log(1);
      await harness.tap(button('Skip rest'));
      expect(presence.calls, ['awake', 'release']);
      await harness.log(2);
      expect(presence.awake, isTrue);
      await harness.close();
      expect(presence.awake, isFalse);
    });

    testWidgets('is released by a set logged with the timer off', (
      tester,
    ) async {
      final harness = await open(tester, sound: true);
      await harness.log(1);
      await harness.db.setSetting('rest_timer', 'off');
      await harness.settle();
      await harness.log(2);
      expect(timer(harness), isNull);
      expect(presence.awake, isFalse);
      await tester.pump(_compoundRest);
      expect(presence.count('play'), 0);
      expect(presence.count('prepare'), 1);
      await harness.close();
    });

    testWidgets('stays awake on another day but not on another tab', (
      tester,
    ) async {
      final harness = await open(tester);
      await harness.log(1);
      harness.request(Uri.parse('/?w=0&d=1'));
      await harness.settle();
      expect(presence.calls, ['awake']);
      await selectTab(harness, 1);
      expect(presence.calls, ['awake', 'release']);
      await selectTab(harness, 0);
      expect(presence.calls, ['awake', 'release', 'awake']);
      await controller(harness).clear();
      await harness.close();
    });

    testWidgets('is released at once when hidden and requested on return', (
      tester,
    ) async {
      final harness = await open(tester);
      await harness.log(1);
      enter(tester, [AppLifecycleState.inactive]);
      expect(presence.calls, ['awake']);
      hide(tester);
      expect(presence.calls, ['awake', 'release']);
      show(tester);
      expect(presence.calls, ['awake', 'release', 'awake']);
      await harness.close();
    });

    testWidgets('is not requested on return after rest ended', (tester) async {
      final harness = await open(tester);
      await harness.log(1);
      hide(tester);
      await tester.pump(_compoundRest);
      show(tester);
      await harness.settle();
      expect(presence.calls, ['awake', 'release']);
      await harness.close();
    });

    testWidgets('stays awake for a rest that was still running', (
      tester,
    ) async {
      final harness = await open(
        tester,
        storedRest: RestTimer(
          day: const DayKey('plan', 0, 0),
          endsAt: tester.binding.clock.now().add(const Duration(seconds: 90)),
          totalSeconds: 90,
        ).toJson(),
      );
      expect(presence.calls, ['awake']);
      await harness.close();
    });
  });

  group('sound', () {
    for (final (name, size) in [('phone', phone), ('wide screen', _wide)]) {
      testWidgets('plays once when rest ends on a $name', (tester) async {
        final harness = await open(tester, sound: true, size: size);
        await harness.log(1);
        expect(presence.count('prepare'), 1);
        await tester.pump(const Duration(seconds: 170));
        expect(presence.count('play'), 0);
        await tester.pump(const Duration(seconds: 10));
        await harness.settle();
        expect(presence.count('play'), 1);
        await harness.close();
      });
    }

    testWidgets('stops when rest is skipped or ends while hidden', (
      tester,
    ) async {
      final harness = await open(tester, sound: true);
      await harness.log(1);
      expect(presence.stops, 0);
      await harness.tap(button('Skip rest'));
      expect(presence.stops, 1);
      await harness.log(2);
      hide(tester);
      await tester.pump(_compoundRest);
      expect(presence.stops, 2);
      show(tester);
      await harness.close();
    });

    testWidgets('stops when a set cannot be saved and nothing is resting', (
      tester,
    ) async {
      final harness = await open(tester, sound: true);
      harness.db.mutationDispatcher = (_, _) async => throw StateError('full');
      await harness.log(1);
      expect(find.textContaining('full'), findsOneWidget);
      expect(presence.count('prepare'), 1);
      expect(presence.stops, 1);

      harness.db.mutationDispatcher = null;
      await harness.log(1);
      harness.db.mutationDispatcher = (_, _) async => throw StateError('full');
      await harness.log(2);
      expect(timer(harness), isNotNull);
      expect(presence.count('prepare'), 3);
      expect(presence.stops, 1);
      await harness.close();
    });

    testWidgets('plays on another tab', (tester) async {
      final harness = await open(tester, sound: true);
      await harness.log(1);
      await selectTab(harness, 1);
      await tester.pump(_compoundRest);
      expect(presence.count('play'), 1);
      await harness.close();
    });

    testWidgets('is off by default', (tester) async {
      final harness = await open(tester);
      await harness.log(1);
      await tester.pump(_compoundRest);
      expect(timer(harness), isNull);
      expect(presence.count('prepare'), 0);
      expect(presence.count('play'), 0);
      await harness.close();
    });

    testWidgets('stays silent when rest is skipped or adjusted to zero', (
      tester,
    ) async {
      final harness = await open(tester, sound: true);
      await harness.log(1);
      await harness.tap(button('Skip rest'));
      await tester.pump(_compoundRest);
      await harness.log(2);
      await tester.pump(const Duration(seconds: 170));
      await harness.tap(button('Take 15 seconds off rest'));
      expect(timer(harness), isNull);
      await tester.pump(_compoundRest);
      expect(presence.count('play'), 0);
      await harness.close();
    });

    testWidgets('stays silent when rest ends while hidden', (tester) async {
      final harness = await open(tester, sound: true);
      await harness.log(1);
      hide(tester);
      await tester.pump(_compoundRest);
      show(tester);
      await harness.settle();
      expect(timer(harness), isNull);
      expect(presence.count('play'), 0);
      await harness.close();
    });

    testWidgets('stays silent when a late timer finds rest long over', (
      tester,
    ) async {
      final harness = await open(tester, sound: true);
      final day = harness.day;
      var ahead = Duration.zero;
      final container = harness.container;
      harness.clockAhead = () => ahead;
      unawaited(container.read(restTimerProvider.notifier).start(day, 60));
      await tester.pump(const Duration(milliseconds: 100));
      ahead = const Duration(minutes: 5);
      await tester.pump(const Duration(seconds: 1));
      expect(timer(harness), isNull);
      expect(presence.count('play'), 0);
      await harness.close();
    });

    testWidgets('stays silent when a frozen page returns after rest ended', (
      tester,
    ) async {
      final harness = await open(tester, sound: true);
      var ahead = Duration.zero;
      harness.clockAhead = () => ahead;
      await controller(harness).start(harness.day, 60);
      hide(tester);
      ahead = const Duration(seconds: 60);
      show(tester);
      expect(timer(harness), isNull);
      await tester.pump(const Duration(seconds: 2));
      expect(presence.count('awake'), 1);
      expect(presence.count('play'), 0);
      await harness.close();
    });

    testWidgets('stays silent for a rest that ended before the app opened', (
      tester,
    ) async {
      final harness = await open(
        tester,
        sound: true,
        storedRest: RestTimer(
          day: const DayKey('plan', 0, 0),
          endsAt: tester.binding.clock.now().subtract(
            const Duration(seconds: 1),
          ),
          totalSeconds: 90,
        ).toJson(),
      );
      await tester.pump(const Duration(seconds: 5));
      expect(presence.calls, isEmpty);
      await harness.close();
    });
  });

  testWidgets('a browser that refuses leaves the timer running', (
    tester,
  ) async {
    final broken = _BrokenPresence();
    final harness = PhoneHarness(tester)..presence = broken;
    await harness.open(fullApp: true);
    await harness.db.setSetting('rest_sound', 'on');
    await harness.settle();
    await harness.log(1);
    expect(timer(harness), isNotNull);
    expect(broken.calls, 2);
    await tester.pump(_compoundRest);
    await harness.settle();
    expect(timer(harness), isNull);
    expect(broken.calls, 5);
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.takeException(), isNull);
    await harness.close();
  });

  group('wake hold', () {
    late List<Completer<String>> requests;
    late List<String> released;
    late Map<String, void Function()> browserReleases;
    late WakeHold<String> hold;

    setUp(() {
      requests = [];
      released = [];
      browserReleases = {};
      hold = WakeHold(
        request: () {
          requests.add(Completer());
          return requests.last.future;
        },
        release: (lock) async => released.add(lock),
        onReleased: (lock, released) => browserReleases[lock] = released,
      );
    });

    test('releases a lock granted after it was dropped', () async {
      final held = hold.hold();
      await hold.drop();
      requests.single.complete('late');
      await held;
      expect(released, ['late']);
    });

    test('keeps only the newest lock', () async {
      final first = hold.hold();
      await hold.drop();
      final second = hold.hold();
      requests[1].complete('second');
      await second;
      requests[0].complete('first');
      await first;
      expect(released, ['first']);
      await hold.drop();
      await hold.drop();
      expect(released, ['first', 'second']);
    });

    test('a refused request can be repeated', () async {
      final refused = hold.hold();
      requests.single.completeError(StateError('refused'));
      await refused;
      final held = hold.hold();
      requests.last.complete('second');
      await held;
      await hold.drop();
      expect(released, ['second']);
    });

    test('a failing release is ignored', () async {
      final failing = WakeHold<String>(
        request: () async => 'lock',
        release: (_) => throw StateError('gone'),
        onReleased: (_, _) {},
      );
      await failing.hold();
      await failing.drop();
    });

    test('holding again keeps the lock or the request it has', () async {
      final held = hold.hold();
      await hold.hold();
      expect(requests, hasLength(1));
      requests.single.complete('first');
      await held;
      await hold.hold();
      expect(requests, hasLength(1));
      expect(released, isEmpty);
    });

    test('asks once for each lock the browser releases', () async {
      final held = hold.hold();
      requests[0].complete('first');
      await held;
      browserReleases['first']!();
      browserReleases['first']!();
      expect(requests, hasLength(2));
      requests[1].complete('second');
      await pumpEventQueue();
      browserReleases['second']!();
      expect(requests, hasLength(3));
      requests[2].completeError(StateError('refused'));
      await pumpEventQueue();
      expect(requests, hasLength(3));
      await hold.drop();
      expect(released, isEmpty);
    });

    test('does not ask after its own release', () async {
      final held = hold.hold();
      requests.single.complete('first');
      await held;
      await hold.drop();
      browserReleases['first']!();
      expect(requests, hasLength(1));
    });
  });

  group('end tone', () {
    late List<String> calls;
    late EndTone tone;

    setUp(() {
      calls = [];
      tone = EndTone(
        resume: () async => calls.add('resume'),
        play: () => calls.add('play'),
        suspend: () async => calls.add('suspend'),
      );
    });

    testWidgets('suspends after the whole tone', (tester) async {
      unawaited(tone.prepare());
      unawaited(tone.playOnce());
      unawaited(tone.stop());
      await tester.pump(const Duration(seconds: 1));
      expect(calls, ['resume', 'resume', 'play']);
      await tester.pump(EndTone.length);
      expect(calls, ['resume', 'resume', 'play', 'suspend']);
    });

    testWidgets('stays ready when the next set is logged during the tone', (
      tester,
    ) async {
      unawaited(tone.playOnce());
      await tester.pump(const Duration(milliseconds: 100));
      unawaited(tone.prepare());
      await tester.pump(EndTone.length);
      expect(calls, ['resume', 'play', 'resume']);
      unawaited(tone.stop());
      expect(calls.last, 'suspend');
    });

    testWidgets('a refused resume plays nothing and suspends', (tester) async {
      final refused = EndTone(
        resume: () async => throw StateError('refused'),
        play: () => calls.add('play'),
        suspend: () async => calls.add('suspend'),
      );
      await refused.playOnce();
      expect(calls, ['suspend']);
    });
  });
}
