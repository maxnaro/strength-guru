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
  final floatingShape = RoundedRectangleBorder(
    borderRadius: shape.borderRadius,
    side: BorderSide(color: p.borderStrong, width: 0.5),
  );
  final selectedTint = Color.alphaBlend(
    p.accent.withValues(alpha: 0.16),
    p.surface,
  );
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
    dialogTheme: DialogThemeData(
      backgroundColor: p.surface,
      shape: shape,
      titleTextStyle: SGText.display(20, color: p.text),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shadowColor: Colors.black.withValues(alpha: 0.2),
      shape: floatingShape,
      labelTextStyle: WidgetStateProperty.fromMap({
        WidgetState.disabled: SGText.body(14, color: p.textFaint),
        WidgetState.any: SGText.body(14, color: p.text),
      }),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: p.chipBg,
      selectedColor: selectedTint,
      surfaceTintColor: Colors.transparent,
      checkmarkColor: p.accentText,
      labelStyle: SGText.body(14, color: p.text),
      side: BorderSide(color: p.border),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SGRadius.btn),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: buttonStyle.shape,
        side: WidgetStatePropertyAll(BorderSide(color: p.borderStrong)),
        backgroundColor: WidgetStateProperty.fromMap({
          WidgetState.selected: selectedTint,
          WidgetState.any: Colors.transparent,
        }),
        foregroundColor: WidgetStatePropertyAll(p.text),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: p.surface,
      contentTextStyle: SGText.body(14, color: p.text),
      actionTextColor: p.accentText,
      closeIconColor: p.textDim,
      shape: floatingShape,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: ShapeDecoration(color: p.surface, shape: floatingShape),
      textStyle: SGText.body(12, color: p.text),
    ),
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
      foregroundColor: p.text,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: SGText.display(17, color: p.text),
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
