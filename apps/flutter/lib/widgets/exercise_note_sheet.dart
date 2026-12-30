import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:strength_guru_core/services/supersets.dart';

import '../db/database.dart';
import '../db/queries.dart';
import '../providers.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_forms.dart';
import '../theme/tokens.dart';

class ExerciseNoteSheet extends ConsumerStatefulWidget {
  const ExerciseNoteSheet({
    super.key,
    required this.exercise,
    required this.note,
  });

  final Exercise exercise;
  final String note;

  @override
  ConsumerState<ExerciseNoteSheet> createState() => _ExerciseNoteSheetState();
}

class _ExerciseNoteSheetState extends ConsumerState<ExerciseNoteSheet> {
  late final _note = TextEditingController(text: widget.note);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Semantics(
          header: true,
          child: Text(
            widget.exercise.name,
            style: SGText.display(20, color: p.text),
          ),
        ),
        Text(
          'Shown every time you log this exercise.',
          style: SGText.body(14, color: p.textDim),
        ),
        SGTextInput(
          controller: _note,
          label: 'Note',
          hint: 'Seat 4, narrow grip',
          enabled: !_saving,
          errorText: _error,
          inputFormatters: [
            LengthLimitingTextInputFormatter(maxExerciseNoteLength),
          ],
        ),
        SGButton.solid(
          label: 'Save note',
          fullWidth: true,
          onTap: _saving ? null : _save,
        ),
      ],
    );
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(dbProvider)
          .setSetting(exerciseNoteKey(widget.exercise.id), _note.text.trim());
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save the note. Check your connection.';
      });
    }
  }
}
