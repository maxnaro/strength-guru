import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'appearance_settings.dart';
import 'sg_motion.dart';

export 'appearance_settings.dart';

SGPalette pal(BuildContext context) {
  final theme = Theme.of(context);
  return theme.extension<SGPalette>() ??
      (theme.brightness == Brightness.light ? SGPalette.light : SGPalette.dark);
}

class SGText {
  static TextStyle display(
    double size, {
    FontWeight weight = FontWeight.w800,
    double ls = -0.4,
    double? lh,
    Color? color,
  }) => TextStyle(
    fontFamily: 'Manrope',
    fontSize: size,
    fontWeight: weight,
    letterSpacing: ls,
    height: lh,
    color: color,
  );

  static TextStyle body(
    double size, {
    FontWeight weight = FontWeight.w400,
    Color? color,
    FontStyle style = FontStyle.normal,
  }) => TextStyle(
    fontFamily: 'Manrope',
    fontSize: size,
    fontWeight: weight,
    color: color,
    fontStyle: style,
  );

  static TextStyle mono(
    double size, {
    FontWeight weight = FontWeight.w600,
    double ls = 0.5,
    Color? color,
  }) => TextStyle(
    fontFamily: 'Manrope',
    fontSize: size,
    fontWeight: weight,
    letterSpacing: ls,
    fontFeatures: const [FontFeature.tabularFigures()],
    color: color,
  );
}

abstract final class SGIcons {
  static const check = Icons.check;
}

class SGRadius {
  static const chip = 999.0;
  static const btn = 6.0;
  static const card = 6.0;
  static const hero = 6.0;
  static const sheet = 6.0;
  static const stepper = 6.0;
  static const stat = 6.0;
}

ThemeData buildTheme(
  Brightness brightness, {
  SGAppearance appearance = const SGAppearance(),
}) {
  final p = appearance.paletteFor(brightness);
  const shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(SGRadius.btn)),
  );
  const buttonStyle = ButtonStyle(shape: WidgetStatePropertyAll(shape));
  const inputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.all(Radius.circular(SGRadius.card)),
    borderSide: BorderSide.none,
  );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    fontFamily: 'Manrope',
    scaffoldBackgroundColor: p.bg,
    extensions: [p],
    expansionTileTheme: ExpansionTileThemeData(
      expansionAnimationStyle: AnimationStyle(
        duration: SGMotion.disclosure,
        curve: SGMotion.curve,
      ),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: SGPageTransitionsBuilder(),
        TargetPlatform.fuchsia: SGPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.macOS: SGPageTransitionsBuilder(),
        TargetPlatform.windows: SGPageTransitionsBuilder(),
        TargetPlatform.linux: SGPageTransitionsBuilder(),
      },
    ),
    cardTheme: CardThemeData(color: p.surface, shape: shape),
    dialogTheme: DialogThemeData(backgroundColor: p.surface, shape: shape),
    filledButtonTheme: const FilledButtonThemeData(style: buttonStyle),
    outlinedButtonTheme: const OutlinedButtonThemeData(style: buttonStyle),
    textButtonTheme: const TextButtonThemeData(style: buttonStyle),
    elevatedButtonTheme: const ElevatedButtonThemeData(style: buttonStyle),
    colorScheme:
        ColorScheme.fromSeed(
          seedColor: p.accent,
          brightness: brightness,
          surface: p.surface,
        ).copyWith(
          primary: p.accent,
          onPrimary: p.onAccent,
          onSurface: p.text,
          onSurfaceVariant: p.textDim,
          surfaceContainerHighest: p.surface2,
          outline: p.borderStrong,
          outlineVariant: p.border,
        ),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      systemOverlayStyle: brightness == Brightness.light
          ? SystemUiOverlayStyle.dark
          : SystemUiOverlayStyle.light,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(SGRadius.sheet),
        ),
      ),
      modalBarrierColor: const Color(0x59000000),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.inputBg,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      border: inputBorder,
      enabledBorder: inputBorder.copyWith(
        borderSide: BorderSide(color: p.border),
      ),
      focusedBorder: inputBorder.copyWith(
        borderSide: BorderSide(color: p.accent),
      ),
      hintStyle: SGText.body(14, style: FontStyle.italic, color: p.textFaint),
    ),
  );
}
