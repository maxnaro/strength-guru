import 'package:flutter/material.dart';

import 'sg_atoms.dart';
import 'sg_forms.dart';
import 'tokens.dart';

export 'appearance_settings.dart';

Future<SGAppearance?> showAppearance(
  BuildContext context,
  SGAppearance appearance, {
  ValueChanged<SGAppearance>? onPreview,
}) async {
  final result = await showModalBottomSheet<SGAppearance>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 520),
    sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : null,
    builder: (_) =>
        _AppearanceSheet(appearance: appearance, onPreview: onPreview),
  );
  if (result == null && context.mounted) onPreview?.call(appearance);
  return result;
}

class _AppearanceSheet extends StatefulWidget {
  const _AppearanceSheet({required this.appearance, this.onPreview});

  final SGAppearance appearance;
  final ValueChanged<SGAppearance>? onPreview;

  @override
  State<_AppearanceSheet> createState() => _AppearanceSheetState();
}

class _AppearanceSheetState extends State<_AppearanceSheet> {
  late SGAppearance _draft = widget.appearance;
  final _hex = TextEditingController();
  Brightness? _fieldBrightness;
  bool _validHex = true;

  Brightness _brightness() => switch (_draft.mode) {
    ThemeMode.dark => Brightness.dark,
    ThemeMode.light => Brightness.light,
    ThemeMode.system => MediaQuery.platformBrightnessOf(context),
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final brightness = _brightness();
    if (_fieldBrightness != brightness &&
        _draft.customAccent == null &&
        _validHex) {
      _hex.text = accentHex(_draft.paletteFor(brightness).accentSource);
    }
    _fieldBrightness = brightness;
  }

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _update(SGAppearance appearance, {bool updateField = true}) {
    setState(() {
      _draft = appearance;
      _validHex = true;
      if (updateField) {
        _hex.text = accentHex(_draft.paletteFor(_brightness()).accentSource);
      }
    });
    widget.onPreview?.call(_draft);
  }

  void _updateHex(String input) {
    if (parseAccent(input) case final color?) {
      _update(_draft.withAccent(color), updateField: false);
    } else {
      setState(() => _validHex = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final brightness = _brightness();
    final theme = buildTheme(brightness, appearance: _draft);
    final palette = _draft.paletteFor(brightness);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final adjusted = palette.accentSource != palette.accent;
    final ratio = contrastRatio(
      palette.accent,
      palette.onAccent,
    ).toStringAsFixed(1);

    return AnimatedTheme(
      data: theme,
      duration: reduced ? Duration.zero : const Duration(milliseconds: 150),
      curve: Curves.easeOutCubic,
      child: Builder(
        builder: (context) => Material(
          color: pal(context).surface,
          clipBehavior: Clip.antiAlias,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(SGRadius.sheet),
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                20,
                12,
                20,
                20 + MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Appearance', style: SGText.display(22)),
                      IconButton(
                        tooltip: 'Cancel theme changes',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const _WorkoutPreview(),
                  const SizedBox(height: 20),
                  Text('Mode', style: SGText.display(14)),
                  const SizedBox(height: 8),
                  SegmentedButton<ThemeMode>(
                    style: const ButtonStyle(
                      shape: WidgetStatePropertyAll(
                        RoundedRectangleBorder(
                          borderRadius: BorderRadius.all(
                            Radius.circular(SGRadius.btn),
                          ),
                        ),
                      ),
                    ),
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                      ButtonSegment(
                        value: ThemeMode.light,
                        label: Text('Light'),
                      ),
                      ButtonSegment(
                        value: ThemeMode.system,
                        label: Text('System'),
                      ),
                    ],
                    selected: {_draft.mode},
                    onSelectionChanged: (selection) =>
                        _update(_draft.withMode(selection.single)),
                  ),
                  const SizedBox(height: 16),
                  Text('Palette', style: SGText.display(14)),
                  const SizedBox(height: 8),
                  _PresetChoices(
                    selected: _draft.preset,
                    brightness: brightness,
                    onChanged: (preset) => _update(_draft.withPreset(preset)),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Custom accent', style: SGText.display(14)),
                      TextButton(
                        onPressed: _draft.customAccent != null || !_validHex
                            ? () => _update(_draft.withAccent(null))
                            : null,
                        child: const Text('Use default'),
                      ),
                    ],
                  ),
                  Row(
                    spacing: 12,
                    children: [
                      _Swatch(color: pal(context).accent, size: 28),
                      Expanded(
                        child: SGTextInput(
                          controller: _hex,
                          hint: '#A2C8FF',
                          label: 'Hex colour',
                          errorText: _validHex ? null : 'Enter six hex digits',
                          onChanged: _updateHex,
                        ),
                      ),
                      Text('$ratio : 1', style: SGText.mono(12)),
                    ],
                  ),
                  if (_validHex && adjusted) ...[
                    const SizedBox(height: 8),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        'Shown as ${accentHex(palette.accent)} for contrast.',
                        style: SGText.body(13, color: pal(context).textDim),
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  Row(
                    spacing: 10,
                    children: [
                      SGButton.soft(
                        label: 'Reset',
                        onTap: () => _update(const SGAppearance()),
                      ),
                      Expanded(
                        child: SGButton.solid(
                          label: 'Save theme',
                          color: pal(context).accent,
                          fullWidth: true,
                          onTap: _validHex
                              ? () => Navigator.pop(context, _draft)
                              : null,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WorkoutPreview extends StatelessWidget {
  const _WorkoutPreview();

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Semantics(
      label: 'Workout preview',
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: p.bg,
          border: Border.all(color: p.border),
          borderRadius: BorderRadius.circular(SGRadius.card),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: Text('Incline press', style: SGText.display(17)),
                ),
                Text('Set 2 of 4', style: SGText.body(12, color: p.textDim)),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('27.5 kg × 9', style: SGText.display(16)),
                Text('1 RIR', style: SGText.body(13, color: p.textDim)),
              ],
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                color: p.accent,
                borderRadius: BorderRadius.circular(SGRadius.btn),
              ),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  'Log set 2',
                  textAlign: TextAlign.center,
                  style: SGText.body(
                    14,
                    weight: FontWeight.w700,
                    color: p.onAccent,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PresetChoices extends StatelessWidget {
  const _PresetChoices({
    required this.selected,
    required this.brightness,
    required this.onChanged,
  });

  final SGThemePreset selected;
  final Brightness brightness;
  final ValueChanged<SGThemePreset> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    const spacing = 8.0;
    const radius = BorderRadius.all(Radius.circular(SGRadius.btn));

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns =
            constraints.maxWidth >= 320 &&
                MediaQuery.textScalerOf(context).scale(13) <= 18
            ? 3
            : 2;
        final width =
            (constraints.maxWidth - (columns - 1) * spacing) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final preset in SGThemePreset.values)
              SizedBox(
                width: width,
                child: Semantics(
                  selected: selected == preset,
                  button: true,
                  child: Material(
                    color: p.chipBg,
                    shape: RoundedRectangleBorder(
                      borderRadius: radius,
                      side: BorderSide(
                        width: selected == preset ? 2 : 1,
                        color: selected == preset ? p.accent : p.border,
                      ),
                    ),
                    child: InkWell(
                      borderRadius: radius,
                      onTap: () => onChanged(preset),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Column(
                          spacing: 4,
                          children: [
                            _PresetSwatches(
                              preset: preset,
                              brightness: brightness,
                            ),
                            Text(
                              preset.label,
                              textAlign: TextAlign.center,
                              style: SGText.body(
                                13,
                                weight: selected == preset
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _PresetSwatches extends StatelessWidget {
  const _PresetSwatches({required this.preset, required this.brightness});

  final SGThemePreset preset;
  final Brightness brightness;

  @override
  Widget build(BuildContext context) {
    final p = SGAppearance(preset: preset).paletteFor(brightness);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 4,
      children: [
        _Swatch(color: p.bg),
        _Swatch(color: p.chipBg),
        _Swatch(color: p.accentSource),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.color, this.size = 13});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(3),
      border: Border.all(color: pal(context).borderStrong),
    ),
  );
}
