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

  final weightText = match.namedGroup('weight');
  final weight = weightText == null ? null : double.tryParse(weightText);
  if (weightText != null &&
      (weight == null || !weight.isFinite || weight > 500)) {
    throw const FormatException('Enter a weight between 0 and 500 kg.');
  }

  final reps = int.tryParse(match.namedGroup('reps')!);
  if (reps == null || reps < 1 || reps > 50) {
    throw const FormatException(
      'Enter a whole number of reps between 1 and 50.',
    );
  }

  final rir = int.tryParse(
    (match.namedGroup('rirBefore') ?? match.namedGroup('rirAfter'))!,
  );
  if (rir == null || rir < 0 || rir > 5) {
    throw const FormatException('Choose an RIR between 0 and 5.');
  }

  return (weight: weight, reps: reps, rir: rir);
}
