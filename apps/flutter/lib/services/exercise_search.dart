bool matchesExerciseSearch(String name, String search) {
  final candidate = name.toLowerCase();
  return search
      .toLowerCase()
      .trim()
      .split(RegExp(r'\s+'))
      .every(candidate.contains);
}
