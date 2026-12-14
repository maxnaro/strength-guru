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

Color _appBackground(BuildContext context, ThemeMode mode) {
  final brightness = switch (mode) {
    ThemeMode.light => Brightness.light,
    ThemeMode.dark => Brightness.dark,
    ThemeMode.system =>
      MediaQuery.maybePlatformBrightnessOf(context) ??
          WidgetsBinding.instance.platformDispatcher.platformBrightness,
  };
  return brightness == Brightness.dark ? SGPalette.dark.bg : SGPalette.light.bg;
}

Widget _themePicker(ThemeMode mode, ValueChanged<ThemeMode>? onChanged) =>
    PopupMenuButton<ThemeMode>(
      tooltip: 'Theme',
      initialValue: mode,
      onSelected: onChanged,
      icon: const Icon(Icons.contrast, size: 18),
      itemBuilder: (_) => const [
        PopupMenuItem(value: ThemeMode.system, child: Text('Auto')),
        PopupMenuItem(value: ThemeMode.light, child: Text('Light')),
        PopupMenuItem(value: ThemeMode.dark, child: Text('Dark')),
      ],
    );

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

class _AccountGateState extends State<_AccountGate>
    with WidgetsBindingObserver {
  late final AccountSession session;
  late final AccountBrowser preferences = AccountBrowser(
    ({String? signedOut}) {},
  );
  late ThemeMode themeMode = switch (preferences.read('sg-theme')) {
    'dark' => ThemeMode.dark,
    'light' => ThemeMode.light,
    _ => ThemeMode.system,
  };

  void setTheme(ThemeMode mode) {
    setState(() => themeMode = mode);
    final value = mode == ThemeMode.system ? 'auto' : mode.name;
    preferences.write('sg-theme', value);
    preferences.applyTheme(value);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    session = AccountSession()..addListener(_changed);
    preferences.applyTheme(preferences.read('sg-theme') ?? 'auto');
  }

  void _changed() => setState(() {});

  @override
  void didChangePlatformBrightness() {
    if (themeMode == ThemeMode.system && mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    session.dispose();
    preferences.dispose();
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
        child: StrengthGuruApp(
          signOut: session.signOut,
          themeMode: themeMode,
          onThemeChanged: setTheme,
        ),
      );
    }
    return MaterialApp(
      title: 'Strength Guru',
      color: _appBackground(context, themeMode),
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: themeMode,
      home: Builder(
        builder: (context) => session.checking
            ? const _SplashScreen()
            : Scaffold(
                body: Stack(
                  children: [
                    Center(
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
                      child: SafeArea(child: _themePicker(themeMode, setTheme)),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

class StrengthGuruApp extends ConsumerStatefulWidget {
  const StrengthGuruApp({
    super.key,
    this.signOut,
    this.themeMode = ThemeMode.system,
    this.onThemeChanged,
  });
  final Future<void> Function()? signOut;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode>? onThemeChanged;
  @override
  ConsumerState<StrengthGuruApp> createState() => _StrengthGuruAppState();
}

class _StrengthGuruAppState extends ConsumerState<StrengthGuruApp>
    with WidgetsBindingObserver {
  late Future<void> _seedFuture;
  final messenger = GlobalKey<ScaffoldMessengerState>();
  StreamSubscription<ProjectionUpdate>? _projectionUpdates;
  ThemeMode? _localThemeMode;

  ThemeMode get _themeMode => _localThemeMode ?? widget.themeMode;

  void _setTheme(ThemeMode mode) {
    final onThemeChanged = widget.onThemeChanged;
    if (onThemeChanged != null) {
      onThemeChanged(mode);
      return;
    }
    setState(() => _localThemeMode = mode);
  }

  String _legacyStatus = 'none';

  @override
  void dispose() {
    _projectionUpdates?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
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

  @override
  void didChangePlatformBrightness() {
    if (_themeMode == ThemeMode.system && mounted) setState(() {});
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
    return MaterialApp(
      title: 'StrengthGuru',
      color: _appBackground(context, _themeMode),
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
                        onTap: widget.signOut,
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
            themeControl: _themePicker(_themeMode, _setTheme),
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
  late final AppLifecycleListener _lifecycle;
  DateTime _lastVisible = DateTime.now();
  late final void Function() _stopWatching;
  final _visited = <int>{};
  // Keep the offstage calendar stable while navigating between workouts.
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
      _mesoScreen,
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
                widget.themeControl,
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
