import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/theme/appearance.dart';
import 'package:strength_guru/theme/sg_atoms.dart';
import 'package:strength_guru/theme/sg_motion.dart';
import 'package:strength_guru/theme/sg_navigation.dart';
import 'package:strength_guru/theme/tokens.dart';
import 'package:strength_guru/widgets/brand_mark.dart';

void main() {
  test('appearance preserves legacy mode and round-trips the source hex', () {
    final prefs = <String, String?>{'sg-theme': 'light'};
    final initial = SGAppearance.read((key) => prefs[key]);
    expect(initial.mode, ThemeMode.light);
    expect(initial.preset, SGThemePreset.charcoal);

    final choice = initial
        .withMode(ThemeMode.system)
        .withPreset(SGThemePreset.gruvbox)
        .withAccent(parseAccent('#101114'));
    choice.write((key, value) => prefs[key] = value);
    final saved = SGAppearance.read((key) => prefs[key]);
    expect(prefs['sg-theme'], 'auto');
    expect(saved.mode, ThemeMode.system);
    expect(saved.preset, SGThemePreset.gruvbox);
    expect(saved.customAccent, const Color(0xFF101114));
    expect(saved.paletteFor(Brightness.dark).accent, isNot(saved.customAccent));
    expect(parseAccent('10#1114'), isNull);
  });

  test('preset and custom accents meet contrast in both brightness modes', () {
    for (final preset in SGThemePreset.values) {
      for (final brightness in Brightness.values) {
        for (final hex in [null, '000000', 'FFFFFF', '777777', 'FF0000']) {
          final choice = SGAppearance(
            preset: preset,
            customAccent: hex == null ? null : parseAccent(hex),
          );
          final p = choice.paletteFor(brightness);
          for (final surface in [p.bg, p.surface, p.chipBg]) {
            expect(
              contrastRatio(p.accent, surface),
              greaterThanOrEqualTo(4.5),
              reason: '${preset.label}, ${brightness.name}, $hex',
            );
          }
          expect(
            contrastRatio(p.accent, p.onAccent),
            greaterThanOrEqualTo(4.5),
          );
        }
      }
    }
  });

  test('rebuilding the theme does not restart its animation', () {
    for (final brightness in Brightness.values) {
      expect(buildTheme(brightness), buildTheme(brightness));
    }
  });

  testWidgets('solid buttons default to a readable accent in every palette', (
    tester,
  ) async {
    for (final preset in SGThemePreset.values) {
      for (final brightness in Brightness.values) {
        final theme = buildTheme(
          brightness,
          appearance: SGAppearance(preset: preset),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            themeAnimationDuration: Duration.zero,
            home: Column(
              children: [
                SGButton.solid(label: 'Enabled', onTap: () {}),
                const SGButton.solid(label: 'Disabled'),
              ],
            ),
          ),
        );
        final palette = theme.extension<SGPalette>()!;
        for (final label in ['Enabled', 'Disabled']) {
          final button = find.widgetWithText(SGButton, label);
          final background = tester
              .widget<Material>(
                find.descendant(of: button, matching: find.byType(Material)),
              )
              .color!;
          final text = tester.widget<Text>(find.text(label)).style!.color!;
          if (label == 'Enabled') expect(background, palette.accent);
          expect(
            contrastRatio(Color.alphaBlend(text, background), background),
            greaterThanOrEqualTo(label == 'Enabled' ? 4.5 : 2.5),
            reason: '${preset.label}, ${brightness.name}, $label',
          );
        }
      }
    }
  });

  testWidgets(
    'appearance validates a custom accent and returns a saved draft',
    (tester) async {
      SGAppearance? saved;
      final previews = <SGAppearance>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => saved = await showAppearance(
                  context,
                  const SGAppearance(),
                  onPreview: previews.add,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Ocean'));
      await tester.tap(find.text('Ocean'));
      await tester.pumpAndSettle();
      final field = find.byType(TextField);
      await tester.ensureVisible(field);
      await tester.enterText(field, '#123');
      await tester.pumpAndSettle();
      expect(find.text('Enter six hex digits'), findsOneWidget);
      await tester.enterText(field, '#A2C8FF');
      await tester.pumpAndSettle();
      final save = find.text('Save theme');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(saved?.preset, SGThemePreset.ocean);
      expect(saved?.customAccent, const Color(0xFFA2C8FF));
      expect(previews.last, same(saved));
    },
  );

  testWidgets('appearance loads the saved accent and restores it on cancel', (
    tester,
  ) async {
    const initial = SGAppearance(customAccent: Color(0xFFA2C8FF));
    final previews = <SGAppearance>[];
    SGAppearance? saved;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => saved = await showAppearance(
                context,
                initial,
                onPreview: previews.add,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    final field = find.byType(TextField);
    expect(tester.widget<TextField>(field).controller?.text, '#A2C8FF');
    await tester.tap(find.text('Ocean'));
    await tester.pumpAndSettle();
    expect(previews.last.preset, SGThemePreset.ocean);

    await tester.tap(find.byTooltip('Cancel theme changes'));
    await tester.pumpAndSettle();
    expect(saved, isNull);
    expect(previews.last, same(initial));
  });

  testWidgets('a long load rumbles briefly and respects reduced motion', (
    tester,
  ) async {
    Widget mark(bool reduced) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: const Center(child: LoadingMark()),
      ),
    );
    await tester.pumpWidget(mark(false));
    final logo = find.byType(BrandMark);
    final centre = tester.getCenter(logo);
    await tester.pump(const Duration(milliseconds: 1600));
    expect(tester.getCenter(logo), isNot(centre));
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.getCenter(logo), centre);
    await tester.pumpWidget(mark(true));
    await tester.pump(const Duration(milliseconds: 1350));
    expect(tester.getCenter(logo), centre);
  });

  testWidgets('both navigation layouts expose all four destinations', (
    tester,
  ) async {
    for (final rail in [false, true]) {
      final selected = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(
            body: rail
                ? SGNavigationRail(currentIndex: 0, onTabChanged: selected.add)
                : null,
            bottomNavigationBar: rail
                ? null
                : SGTabBar(currentIndex: 0, onTabChanged: selected.add),
          ),
        ),
      );
      for (final (index, name) in [
        'Workout',
        'Plan',
        'Progress',
        'Profile',
      ].indexed) {
        await tester.tap(find.text(name));
        expect(selected.last, index);
      }
    }
  });

  testWidgets('the appearance panel slides in and out along the shared curve', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: const Scaffold(body: SizedBox.expand()),
      ),
    );
    final context = tester.element(find.byType(Scaffold));
    final screen = tester.getSize(find.byType(Scaffold)).width;
    final halfway = Curves.easeOutCubic.transform(.5);
    showAppearance(context, const SGAppearance());
    await tester.pump();
    double left() =>
        tester.getTopLeft(find.byTooltip('Cancel theme changes')).dx;
    await tester.pump(SGMotion.panel ~/ 2);
    final opening = left();
    await tester.pumpAndSettle();
    final rest = left();
    expect(opening - rest, closeTo(screen * (1 - halfway), .5));
    Navigator.of(context).pop();
    await tester.pump();
    await tester.pump(SGMotion.panel ~/ 2);
    expect(left() - rest, closeTo(screen * halfway, .5));
    await tester.pumpAndSettle();
  });
}
