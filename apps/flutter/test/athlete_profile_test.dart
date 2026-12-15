import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strength_guru/screens/athlete_profile_screen.dart';
import 'package:strength_guru/services/athlete_profile.dart';

void main() {
  test('empty or invalid saved fields leave the generation request intact', () {
    final profile = AthleteProfile.fromJson({
      'equipment': '  ',
      'preferredExercises': false,
      'sessionMinutes': -1,
    });
    expect(
      profile.generationDescription('Upper/lower split'),
      'Upper/lower split',
    );
  });

  test('generation request carries every saved profile field', () {
    const profile = AthleteProfile(
      equipment: 'Dumbbells and a bench',
      preferredExercises: 'Pull-ups',
      excludedExercises: 'Barbell back squat',
      movementLimitations: 'Avoid overhead pressing',
      sessionMinutes: 45,
    );

    final reloaded = AthleteProfile.fromJson(profile.toJson());
    final description = reloaded.generationDescription('Upper/lower split');
    expect(description, startsWith('Upper/lower split'));
    expect(description, contains('Available equipment: Dumbbells and a bench'));
    expect(description, contains('Preferred exercises: Pull-ups'));
    expect(
      description,
      contains('Do not prescribe these exercises: Barbell back squat'),
    );
    expect(
      description,
      contains('Movement limitations to respect: Avoid overhead pressing'),
    );
    expect(description, contains('Maximum session duration: 45 minutes'));
  });

  testWidgets('editor validates duration and reloads saved fields', (
    tester,
  ) async {
    Object? saved;
    final store = AthleteProfileStore(
      readValue: () async => saved,
      writeValue: (value) async {
        saved = value;
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                final profile = await store.read();
                if (!context.mounted) return;
                Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) =>
                        AthleteProfileScreen(profile: profile, store: store),
                  ),
                );
              },
              child: const Text('Open profile'),
            ),
          ),
        ),
      ),
    );

    Future<void> openProfile() async {
      await tester.tap(find.text('Open profile'));
      await tester.pumpAndSettle();
    }

    final equipment = find.widgetWithText(TextFormField, 'Available equipment');
    final minutes = find.widgetWithText(
      TextFormField,
      'Maximum session duration (minutes)',
    );
    final save = find.text('Save profile');
    await openProfile();
    await tester.enterText(equipment, ' Dumbbells ');
    await tester.ensureVisible(minutes);
    await tester.enterText(minutes, '0');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Enter a positive number of minutes.'), findsOneWidget);
    expect(saved, isNull);

    await tester.ensureVisible(minutes);
    await tester.enterText(minutes, '45');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Open profile'), findsOneWidget);

    await openProfile();
    expect(find.text('Dumbbells'), findsOneWidget);
    expect(tester.widget<TextFormField>(minutes).controller!.text, '45');
  });
}
