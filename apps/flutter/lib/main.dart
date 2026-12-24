import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import 'platform/lifecycle.dart';
import 'platform/download.dart';
import 'platform/workout_location.dart';
import 'models/workout_route.dart';
import 'services/account_session.dart';
import 'services/api.dart';
import 'services/browser_sync.dart';
import 'widgets/sync_status.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';
import 'seed/seeder.dart';
import 'theme/tokens.dart';
import 'theme/sg_atoms.dart';
import 'theme/sg_reveal.dart';
import 'screens/body_weight_screen.dart';
import 'screens/log_screen.dart';
import 'screens/invitations_screen.dart';
import 'screens/meso_screen.dart';

import 'screens/account_profile_screen.dart';
import 'screens/weekly_review_screen.dart';
import 'theme/app_shell.dart';
import 'widgets/brand_mark.dart';

void main() {
  configureWorkoutLocation();
  runApp(
    kIsWeb
        ? const _AccountGate()
        : const ProviderScope(child: StrengthGuruApp()),
  );
}

class _AccountGate extends StatefulWidget {
  const _AccountGate();

  @override
  State<_AccountGate> createState() => _AccountGateState();
}

class _AccountGateState extends State<_AccountGate> {
  late final AccountSession session;

  @override
  void initState() {
    super.initState();
    session = AccountSession()..addListener(_changed);
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final connection = session.connection;
    if (connection != null && !session.isInvitation) {
      return ProviderScope(
        key: ObjectKey(connection),
        overrides: [
          accountIdProvider.overrideWithValue(connection.id),
          accountOwnerProvider.overrideWithValue(connection.isOwner),
          apiProvider.overrideWithValue(connection.api),
          invalidateBrowserAccountProvider.overrideWithValue(
            connection.invalidate,
          ),
        ],
        child: StrengthGuruApp(signOut: session.signOut),
      );
    }
    return AppShell(
      home: Builder(
        builder: (context) => session.checking
            ? const TrainingSplash()
            : Scaffold(
                body: Stack(
                  children: [
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const BrandMark(height: 132),
                            const SizedBox(height: 12),
                            Text(
                              'Strength Guru',
                              style: SGText.display(
                                26,
                                color: pal(context).text,
                              ),
                            ),
                            if (connection != null)
                              const Text('You are signed in.')
                            else if (session.isInvitation &&
                                !session.logoutPending)
                              Text(
                                session.inviteToken == null
                                    ? 'This invitation link is incomplete.'
                                    : 'Sign in to accept your invitation.',
                                textAlign: TextAlign.center,
                                style: SGText.body(
                                  14,
                                  color: pal(context).textDim,
                                ),
                              )
                            else if (!session.logoutPending)
                              Text(
                                'Signing in opens your own training. '
                                'Your first sign-in creates a private account.',
                                textAlign: TextAlign.center,
                                style: SGText.body(
                                  14,
                                  color: pal(context).textDim,
                                ),
                              ),
                            if (session.error case final error?) ...[
                              const SizedBox(height: 12),
                              Semantics(
                                liveRegion: true,
                                child: Text(
                                  error,
                                  textAlign: TextAlign.center,
                                  style: SGText.body(
                                    14,
                                    color: pal(context).accent,
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 20),
                            SGButton.solid(
                              label: session.logoutPending
                                  ? 'Retry sign-out'
                                  : connection != null
                                  ? 'Open training'
                                  : session.isInvitation &&
                                        session.inviteToken == null
                                  ? 'Return to sign in'
                                  : 'Sign in',
                              onTap: session.busy
                                  ? null
                                  : session.logoutPending
                                  ? session.signOut
                                  : connection != null ||
                                        (session.isInvitation &&
                                            session.inviteToken == null)
                                  ? session.openTraining
                                  : session.signIn,
                            ),
                          ],
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.topRight,
                      child: SafeArea(child: const ThemePicker()),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

class StrengthGuruApp extends ConsumerStatefulWidget {
  const StrengthGuruApp({super.key, this.signOut});
  final Future<void> Function()? signOut;
  @override
  ConsumerState<StrengthGuruApp> createState() => _StrengthGuruAppState();
}

class _StrengthGuruAppState extends ConsumerState<StrengthGuruApp> {
  late Future<void> _seedFuture;
  final messenger = GlobalKey<ScaffoldMessengerState>();
  StreamSubscription<ProjectionUpdate>? _projectionUpdates;
  String _legacyStatus = 'none';

  @override
  void dispose() {
    _projectionUpdates?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    final db = ref.read(dbProvider);
    final sync = ref.read(syncClientProvider);
    _seedFuture = sync == null ? Seeder.seedIfEmpty(db) : _openBrowser(sync);
    if (sync != null) {
      sync.onError = (error) => messenger.currentState?.showSnackBar(
        SnackBar(content: Text('$error')),
      );
      _projectionUpdates = sync.projectionUpdates.stream.listen(
        _refreshProjectionProviders,
      );
    }
    requestPersistentStorage();
  }

  void _refreshProjectionProviders(ProjectionUpdate update) {
    final tables = update.tables;
    if (tables.contains('exercises')) ref.invalidate(allExercisesProvider);
    if (tables.contains('exercises') ||
        tables.contains('exercise_slots') ||
        tables.contains('day_overrides')) {
      ref.invalidate(dayPlanProvider);
      ref.invalidate(programDayExercisesProvider);
    }
    if (tables.contains('week_targets')) ref.invalidate(weekTargetsProvider);
    if (update.replaced) {
      ref.invalidate(sessionLogProvider);
      ref.invalidate(mesoSessionLogsProvider);
    } else {
      for (final session in update.sessions) {
        ref.invalidate(
          sessionLogProvider(
            DayKey(session.mesoId, session.weekIdx, session.dayIdx),
          ),
        );
      }
      for (final mesoId in {
        for (final session in update.sessions) session.mesoId,
      }) {
        ref.invalidate(mesoSessionLogsProvider(mesoId));
      }
    }
  }

  Future<void> _openBrowser(BrowserSync sync) async {
    _legacyStatus = await sync.legacyStatus();
    if (_legacyStatus == 'none') await sync.initialize();
  }

  Widget _legacyRecovery(BrowserSync sync) => Builder(
    builder: (context) => Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _legacyStatus == 'adoptable'
                    ? 'Training data from before sign-in is saved on this device. Use it with this account or download a copy.'
                    : 'Training data from before sign-in is saved on this device. Download a copy to recover it.',
                style: SGText.body(14, color: pal(context).textDim),
              ),
              if (_legacyStatus == 'adoptable')
                SGButton.solid(
                  label: 'Use saved training data',
                  onTap: () => _finishLegacy(sync, adopt: true),
                ),
              SGButton.soft(
                label: 'Download saved data',
                color: pal(context).accent,
                onTap: () async {
                  try {
                    final data = await sync.exportLegacy();
                    await downloadBytes(
                      Uint8List.fromList(utf8.encode(data)),
                      'strength-guru-legacy.json',
                      'application/json',
                    );
                  } catch (error) {
                    messenger.currentState?.showSnackBar(
                      SnackBar(content: Text('$error')),
                    );
                  }
                },
              ),
              SGButton.ghost(
                label: 'Continue',
                color: pal(context).textDim,
                onTap: () => _finishLegacy(sync, adopt: false),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  void _finishLegacy(BrowserSync sync, {required bool adopt}) {
    setState(() {
      _seedFuture = Future(() async {
        if (adopt && !await sync.adoptLegacy()) {
          throw StateError(
            'The server changed or this account already has a local copy.',
          );
        }
        _legacyStatus = 'none';
        await sync.initialize();
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return AppShell(
      messengerKey: messenger,
      home: FutureBuilder(
        future: _seedFuture,
        builder: (ctx, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const TrainingSplash();
          }
          if (snap.hasError) {
            return Scaffold(
              body: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'Could not open training data: ${snap.error}',
                      style: SGText.body(14, color: pal(ctx).accent),
                    ),
                    SGButton.solid(
                      label: 'Retry',
                      onTap: () => setState(() {
                        final sync = ref.read(syncClientProvider);
                        _seedFuture = sync == null
                            ? Seeder.seedIfEmpty(ref.read(dbProvider))
                            : _openBrowser(sync);
                      }),
                    ),
                    if (kIsWeb)
                      SGButton.ghost(
                        label: 'Recover comparison data',
                        color: pal(ctx).textDim,
                        onTap: () {
                          final sync = ref.read(syncClientProvider);
                          if (sync != null) {
                            showArchivedFlutterRecovery(ctx, sync);
                          }
                        },
                      ),
                    if (widget.signOut != null)
                      SGButton.ghost(
                        label: 'Sign out',
                        color: pal(ctx).textDim,
                        onTap: () => signOutForgettingBodyWeight(
                          ctx,
                          ref,
                          widget.signOut!,
                        ),
                      ),
                  ],
                ),
              ),
            );
          }
          if (_legacyStatus != 'none') {
            return _legacyRecovery(ref.read(syncClientProvider)!);
          }
          return RootScaffold(signOut: widget.signOut);
        },
      ),
    );
  }
}

class RootScaffold extends ConsumerStatefulWidget {
  const RootScaffold({super.key, this.signOut});
  final Future<void> Function()? signOut;

  @override
  ConsumerState<RootScaffold> createState() => _RootScaffoldState();
}

class _RootScaffoldState extends ConsumerState<RootScaffold> {
  late WorkoutRoute _route;
  WorkoutRoute _workout = WorkoutRoute(Uri(path: '/'));
  late final AppLifecycleListener _lifecycle;
  DateTime _lastVisible = DateTime.now();
  late final void Function() _stopWatching;
  final _visited = <int>{};
  late final _mesoScreen = MesoScreen(
    onOpenLog: (day) => _navigate(WorkoutRoute.session(day)),
  );

  @override
  void initState() {
    super.initState();
    _route = _readRoute(restored: restoredWorkoutLocation());
    _lifecycle = AppLifecycleListener(onResume: _resume);
    _stopWatching = watchWorkoutLocation(() {
      final route = _readRoute();
      setState(() => _route = route);
      ref.read(tabIndexProvider.notifier).state = route.tab;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(tabIndexProvider.notifier).state = _route.tab;
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _stopWatching();
    super.dispose();
  }

  void _resume() {
    final now = DateTime.now();
    final changed = !DateUtils.isSameDay(_lastVisible, now);
    _lastVisible = now;
    if (!changed) return;
    ref.invalidate(todayKeyProvider);
    if (_route.tab != 0) _workout = WorkoutRoute(Uri(path: '/'));
    final destination = _route.reopenDestination;
    if (destination != null) _navigate(destination, replace: true);
  }

  WorkoutRoute _readRoute({bool restored = false}) {
    final route = WorkoutRoute(workoutLocation());
    final redirect =
        route.retiredDestination ?? (restored ? route.reopenDestination : null);
    if (redirect == null) return route;
    writeWorkoutLocation(redirect, replace: true);
    return WorkoutRoute(redirect);
  }

  Uri _tabLocation(int index) => index == 0
      ? _workout.uri
      : Uri(
          path: switch (index) {
            1 => '/plan',
            2 => '/progress',
            3 => '/profile',
            _ => '/',
          },
        );

  void _navigate(Uri uri, {bool replace = false}) {
    writeWorkoutLocation(uri, replace: replace);
    setState(() => _route = WorkoutRoute(uri));
    if (ref.read(tabIndexProvider) != _route.tab) {
      ref.read(tabIndexProvider.notifier).state = _route.tab;
    }
  }

  @override
  Widget build(BuildContext context) {
    final index = _route.tab;
    ref.listen(tabIndexProvider, (_, next) {
      if (_route.tab != next) _navigate(_tabLocation(next));
    });
    ref.listen(workoutRequestProvider, (_, next) {
      if (next != null) _navigate(next);
    });
    final desktop = MediaQuery.sizeOf(context).width >= 900;
    final invitations = _route.uri.path == '/settings/invitations';
    _visited.add(index);
    if (index == 0) _workout = _route;

    void selectTab(int next) {
      if (next != index || invitations) _navigate(_tabLocation(next));
    }

    final screens = [
      LogScreen(route: _workout, onNavigate: _navigate),
      _mesoScreen,
      if (index == 2) const _ProgressTab() else const SizedBox.shrink(),
      if (invitations)
        const InvitationsScreen()
      else
        AccountProfileScreen(
          signOut: widget.signOut == null
              ? null
              : () =>
                    signOutForgettingBodyWeight(context, ref, widget.signOut!),
          onAppearance: () => AppShell.editAppearance(context),
          onInvitations: () => _navigate(Uri(path: '/settings/invitations')),
        ),
    ];

    final content = Column(
      children: [
        if ((!desktop && index == 3) || invitations)
          Row(
            children: [
              if (invitations) BackButton(onPressed: () => selectTab(3)),
              if (!desktop) ...[
                const Expanded(child: SyncStatus()),
                const ThemePicker(),
              ],
            ],
          ),
        Expanded(
          child: SGReveal(
            trigger: index,
            background: pal(context).bg,
            child: IndexedStack(
              index: index,
              children: [
                for (var i = 0; i < screens.length; i++)
                  if (_visited.contains(i))
                    TickerMode(enabled: i == index, child: screens[i])
                  else
                    const SizedBox.shrink(),
              ],
            ),
          ),
        ),
      ],
    );

    return Scaffold(
      body: SafeArea(
        child: Row(
          children: [
            if (desktop)
              SGNavigationRail(
                currentIndex: index,
                onTabChanged: selectTab,
                footer: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [const ThemePicker(), const SyncStatus()],
                ),
              ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: desktop ? 875 : 680),
                  child: content,
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: desktop
          ? null
          : SGTabBar(currentIndex: index, onTabChanged: selectTab),
    );
  }
}

class _ProgressTab extends ConsumerWidget {
  const _ProgressTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(activeMesoProvider)
        .when(
          loading: () => const Center(child: LoadingMark()),
          error: (error, _) =>
              Center(child: Text('Could not load your plan: $error')),
          data: (meso) => meso == null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('No active plan', style: SGText.display(24)),
                      const SizedBox(height: 16),
                      SGButton.solid(
                        label: 'Choose a plan',
                        onTap: () =>
                            ref.read(tabIndexProvider.notifier).state = 1,
                      ),
                    ],
                  ),
                )
              : MediaQuery.sizeOf(context).width >= 1045
              ? Column(
                  children: [
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => WeeklyReviewScreen(
                              meso: meso,
                              initialWeek: ref.read(todayKeyProvider)?.weekIdx,
                            ),
                          ),
                        ),
                        child: const Text('Weekly volume'),
                      ),
                    ),
                    Expanded(
                      child: BlockReportScreen(
                        key: ValueKey(meso.id),
                        meso: meso,
                        embedded: true,
                      ),
                    ),
                  ],
                )
              : WeeklyReviewScreen(
                  key: ValueKey(meso.id),
                  meso: meso,
                  initialWeek: ref.watch(todayKeyProvider)?.weekIdx,
                ),
        );
  }
}
