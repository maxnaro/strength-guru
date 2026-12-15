import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/athlete_profile.dart';
import '../theme/sg_atoms.dart';
import '../theme/tokens.dart';

class AthleteProfileScreen extends StatefulWidget {
  const AthleteProfileScreen({
    super.key,
    required this.profile,
    required this.store,
  });

  final AthleteProfile profile;
  final AthleteProfileStore store;

  @override
  State<AthleteProfileScreen> createState() => _AthleteProfileScreenState();
}

class _AthleteProfileScreenState extends State<AthleteProfileScreen> {
  final _form = GlobalKey<FormState>();
  late final _equipment = TextEditingController(text: widget.profile.equipment);
  late final _preferred = TextEditingController(
    text: widget.profile.preferredExercises,
  );
  late final _excluded = TextEditingController(
    text: widget.profile.excludedExercises,
  );
  late final _limitations = TextEditingController(
    text: widget.profile.movementLimitations,
  );
  late final _minutes = TextEditingController(
    text: widget.profile.sessionMinutes?.toString(),
  );
  bool _saving = false;

  @override
  void dispose() {
    _equipment.dispose();
    _preferred.dispose();
    _excluded.dispose();
    _limitations.dispose();
    _minutes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await widget.store.write(
        AthleteProfile(
          equipment: _equipment.text.trim(),
          preferredExercises: _preferred.text.trim(),
          excludedExercises: _excluded.text.trim(),
          movementLimitations: _limitations.text.trim(),
          sessionMinutes: int.tryParse(_minutes.text),
        ),
      );
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save the athlete profile.')),
      );
    }
  }

  Widget _textField(
    TextEditingController controller,
    String label,
    String hint,
  ) => TextFormField(
    controller: controller,
    enabled: !_saving,
    minLines: 1,
    maxLines: 3,
    decoration: InputDecoration(labelText: label, hintText: hint),
  );

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Athlete profile')),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(
                'These optional fields carry over to future programs.',
                style: SGText.body(14, color: p.textDim),
              ),
              const SizedBox(height: 16),
              _textField(_equipment, 'Available equipment', 'Dumbbells, bench'),
              const SizedBox(height: 16),
              _textField(_preferred, 'Preferred exercises', 'Pull-ups'),
              const SizedBox(height: 16),
              _textField(_excluded, 'Excluded exercises', 'Barbell back squat'),
              const SizedBox(height: 16),
              _textField(
                _limitations,
                'Movement limitations',
                'Avoid overhead pressing',
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _minutes,
                enabled: !_saving,
                decoration: const InputDecoration(
                  labelText: 'Maximum session duration (minutes)',
                  hintText: '45',
                ),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                validator: (value) {
                  if (value == null || value.isEmpty) return null;
                  final minutes = int.tryParse(value);
                  return minutes == null || minutes < 1
                      ? 'Enter a positive number of minutes.'
                      : null;
                },
              ),
              const SizedBox(height: 24),
              SGButton.solid(
                label: _saving ? 'Saving…' : 'Save profile',
                color: p.accent,
                fullWidth: true,
                onTap: _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
