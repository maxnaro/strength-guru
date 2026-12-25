import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../platform/share_file.dart';
import '../services/body_weight.dart';
import '../services/rest_timer.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_forms.dart';
import '../theme/sg_list.dart';
import '../theme/sg_motion.dart';
import '../theme/sg_toggle.dart';
import '../theme/tokens.dart';

const bodyWeightExplanation = [
  (
    'What is stored',
    'Each weight you enter, with its unit and measurement date. Entering it is optional.',
  ),
  (
    'Where',
    'Only on this device, separately for each account. It is never synced, added to backups or sent to AI.',
  ),
  (
    'What it is used for',
    'Suggesting added weight for dips, pull-ups and chin-ups. Sets you log, including the added weight, remain normal training data.',
  ),
  (
    'How to delete it',
    'Delete one entry or turn this off here at any time. Signing out deletes every measurement. '
        'Clearing the browser’s data or removing the app deletes them too. Export a file first to keep a copy.',
  ),
];

Future<void> signOutForgettingBodyWeight(
  BuildContext context,
  WidgetRef ref,
  Future<void> Function() signOut,
) async {
  final store = ref.read(bodyWeightStoreProvider);
  final restTimer = ref.read(restTimerProvider.notifier);
  final stored = await store.read().then<BodyWeightLog?>(
    (log) => log,
    onError: (_) => null,
  );
  if (stored != null && stored.measurements.isNotEmpty) {
    if (!context.mounted) return;
    final confirmed = await showSGConfirmation(
      context,
      title: 'Sign out?',
      message:
          'Signing out deletes your body weight measurements from this device.',
      confirmLabel: 'Sign out',
    );
    if (confirmed != true) return;
  }
  try {
    await Future.wait([store.write(BodyWeightLog()), restTimer.clear()]);
  } finally {
    await signOut();
  }
}

class BodyWeightScreen extends ConsumerStatefulWidget {
  const BodyWeightScreen({super.key, this.share = shareFile});

  final Future<void> Function(Uint8List, String, String) share;

  @override
  ConsumerState<BodyWeightScreen> createState() => _BodyWeightScreenState();
}

class _BodyWeightScreenState extends ConsumerState<BodyWeightScreen> {
  final _value = TextEditingController();
  WeightUnit? _unit;
  DateTime _date = DateTime.now();
  DateTime? _editing;
  bool _busy = false;
  String? _invalid;

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  BodyWeight get _bodyWeight => ref.read(bodyWeightProvider.notifier);

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not save body weight.')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _clearForm() => setState(() {
    _value.clear();
    _editing = null;
    _date = DateTime.now();
    _invalid = null;
  });

  void _edit(BodyWeightMeasurement entry) => setState(() {
    _value.text = entry.amount.split(' ').first;
    _unit = entry.unit;
    _date = entry.date;
    _editing = entry.date;
    _invalid = null;
  });

  Future<void> _save(WeightUnit unit) async {
    final value = double.tryParse(_value.text.trim().replaceAll(',', '.'));
    final kilograms = (value ?? 0) * unit.kilogramsPerUnit;
    if (value == null || !(kilograms >= 20 && kilograms <= 500)) {
      setState(() => _invalid = 'Enter a weight between 20 and 500 kg.');
      return;
    }
    FocusScope.of(context).unfocus();
    await _run(() async {
      await _bodyWeight.save(
        BodyWeightMeasurement(date: _date, value: value, unit: unit),
        replacing: _editing,
      );
      if (mounted) _clearForm();
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDialog<DateTime>(
      context: context,
      animationStyle: SGMotion.dialog(context),
      builder: (_) => DatePickerDialog(
        initialDate: _date,
        firstDate: DateTime(1900),
        lastDate: DateTime.now(),
      ),
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  Future<void> _delete(BodyWeightMeasurement entry) async {
    final confirmed = await showSGConfirmation(
      context,
      title: 'Delete measurement?',
      message: '${entry.amount} on ${isoDay(entry.date)}',
      confirmLabel: 'Delete',
    );
    if (confirmed != true || !mounted) return;
    await _run(() => _bodyWeight.delete(entry.date));
    if (mounted && _editing == entry.date) _clearForm();
  }

  Future<void> _turnOff() async {
    final confirmed = await showSGConfirmation(
      context,
      title: 'Turn off body weight?',
      message: 'This deletes every measurement on this device.',
      confirmLabel: 'Turn off and delete',
    );
    if (confirmed != true || !mounted) return;
    await _run(_bodyWeight.turnOff);
    if (mounted) _clearForm();
  }

  Future<void> _export(BodyWeightLog log) => _run(
    () => widget.share(
      utf8.encode(log.toCsv()),
      'strength-guru-body-weight.csv',
      'text/csv',
    ),
  );

  @override
  Widget build(BuildContext context) {
    final log = ref.watch(bodyWeightProvider);
    final gap = MediaQuery.textScalerOf(context).scale(16) * .75;
    return Scaffold(
      appBar: sgAppBar(context, 'Body weight'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: switch (log) {
          AsyncValue(hasError: true) => const [
            SGListMessage(
              'Could not read body weight on this device.',
              error: true,
            ),
          ],
          AsyncValue(value: final stored?) =>
            stored.enabled ? _measurements(stored, gap) : _optIn(gap),
          _ => const [SGListMessage('Loading…')],
        },
      ),
    );
  }

  List<Widget> _explanation() {
    final p = pal(context);
    return [
      for (final (heading, text) in bodyWeightExplanation) ...[
        Text(heading, style: SGText.body(15, weight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(text, style: SGText.body(14, color: p.textDim)),
        const SizedBox(height: 14),
      ],
    ];
  }

  List<Widget> _optIn(double gap) => [
    ..._explanation(),
    SizedBox(height: gap),
    SGButton.solid(
      label: 'Turn on body weight',
      fullWidth: true,
      onTap: _busy ? null : () => _run(_bodyWeight.turnOn),
    ),
  ];

  List<Widget> _measurements(BodyWeightLog log, double gap) {
    final p = pal(context);
    final unit = _unit ?? log.measurements.lastOrNull?.unit ?? WeightUnit.kg;
    return [
      SGTextInput(
        controller: _value,
        label: 'Body weight (${unit.name})',
        hint: unit == WeightUnit.kg ? '80' : '176',
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        errorText: _invalid,
      ),
      SizedBox(height: gap),
      SGToggle(
        first: (WeightUnit.kg, 'kg'),
        second: (WeightUnit.lb, 'lb'),
        selected: unit,
        onChanged: (value) => setState(() => _unit = value),
      ),
      SizedBox(height: gap),
      SGButton.soft(
        label: 'Measured on ${isoDay(_date)}',
        fullWidth: true,
        onTap: _busy ? null : _pickDate,
      ),
      SizedBox(height: gap),
      SGButton.solid(
        label: _editing == null ? 'Add measurement' : 'Save correction',
        fullWidth: true,
        onTap: _busy ? null : () => _save(unit),
      ),
      if (_editing != null) ...[
        SizedBox(height: gap),
        SGButton.ghost(
          label: 'Cancel',
          fullWidth: true,
          onTap: _busy ? null : _clearForm,
        ),
      ],
      const SizedBox(height: 24),
      if (log.measurements.isEmpty) const SGListMessage('No measurements yet.'),
      for (final entry in log.measurements.reversed)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: SGListItem(
            title: entry.amount,
            subtitle: isoDay(entry.date),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Correct ${isoDay(entry.date)}',
                  onPressed: _busy ? null : () => _edit(entry),
                  icon: const Icon(Icons.edit_outlined),
                ),
                IconButton(
                  tooltip: 'Delete ${isoDay(entry.date)}',
                  onPressed: _busy ? null : () => _delete(entry),
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ),
        ),
      if (log.measurements.isNotEmpty) ...[
        SizedBox(height: gap),
        SGButton.soft(
          label: 'Export file',
          fullWidth: true,
          onTap: _busy ? null : () => _export(log),
        ),
      ],
      const SizedBox(height: 24),
      ..._explanation(),
      SizedBox(height: gap),
      SGButton.ghost(
        label: 'Turn off and delete',
        color: p.warn,
        fullWidth: true,
        onTap: _busy ? null : _turnOff,
      ),
    ];
  }
}
