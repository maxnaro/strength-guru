import 'package:flutter/material.dart';

import '../platform/appearance_store.dart';
import 'appearance.dart';
import 'relative_layout.dart';
import 'tokens.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.home, this.messengerKey});

  final Widget home;
  final GlobalKey<ScaffoldMessengerState>? messengerKey;

  static _AppShellState _of(BuildContext context) =>
      context.findAncestorStateOfType<_AppShellState>()!;

  static Future<void> editAppearance(BuildContext context) async {
    final state = _of(context);
    final result = await showAppearance(
      context,
      state.appearance,
      onPreview: state.preview,
    );
    if (result != null && state.mounted) state.save(result);
  }

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final _appearanceStore = AppearanceStore();
  late SGAppearance appearance = _appearanceStore.initial;

  @override
  void initState() {
    super.initState();
    _loadAppearance();
  }

  Future<void> _loadAppearance() async {
    final initial = appearance;
    final stored = await _appearanceStore.restore();
    if (stored != null && mounted && identical(appearance, initial)) {
      setState(() => appearance = stored);
    }
  }

  @override
  void dispose() {
    _appearanceStore.dispose();
    super.dispose();
  }

  void preview(SGAppearance value) {
    if (mounted) setState(() => appearance = value);
  }

  Future<void> save(SGAppearance value) async {
    preview(value);
    try {
      await _appearanceStore.write(value);
    } catch (_) {
      if (!mounted) return;
      widget.messengerKey?.currentState?.showSnackBar(
        const SnackBar(
          content: Text('Could not save the theme on this device.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final brightness = switch (appearance.mode) {
      ThemeMode.dark => Brightness.dark,
      ThemeMode.light => Brightness.light,
      ThemeMode.system => MediaQuery.platformBrightnessOf(context),
    };
    return MaterialApp(
      title: 'Strength Guru',
      color: appearance.paletteFor(brightness).bg,
      scaffoldMessengerKey: widget.messengerKey,
      theme: buildTheme(Brightness.light, appearance: appearance),
      darkTheme: buildTheme(Brightness.dark, appearance: appearance),
      themeMode: appearance.mode,
      themeAnimationDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 180),
      builder: (context, child) => RelativeLayout(child: child!),
      home: widget.home,
    );
  }
}

enum _ThemeMenuAction { system, light, dark, appearance }

class ThemePicker extends StatelessWidget {
  const ThemePicker({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final state = AppShell._of(context);
    final p = pal(context);
    if (compact) {
      final dark = Theme.of(context).brightness == Brightness.dark;
      return IconButton(
        tooltip: dark ? 'Switch to light theme' : 'Switch to dark theme',
        onPressed: () => state.save(
          state.appearance.withMode(dark ? ThemeMode.light : ThemeMode.dark),
        ),
        style: IconButton.styleFrom(
          minimumSize: const Size.square(44),
          backgroundColor: p.surface,
          foregroundColor: p.text,
          side: BorderSide(color: p.border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SGRadius.card),
          ),
        ),
        icon: Icon(
          dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
          size: 17,
        ),
      );
    }
    return PopupMenuButton<_ThemeMenuAction>(
      tooltip: 'Theme',
      onSelected: (action) {
        switch (action) {
          case _ThemeMenuAction.system:
            state.save(state.appearance.withMode(ThemeMode.system));
          case _ThemeMenuAction.light:
            state.save(state.appearance.withMode(ThemeMode.light));
          case _ThemeMenuAction.dark:
            state.save(state.appearance.withMode(ThemeMode.dark));
          case _ThemeMenuAction.appearance:
            AppShell.editAppearance(context);
        }
      },

      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            Icon(Icons.circle, size: 14, color: p.accent),
            Text(
              'Theme',
              semanticsLabel: '',
              style: SGText.body(14, weight: FontWeight.w700),
            ),
          ],
        ),
      ),
      itemBuilder: (_) => const [
        PopupMenuItem(value: _ThemeMenuAction.system, child: Text('Auto')),
        PopupMenuItem(value: _ThemeMenuAction.light, child: Text('Light')),
        PopupMenuItem(value: _ThemeMenuAction.dark, child: Text('Dark')),
        PopupMenuDivider(),
        PopupMenuItem(
          value: _ThemeMenuAction.appearance,
          child: Text('Appearance'),
        ),
      ],
    );
  }
}
