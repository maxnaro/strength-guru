typedef SetDraft = ({double? weight, int reps, int rir});

final _singleSet = RegExp(
  r'^(?:(?<weight>[0-9]+(?:\.[0-9]+)?|\.[0-9]+)\s*kg|body\s*weight)\s*'
  r'(?:for\s+|[x×]\s*)(?<reps>[0-9]+)(?:\s*reps?)?'
  r'\s*(?:at\s+|@\s*)'
  r'(?:(?<rirBefore>[0-9]+)\s*rir|rir\s*(?<rirAfter>[0-9]+))$',
  caseSensitive: false,
);

SetDraft parseSetDescription(String description) {
  final match = _singleSet.firstMatch(description.trim());
  if (match == null) {
    throw const FormatException(
      'Enter one set, such as 80 kg for 8 at 2 RIR or '
      'bodyweight for 8 at 2 RIR.',
    );
  }

  final weight = match.namedGroup('weight') ?? '';
  final reps = match.namedGroup('reps')!;
  final rir = (match.namedGroup('rirBefore') ?? match.namedGroup('rirAfter'))!;
  final problem =
      validateSetWeight(weight) ?? validateSetReps(reps) ?? validateSetRir(rir);
  if (problem != null) throw FormatException(problem);

  return (
    weight: double.tryParse(weight),
    reps: int.parse(reps),
    rir: int.parse(rir),
  );
}

double? parseSetWeight(String text) {
  final normalized = text.trim().replaceAll(',', '.');
  if (normalized.isEmpty) return null;
  return double.tryParse(normalized);
}

String? validateSetWeight(String text) {
  if (text.trim().isEmpty) return null;
  final value = parseSetWeight(text);
  return value == null || !value.isFinite || value < 0 || value > 500
      ? 'Enter a weight between 0 and 500 kg.'
      : null;
}

String? validateSetReps(String text) {
  final value = int.tryParse(text.trim());
  return value == null || value < 1 || value > 50
      ? 'Enter a whole number of reps between 1 and 50.'
      : null;
}

String? validateSetRir(String text) {
  final value = int.tryParse(text);
  return value == null || value < 0 || value > 5
      ? 'Choose an RIR between 0 and 5.'
      : null;
}
