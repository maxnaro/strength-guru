import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import 'platform/lifecycle.dart';
import 'platform/account_browser.dart';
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
import 'screens/log_screen.dart';
import 'screens/invitations_screen.dart';
import 'screens/meso_screen.dart';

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
    return MaterialApp(
      title: 'Strength Guru',
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      home: session.checking
          ? const _SplashScreen()
          : Scaffold(
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Image.asset(
                            'assets/images/logo.png',
                            width: 72,
                            height: 96,
                            fit: BoxFit.contain,
                            excludeFromSemantics: true,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Strength Guru',
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      if (connection != null)
                        const Text('You are signed in.')
                      else if (session.isInvitation && !session.logoutPending)
                        Text(
                          session.inviteToken == null
                              ? 'This invitation link is incomplete.'
                              : 'Sign in to accept your invitation.',
                          textAlign: TextAlign.center,
                        ),
                      if (session.error case final error?) ...[
                        const SizedBox(height: 12),
                        Semantics(
                          liveRegion: true,
                          child: Text(error, textAlign: TextAlign.center),
                        ),
                      ],
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: session.busy
                            ? null
                            : session.logoutPending
                            ? session.signOut
                            : connection != null ||
                                  (session.isInvitation &&
                                      session.inviteToken == null)
                            ? session.openTraining
                            : session.signIn,
                        child: Text(
                          session.logoutPending
                              ? 'Retry sign-out'
                              : connection != null
                              ? 'Open training'
                              : session.isInvitation &&
                                    session.inviteToken == null
                              ? 'Return to sign in'
                              : 'Sign in',
                        ),
                      ),
                    ],
                  ),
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

  late final _preferences = AccountBrowser(({signedOut}) {});
  late ThemeMode _themeMode = switch (_preferences.read('sg-theme')) {
    'dark' => ThemeMode.dark,
    'light' => ThemeMode.light,
    _ => ThemeMode.system,
  };

  void _setTheme(ThemeMode mode) {
    _preferences.write(
      'sg-theme',
      mode == ThemeMode.system ? 'auto' : mode.name,
    );
    setState(() => _themeMode = mode);
  }

  String _legacyStatus = 'none';

  @override
  void dispose() {
    _projectionUpdates?.cancel();
    _preferences.dispose();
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

  Widget _legacyRecovery(BrowserSync sync) => Scaffold(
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
            ),
            if (_legacyStatus == 'adoptable')
              FilledButton(
                onPressed: () => _finishLegacy(sync, adopt: true),
                child: const Text('Use saved training data'),
              ),
            TextButton(
              onPressed: () async {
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
              child: const Text('Download saved data'),
            ),
            TextButton(
              onPressed: () => _finishLegacy(sync, adopt: false),
              child: const Text('Continue'),
            ),
          ],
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
    return MaterialApp(
      title: 'StrengthGuru',
      scaffoldMessengerKey: messenger,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: _themeMode,
      home: FutureBuilder(
        future: _seedFuture,
        builder: (ctx, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const _SplashScreen();
          }
          if (snap.hasError) {
            return Scaffold(
              body: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('Could not open training data: ${snap.error}'),
                    TextButton(
                      onPressed: () => setState(() {
                        final sync = ref.read(syncClientProvider);
                        _seedFuture = sync == null
                            ? Seeder.seedIfEmpty(ref.read(dbProvider))
                            : _openBrowser(sync);
                      }),
                      child: const Text('Retry'),
                    ),
                    if (kIsWeb)
                      TextButton(
                        onPressed: () {
                          final sync = ref.read(syncClientProvider);
                          if (sync != null) {
                            showArchivedFlutterRecovery(context, sync);
                          }
                        },
                        child: const Text('Recover comparison data'),
                      ),
                    if (widget.signOut != null)
                      TextButton(
                        onPressed: widget.signOut,
                        child: const Text('Sign out'),
                      ),
                  ],
                ),
              ),
            );
          }
          if (_legacyStatus != 'none') {
            return _legacyRecovery(ref.read(syncClientProvider)!);
          }
          return RootScaffold(
            signOut: widget.signOut,
            themeControl: PopupMenuButton<ThemeMode>(
              tooltip: 'Theme',
              initialValue: _themeMode,
              onSelected: _setTheme,
              icon: const Icon(Icons.contrast, size: 18),
              itemBuilder: (context) => const [
                PopupMenuItem(value: ThemeMode.system, child: Text('Auto')),
                PopupMenuItem(value: ThemeMode.light, child: Text('Light')),
                PopupMenuItem(value: ThemeMode.dark, child: Text('Dark')),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();
  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Scaffold(
      backgroundColor: p.bg,
      body: Center(child: CircularProgressIndicator(color: p.accent)),
    );
  }
}

class RootScaffold extends ConsumerStatefulWidget {
  const RootScaffold({super.key, this.signOut, required this.themeControl});
  final Widget themeControl;
  final Future<void> Function()? signOut;

  @override
  ConsumerState<RootScaffold> createState() => _RootScaffoldState();
}

class _RootScaffoldState extends ConsumerState<RootScaffold> {
  late WorkoutRoute _route;
  late final void Function() _stopWatching;
  final _visited = <int>{};

  @override
  void initState() {
    super.initState();
    _route = _readRoute();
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
    _stopWatching();
    super.dispose();
  }

  WorkoutRoute _readRoute() {
    final route = WorkoutRoute(workoutLocation());
    final redirect = route.retiredDestination;
    if (redirect == null) return route;
    writeWorkoutLocation(redirect, replace: true);
    return WorkoutRoute(redirect);
  }

  Uri _tabLocation(int index) => Uri(
    path: switch (index) {
      1 => '/plan',
      2 => '/settings/invitations',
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
    final p = pal(context);
    _visited.add(index);
    final screens = [
      LogScreen(route: _route, onNavigate: _navigate),
      MesoScreen(onOpenLog: (day) => _navigate(WorkoutRoute.session(day))),
      const InvitationsScreen(),
    ];

    return Scaffold(
      extendBody: true,
      backgroundColor: p.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Row(
              children: [
                Expanded(child: SyncStatus(signOut: widget.signOut)),
                if (ref.watch(accountOwnerProvider))
                  IconButton(
                    tooltip: 'Invitations',
                    icon: const Icon(Icons.person_add_outlined),
                    onPressed: () => _navigate(_tabLocation(2)),
                  ),
                if (kIsWeb) widget.themeControl,
              ],
            ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: IndexedStack(
                    index: index,
                    children: [
                      for (var i = 0; i < screens.length; i++)
                        (i == 2 ? index == i : _visited.contains(i))
                            ? screens[i]
                            : const SizedBox.shrink(),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SGTabBar(
        currentIndex: index,
        onTabChanged: (i) {
          if (i != _route.tab) _navigate(_tabLocation(i));
        },
      ),
    );
  }
}
