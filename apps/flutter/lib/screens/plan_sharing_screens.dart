import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:strength_guru_core/services/plan_file.dart';

import '../db/queries.dart';
import '../models/meso_import_data.dart';
import '../providers.dart';
import '../services/plan_files.dart';
import '../theme/sg_atoms.dart';
import '../widgets/brand_mark.dart';
import '../theme/sg_forms.dart';
import '../theme/sg_list.dart';
import '../theme/tokens.dart';
import '../widgets/plan_preview.dart';

class SharePlanScreen extends ConsumerStatefulWidget {
  const SharePlanScreen({super.key, required this.mesoId});

  final String mesoId;

  @override
  ConsumerState<SharePlanScreen> createState() => _SharePlanScreenState();
}

class _SharePlanScreenState extends ConsumerState<SharePlanScreen> {
  final _name = TextEditingController();
  late final Future<SharedPlanExport> _export = _load();

  Future<SharedPlanExport> _load() async {
    final export = await ref
        .read(dbProvider)
        .exportMesoForSharing(widget.mesoId);
    _name.text = export.data.name;
    return export;
  }

  Future<void> _share(MesoImportData data) async {
    final messenger = ScaffoldMessenger.of(context);
    data.name = _name.text;
    try {
      await ref.read(planFileSharerProvider)(encodePlanFile(data));
    } on PlanFileException catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('This block cannot be shared. $error')),
      );
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not share the plan: $error')),
      );
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _export,
    builder: (context, snapshot) {
      final export = snapshot.data;
      return Scaffold(
        appBar: sgAppBar(context, 'Share plan'),
        body: export != null
            ? _preview(export)
            : snapshot.hasError
            ? SGListMessage(
                'Could not read the block: ${snapshot.error}',
                error: true,
              )
            : Center(child: LoadingMark()),
        bottomNavigationBar: export == null
            ? null
            : PlanAction(
                label: kIsWeb ? 'Download file' : 'Share file',
                onTap: () => _share(export.data),
              ),
      );
    },
  );

  Widget _preview(SharedPlanExport export) {
    final p = pal(context);
    final body = SGText.body(14, color: p.textDim);
    return PlanPage(
      children: [
        SGTextInput(controller: _name, label: 'Block name', hint: 'Block name'),
        const SizedBox(height: 8),
        Text(
          'Check the names before sharing. The block name, day labels and '
          'custom exercise names are your own text.',
          style: body,
        ),
        for (final note in export.notes)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(note, style: SGText.body(14, color: p.warn)),
          ),
        const PlanHeading('Included'),
        Text(
          'Block name, day labels, exercise names and muscle groups, the '
          'schedule of every week, sets with their rep and RIR targets '
          '(the progression) and deload weeks.',
          style: body,
        ),
        const PlanHeading('Not included'),
        Text(
          'Logged sets and weights, session dates and history, the start '
          'date, settings, account details, private notes and identifiers.',
          style: body,
        ),
        const SizedBox(height: 16),
        Text('${export.data.numWeeks} weeks', style: body),
        PlanDeloads(export.data),
        PlanSessions(export.data),
      ],
    );
  }
}

class ImportPlanScreen extends ConsumerStatefulWidget {
  const ImportPlanScreen({super.key, required this.bytes});

  final Uint8List bytes;

  @override
  ConsumerState<ImportPlanScreen> createState() => _ImportPlanScreenState();
}

class _ImportPlanScreenState extends ConsumerState<ImportPlanScreen> {
  MesoImportData? _data;
  String? _problem;
  bool _importing = false;

  @override
  void initState() {
    super.initState();
    try {
      _data = decodePlanFile(widget.bytes);
    } on PlanFileException catch (error) {
      _problem = error.message;
    }
  }

  Future<void> _import(MesoImportData data) async {
    setState(() => _importing = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final meso = await ref.read(dbProvider).importMesoFromPlan(data);
      if (mounted) openNewBlock(context, ref, meso, data);
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not import the plan: $error')),
      );
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final data = _data;
    final body = SGText.body(14, color: p.textDim);
    return Scaffold(
      appBar: sgAppBar(context, 'Import shared plan'),
      body: data == null
          ? SGListMessage('$_problem Nothing was imported.', error: true)
          : PlanPage(
              children: [
                Text(data.name, style: SGText.display(20, color: p.text)),
                const SizedBox(height: 8),
                Text(
                  '${data.numWeeks} weeks · ${data.days.length} days listed',
                  style: body,
                ),
                PlanDeloads(data),
                const SizedBox(height: 8),
                Text(
                  'Importing adds an independent copy that becomes your active '
                  'block. Your other blocks stay unchanged. Exercises you '
                  'already have keep their own muscle group.',
                  style: body,
                ),
                PlanSessions(data),
              ],
            ),
      bottomNavigationBar: data == null
          ? null
          : PlanAction(
              label: _importing ? 'Importing...' : 'Import plan',
              onTap: _importing ? null : () => _import(data),
            ),
    );
  }
}
