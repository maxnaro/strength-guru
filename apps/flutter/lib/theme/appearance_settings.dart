import 'dart:convert';

import 'package:flutter/material.dart';

enum SGThemePreset {
  charcoal(
    'Charcoal',
    (
      Color(0xFF0E0F12),
      Color(0xFF181A1F),
      Color(0xFF22252B),
      Color(0xFFF2EFE8),
      Color(0xFFB8AD9E),
      Color(0xFF34363B),
      Color(0xFFE89B9B),
    ),
    (
      Color(0xFFF4F1EA),
      Color(0xFFFFFFFF),
      Color(0xFFE9E4DA),
      Color(0xFF1A1916),
      Color(0xFF725C3E),
      Color(0xFFD7D0C4),
      Color(0xFF9C4C4C),
    ),
  ),
  ocean(
    'Ocean',
    (
      Color(0xFF09131F),
      Color(0xFF102233),
      Color(0xFF1A3045),
      Color(0xFFECF6FF),
      Color(0xFFACBFD2),
      Color(0xFF30465B),
      Color(0xFF76C8FF),
    ),
    (
      Color(0xFFEDF5FA),
      Color(0xFFFFFFFF),
      Color(0xFFDDECF5),
      Color(0xFF102B43),
      Color(0xFF425E74),
      Color(0xFFC0D6E3),
      Color(0xFF006499),
    ),
  ),
  forest(
    'Forest',
    (
      Color(0xFF0B1612),
      Color(0xFF13251E),
      Color(0xFF1C342A),
      Color(0xFFEDF9F1),
      Color(0xFFB1C8B9),
      Color(0xFF355044),
      Color(0xFF85DBA7),
    ),
    (
      Color(0xFFF0F6F0),
      Color(0xFFFFFFFF),
      Color(0xFFE0EDDF),
      Color(0xFF142D24),
      Color(0xFF4C655B),
      Color(0xFFC2D7CA),
      Color(0xFF226B48),
    ),
  ),
  plum(
    'Plum',
    (
      Color(0xFF19111E),
      Color(0xFF261A2E),
      Color(0xFF392741),
      Color(0xFFFCF2FF),
      Color(0xFFCFBAD8),
      Color(0xFF503858),
      Color(0xFFDAB1FF),
    ),
    (
      Color(0xFFF7F1FA),
      Color(0xFFFFFFFF),
      Color(0xFFEFE2F3),
      Color(0xFF302037),
      Color(0xFF705777),
      Color(0xFFDBC9E0),
      Color(0xFF7A399A),
    ),
  ),
  kimbie(
    'Kimbie',
    (
      Color(0xFF221A0F),
      Color(0xFF362712),
      Color(0xFF3B2B1B),
      Color(0xFFD3AF86),
      Color(0xFFC2A383),
      Color(0xFF6E583B),
      Color(0xFFF79A32),
    ),
    (
      Color(0xFFFBEBD4),
      Color(0xFFFFF7EB),
      Color(0xFFF9E8CF),
      Color(0xFF84613D),
      Color(0xFF73522F),
      Color(0xFFD9B992),
      Color(0xFFA73D16),
    ),
  ),
  gruvbox(
    'Gruvbox',
    (
      Color(0xFF282828),
      Color(0xFF32302F),
      Color(0xFF3C3836),
      Color(0xFFFBF1C7),
      Color(0xFFD5C4A1),
      Color(0xFF665C54),
      Color(0xFFFE8019),
    ),
    (
      Color(0xFFF9F5D7),
      Color(0xFFFBF1C7),
      Color(0xFFF2E5BC),
      Color(0xFF282828),
      Color(0xFF665C54),
      Color(0xFFBDAE93),
      Color(0xFFAF3A03),
    ),
  );

  const SGThemePreset(this.label, this._dark, this._light);

  final String label;
  final _PresetColors _dark;
  final _PresetColors _light;

  _PresetColors _colorsFor(Brightness brightness) =>
      brightness == Brightness.dark ? _dark : _light;
}

typedef _PresetColors = (Color, Color, Color, Color, Color, Color, Color);

class SGAppearance {
  const SGAppearance({
    this.mode = ThemeMode.system,
    this.preset = SGThemePreset.charcoal,
    this.customAccent,
  });

  static const _key = 'strength-guru-appearance-v1';

  final ThemeMode mode;
  final SGThemePreset preset;
  final Color? customAccent;

  String get browserMode => mode == ThemeMode.system ? 'auto' : mode.name;

  static SGAppearance read(String? Function(String) readValue) {
    final stored = readValue(_key);
    if (stored != null) {
      try {
        final json = jsonDecode(stored);
        if (json case {
          'mode': final String mode,
          'palette': final String palette,
        }) {
          return SGAppearance(
            mode: _parseMode(mode),
            preset: SGThemePreset.values.firstWhere(
              (preset) => preset.label == palette,
              orElse: () => SGThemePreset.charcoal,
            ),
            customAccent: switch (json['accent']) {
              final String hex => parseAccent(hex),
              _ => null,
            },
          );
        }
      } on FormatException {
        return SGAppearance(mode: _parseMode(readValue('sg-theme')));
      }
    }
    return SGAppearance(mode: _parseMode(readValue('sg-theme')));
  }

  void write(void Function(String, String?) writeValue) {
    writeValue(
      _key,
      jsonEncode({
        'mode': mode.name,
        'palette': preset.label,
        'accent': customAccent == null ? null : accentHex(customAccent!),
      }),
    );
    writeValue('sg-theme', browserMode);
  }

  SGAppearance withMode(ThemeMode mode) =>
      SGAppearance(mode: mode, preset: preset, customAccent: customAccent);

  SGAppearance withPreset(SGThemePreset preset) =>
      SGAppearance(mode: mode, preset: preset);

  SGAppearance withAccent(Color? accent) =>
      SGAppearance(mode: mode, preset: preset, customAccent: accent);

  SGPalette paletteFor(Brightness brightness) =>
      SGPalette.fromAppearance(this, brightness);

  static ThemeMode _parseMode(String? mode) => switch (mode) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };
}

Color? parseAccent(String input) {
  final hex = input.trim().replaceFirst(RegExp(r'^#'), '');
  if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(hex)) return null;
  return Color(0xFF000000 | int.parse(hex, radix: 16));
}

String accentHex(Color color) =>
    '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

double contrastRatio(Color first, Color second) {
  final a = first.computeLuminance() + 0.05;
  final b = second.computeLuminance() + 0.05;
  return a >= b ? a / b : b / a;
}

Color contrastForeground(Color background) {
  const dark = Color(0xFF101114);
  if (contrastRatio(background, dark) >= 4.5) return dark;
  if (contrastRatio(background, Colors.white) >= 4.5) return Colors.white;
  return Colors.black;
}

Color _readableAccent(Color source, Color standardText, List<Color> surfaces) {
  double minimumContrast(Color color) => surfaces
      .map((surface) => contrastRatio(color, surface))
      .reduce((a, b) => a < b ? a : b);

  if (minimumContrast(source) >= 4.5) return source;
  final highContrast = contrastForeground(surfaces.first);
  final target = minimumContrast(standardText) >= 4.5
      ? standardText
      : highContrast;
  for (var step = 1; step < 100; step++) {
    final candidate = Color(Color.lerp(source, target, step / 100)!.toARGB32());
    if (minimumContrast(candidate) >= 4.5) return candidate;
  }
  return target;
}

class SGPalette extends ThemeExtension<SGPalette> {
  const SGPalette({
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.text,
    required this.textDim,
    required this.textFaint,
    required this.border,
    required this.borderStrong,
    required this.accent,
    required this.accentText,
    required this.accentSource,
    required this.success,
    required this.warn,
    required this.chipBg,
    required this.inputBg,
    required this.railBg,
  });

  final Color bg;
  final Color surface;
  final Color surface2;
  final Color text;
  final Color textDim;
  final Color textFaint;
  final Color border;
  final Color borderStrong;
  final Color accent;
  final Color accentText;
  final Color accentSource;
  final Color success;
  final Color warn;
  final Color chipBg;
  final Color inputBg;
  final Color railBg;

  Color readableGroupColor(Color source) =>
      _readableAccent(source, text, [bg, surface]);

  Color get onAccent => contrastForeground(accent);

  factory SGPalette.fromAppearance(
    SGAppearance appearance,
    Brightness brightness,
  ) {
    final (bg, surface, chip, text, muted, line, base) = appearance.preset
        ._colorsFor(brightness);
    final source = appearance.customAccent ?? base;
    final accent = _readableAccent(source, text, [bg, surface, chip]);
    final dark = brightness == Brightness.dark;
    return SGPalette(
      bg: bg,
      surface: surface,
      surface2: chip,
      text: text,
      textDim: muted,
      textFaint: muted,
      border: line,
      borderStrong: Color.lerp(line, muted, 0.2)!,
      accent: accent,
      accentText: accent,
      accentSource: source,
      success: dark ? const Color(0xFFB8D996) : const Color(0xFF3E682F),
      warn: dark ? const Color(0xFFF5DF66) : const Color(0xFF775B12),
      chipBg: chip,
      inputBg: bg,
      railBg: line,
    );
  }

  static final light = const SGAppearance().paletteFor(Brightness.light);
  static final dark = const SGAppearance().paletteFor(Brightness.dark);

  Object get _colors => (
    bg,
    surface,
    surface2,
    text,
    textDim,
    textFaint,
    border,
    borderStrong,
    accent,
    accentText,
    accentSource,
    success,
    warn,
    chipBg,
    inputBg,
    railBg,
  );

  @override
  bool operator ==(Object other) =>
      other is SGPalette && _colors == other._colors;

  @override
  int get hashCode => _colors.hashCode;

  @override
  SGPalette copyWith() => this;

  @override
  SGPalette lerp(SGPalette? other, double t) {
    if (other == null) return this;
    Color blend(Color first, Color second) => Color.lerp(first, second, t)!;
    return SGPalette(
      bg: blend(bg, other.bg),
      surface: blend(surface, other.surface),
      surface2: blend(surface2, other.surface2),
      text: blend(text, other.text),
      textDim: blend(textDim, other.textDim),
      textFaint: blend(textFaint, other.textFaint),
      border: blend(border, other.border),
      borderStrong: blend(borderStrong, other.borderStrong),
      accent: blend(accent, other.accent),
      accentText: blend(accentText, other.accentText),
      accentSource: blend(accentSource, other.accentSource),
      success: blend(success, other.success),
      warn: blend(warn, other.warn),
      chipBg: blend(chipBg, other.chipBg),
      inputBg: blend(inputBg, other.inputBg),
      railBg: blend(railBg, other.railBg),
    );
  }
}
