import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:string_similarity/string_similarity.dart';

import '../db/database.dart';
import '../db/default_exercises.dart';
import '../db/queries.dart';
import '../models/history_import_data.dart';
import '../providers.dart';
import '../services/history_import.dart';
import '../theme/groups.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_forms.dart';
import '../theme/sg_list.dart';
import '../theme/tokens.dart';
import '../widgets/brand_mark.dart';

const _suggestionThreshold = 0.5;
const _visibleRows = 20;
const _visibleLibraryMatches = 30;

Future<List<int>?> pickHistoryFile() async {
  final result = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['csv'],
  );
  return result?.files.single.readAsBytes();
}

class HistoryImportScreen extends ConsumerStatefulWidget {
  const HistoryImportScreen({super.key, this.pickFile = pickHistoryFile});

  final Future<List<int>?> Function() pickFile;

  @override
  ConsumerState<HistoryImportScreen> createState() =>
      _HistoryImportScreenState();
}

class _HistoryImportScreenState extends ConsumerState<HistoryImportScreen> {
  ParsedHistory? _parsed;
  List<LibraryExercise> _library = const [];
  Map<String, HistoryExercise> _choices = {};
  Map<String, LibraryExercise> _suggestions = {};
  WeightUnit? _unit;
  bool _includeWarmups = false;
  bool _importing = false;
  HistoryImportResult? _result;
  String? _error;

  Future<void> _chooseFile() async {
    try {
      final bytes = await widget.pickFile();
      if (bytes == null || !mounted) return;
      final parsed = parseHistory(decodeHistoryFile(bytes));
      final library = await _loadLibrary();
      if (!mounted) return;
      setState(() {
        _parsed = parsed;
        _library = library;
        _unit = parsed.unit;
        _result = null;
        _error = null;
        _choices = {};
        _suggestions = {};
        for (final title in parsed.titles) {
          final match = matchExercise(title, library);
          _choices[title] = match == null
              ? HistoryExercise(title: title, name: title)
              : _choice(title, match);
          if (match != null) continue;
          if (_suggest(title) case final suggestion?) {
            _suggestions[title] = suggestion;
          }
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _parsed = null;
        _error = error is FormatException
            ? error.message
            : 'Could not read the file. $error';
      });
    }
  }

  Future<List<LibraryExercise>> _loadLibrary() async {
    final saved = await ref.read(dbProvider).allExercises();
    final names = {for (final exercise in saved) exercise.name};
    return [
      for (final Exercise exercise in saved)
        (id: exercise.id, name: exercise.name, group: exercise.group),
      for (final exercise in kAllDefaultExercises)
        if (names.add(exercise.name))
          (id: null, name: exercise.name, group: exercise.group),
    ];
  }

  LibraryExercise? _suggest(String title) {
    LibraryExercise? best;
    var bestScore = _suggestionThreshold;
    for (final exercise in _library) {
      final score = title.toLowerCase().similarityTo(
        exercise.name.toLowerCase(),
      );
      if (score >= bestScore) {
        best = exercise;
        bestScore = score;
      }
    }
    return best;
  }

  void _choose(String title, HistoryExercise choice) => setState(() {
    _choices[title] = choice;
    _suggestions.remove(title);
  });

  Future<void> _changeMatch(String title) async {
    final choice = await showSGSheet<HistoryExercise>(
      context,
      isScrollControlled: true,
      child: _MatchSheet(
        title: title,
        library: _library,
        group: _choices[title]!.group,
      ),
    );
    if (choice != null && mounted) _choose(title, choice);
  }

  Future<void> _import(HistoryPlan plan) async {
    final db = ref.read(dbProvider);
    setState(() {
      _importing = true;
      _error = null;
    });
    var result = const HistoryImportResult();
    try {
      for (final batch in plan.batches) {
        result += await db.importHistory(batch);
      }
      if (mounted) setState(() => _result = result);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error =
              'The import stopped after ${result.added} new sets. Importing the same '
              'file again is safe. $error',
        );
      }
    } finally {
      if (mounted) {
        ref.invalidate(allExercisesProvider);
        ref.invalidate(sessionLogProvider);
        ref.invalidate(mesoSessionLogsProvider);
        setState(() => _importing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final gap = MediaQuery.textScalerOf(context).scale(16) / 2;
    final parsed = _parsed;
    return PopScope(
      canPop: !_importing,
      child: Scaffold(
        appBar: sgAppBar(context, 'Import workout history'),
        body: _importing
            ? const Center(child: LoadingMark())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  if (_result case final result?)
                    ..._summary(result, gap)
                  else ...[
                    Text(
                      'Bring in a CSV export from Hevy or Strong. Nothing is '
                      'saved until you press Import.',
                      style: SGText.body(14, color: p.textDim),
                    ),
                    SizedBox(height: gap),
                    SGButton.soft(
                      label: parsed == null
                          ? 'Choose CSV file'
                          : 'Choose another file',
                      color: p.text,
                      fullWidth: true,
                      onTap: _chooseFile,
                    ),
                    if (_error case final error?) ...[
                      SizedBox(height: gap),
                      SGListMessage(error, error: true),
                    ],
                    if (parsed != null) ..._review(parsed, gap),
                    SizedBox(height: gap),
                    SGButton.ghost(
                      label: 'Cancel',
                      color: p.textDim,
                      fullWidth: true,
                      onTap: () => Navigator.of(context).pop(),
                    ),
                  ],
                ],
              ),
      ),
    );
  }

  List<Widget> _summary(HistoryImportResult result, double gap) {
    final HistoryImportResult(:added, :differing, :held) = result;
    return [
      SGListMessage(
        added > 0
            ? 'Imported $added new sets. Find them in the history plans under '
                  'Your plans and in the plan reports.'
            : differing.isEmpty && held.isEmpty
            ? 'Nothing new to import. Every set in this file is already here.'
            : 'No sets were imported.',
      ),
      if (differing.isNotEmpty)
        ..._notes(
          differing.length == 1
              ? '1 set differs from what was imported and was left alone.'
              : '${differing.length} sets differ from what was imported and '
                    'were left alone.',
          differing,
          gap,
        ),
      if (held.isNotEmpty)
        ..._notes(
          'Not imported, because these cannot be told apart from changed '
          'versions of earlier sets (${held.length}).',
          held,
          gap,
        ),
      SizedBox(height: gap * 2),
      SGButton.solid(
        label: 'Done',
        fullWidth: true,
        onTap: () => Navigator.of(context).pop(),
      ),
    ];
  }

  List<Widget> _notes(String message, List<HistoryNote> notes, double gap) {
    final style = SGText.body(14, color: pal(context).text);
    return [
      SizedBox(height: gap * 2),
      Text(message, style: style),
      SizedBox(height: gap),
      for (final note in notes.take(_visibleRows))
        Text(
          '${note.title}, '
          '${DateFormat('d MMM yyyy').format(historyDate(note.start))}: '
          '${note.weight == null ? '' : '${NumberFormat('0.##').format(note.weight)} × '}'
          '${note.reps}',
          style: style,
        ),
      if (notes.length > _visibleRows)
        Text('And ${notes.length - _visibleRows} more.', style: style),
    ];
  }

  List<Widget> _review(ParsedHistory parsed, double gap) {
    final p = pal(context);
    final ready = !parsed.needsUnit || _unit != null;
    final plan = ready
        ? planHistory(
            parsed,
            exercises: _choices,
            unit: _unit,
            includeWarmups: _includeWarmups,
          )
        : null;
    final warmups = parsed.rows.where((row) => row.warmup).length;
    final errors = plan?.errors ?? parsed.errors;
    Widget heading(String label) => Padding(
      padding: EdgeInsets.only(top: gap * 2, bottom: gap),
      child: SGSectionLabel(label),
    );
    Widget line(String text) =>
        Text(text, style: SGText.body(14, color: p.text));

    return [
      heading(
        'WEIGHT UNIT IN THIS ${parsed.source.label.toUpperCase()} EXPORT',
      ),
      if (parsed.unit != null || parsed.needsUnit)
        SGChoiceRow<WeightUnit?>(
          options: const [
            (WeightUnit.kg, 'kg', 'kilograms'),
            (WeightUnit.lb, 'lb', 'pounds'),
          ],
          value: _unit,
          onChanged: (unit) => setState(() => _unit = unit),
        )
      else
        line('Each weighted row states its own unit.'),
      if (!ready) ...[
        SizedBox(height: gap),
        line(
          parsed.rows.any((row) => (row.weight ?? 0) > 0 && row.unit != null)
              ? 'Some rows do not say whether their weight is in kg or lb. '
                    'Choose the unit for those rows to continue.'
              : 'The file does not say whether weights are in kg or lb. Choose '
                    'one to continue.',
        ),
      ],
      if (parsed.unit case final stated? when _unit != stated) ...[
        SizedBox(height: gap),
        Text(
          'The file states ${stated.name}. Importing it as ${_unit!.name} '
          'changes every weight.',
          style: SGText.body(14, color: p.warn),
        ),
      ],
      if (warmups > 0) ...[
        SizedBox(height: gap),
        SGListItem(
          title: 'Include warmup sets',
          subtitle: _includeWarmups
              ? '${_count(warmups, 'warmup set')} will count as working sets.'
              : 'Left out: ${_count(warmups, 'warmup set')}, because the logger '
                    'cannot mark warmups.',
          trailing: Semantics(
            label: 'Include warmup sets',
            child: Switch(
              value: _includeWarmups,
              onChanged: (value) => setState(() => _includeWarmups = value),
            ),
          ),
        ),
      ],
      if (plan != null) ...[
        heading('PREVIEW'),
        SGPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (plan.first case final first?)
                line(
                  '${DateFormat('d MMM yyyy').format(first)} to '
                  '${DateFormat('d MMM yyyy').format(plan.last!)}',
                ),
              line(_count(plan.days, 'training day')),
              line('${plan.sets} sets · ${plan.reps} reps'),
              line('${NumberFormat('#,##0.##').format(plan.volume)} kg volume'),
              if (plan.skipped > 0)
                line(
                  '${plan.skipped} rows without reps skipped '
                  '(cardio or timed sets)',
                ),
            ],
          ),
        ),
      ],
      if (errors.isNotEmpty) ...[
        heading('${errors.length} ROWS WILL NOT BE IMPORTED'),
        for (final error in errors.take(_visibleRows))
          line('Line ${error.line}: ${error.reason}'),
        if (errors.length > _visibleRows)
          line('And ${errors.length - _visibleRows} more.'),
      ],
      heading('EXERCISES'),
      for (final title in parsed.titles) ...[
        SGListItem(
          title: title,
          subtitle: _describe(_choices[title]!),
          trailing: Icon(Icons.chevron_right, color: p.textDim),
          onTap: () => _changeMatch(title),
        ),
        if (_suggestions[title] case final suggestion?)
          SGButton.ghost(
            label: 'Use ${suggestion.name}',
            color: p.text,
            fullWidth: true,
            onTap: () => _choose(title, _choice(title, suggestion)),
          ),
        SizedBox(height: gap),
      ],
      SGButton.solid(
        label: plan == null ? 'Import' : 'Import ${plan.sets} sets',
        fullWidth: true,
        onTap: plan == null || plan.sets == 0 ? null : () => _import(plan),
      ),
    ];
  }

  String _count(int count, String noun) =>
      '$count $noun${count == 1 ? '' : 's'}';

  String _describe(HistoryExercise choice) {
    final exists =
        choice.id != null ||
        _library.any((exercise) => exercise.name == choice.name);
    return exists
        ? 'Matches ${choice.name}'
        : 'New exercise · ${MuscleGroupX.fromString(choice.group).label}';
  }
}

HistoryExercise _choice(String title, LibraryExercise exercise) =>
    HistoryExercise(
      title: title,
      id: exercise.id,
      name: exercise.name,
      group: exercise.group,
    );

class _MatchSheet extends StatefulWidget {
  const _MatchSheet({
    required this.title,
    required this.library,
    required this.group,
  });

  final String title;
  final List<LibraryExercise> library;
  final String group;

  @override
  State<_MatchSheet> createState() => _MatchSheetState();
}

class _MatchSheetState extends State<_MatchSheet> {
  final _search = TextEditingController();
  late String _group = switch (MuscleGroupX.fromString(widget.group)) {
    MuscleGroup.rest => MuscleGroup.other.name,
    final group => group.name,
  };

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final gap = MediaQuery.textScalerOf(context).scale(16) / 2;
    final query = _search.text.trim().toLowerCase();
    final matches = widget.library
        .where((exercise) => exercise.name.toLowerCase().contains(query))
        .take(_visibleLibraryMatches);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.title, style: SGText.display(20, color: p.text)),
        SizedBox(height: gap),
        DropdownButton<String>(
          borderRadius: BorderRadius.circular(SGRadius.btn),
          value: _group,
          isExpanded: true,
          items: [
            for (final group in MuscleGroup.values)
              if (group != MuscleGroup.rest)
                DropdownMenuItem(value: group.name, child: Text(group.label)),
          ],
          onChanged: (group) => setState(() => _group = group!),
        ),
        SizedBox(height: gap),
        SGButton.soft(
          label: 'Create new exercise',
          color: p.text,
          fullWidth: true,
          onTap: () => Navigator.pop(
            context,
            HistoryExercise(
              title: widget.title,
              name: widget.title,
              group: _group,
            ),
          ),
        ),
        SizedBox(height: gap * 2),
        SGTextInput(
          controller: _search,
          label: 'Or use an existing exercise',
          hint: 'Exercise name',
          onChanged: (_) => setState(() {}),
        ),
        for (final exercise in matches) ...[
          SizedBox(height: gap),
          SGListItem(
            title: exercise.name,
            subtitle: MuscleGroupX.fromString(exercise.group).label,
            onTap: () =>
                Navigator.pop(context, _choice(widget.title, exercise)),
          ),
        ],
      ],
    );
  }
}
