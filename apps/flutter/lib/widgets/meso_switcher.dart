import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:strength_guru/widgets/system_text_field.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../db/database.dart';
import '../db/queries.dart';
import '../models/history_import_data.dart';
import '../providers.dart';
import '../services/plan_files.dart';
import '../screens/generate_program_screen.dart';
import '../screens/meso_import_screen.dart';
import '../screens/plan_sharing_screens.dart';
import '../screens/starter_plans_screen.dart';
import '../theme/tokens.dart';
import '../theme/sg_list.dart';
import '../theme/sg_atoms.dart';
import 'ai_plan_option.dart';
import 'brand_mark.dart';

class MesoSwitcher extends ConsumerStatefulWidget {
  const MesoSwitcher({super.key, this.creating = false});

  final bool creating;

  @override
  ConsumerState<MesoSwitcher> createState() => _MesoSwitcherState();
}

class _MesoSwitcherState extends ConsumerState<MesoSwitcher> {
  late bool _creating = widget.creating;
  final _nameController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final mesosAsync = ref.watch(allMesosProvider);
    final activeMeso = ref.watch(activeMesoProvider).value;

    if (_creating) {
      return _CreationForm(
        controller: _nameController,
        mesosCount: mesosAsync.value?.length ?? 0,
        palette: p,
        onCreate: _handleCreate,
        onCancel: () => setState(() => _creating = false),
      );
    }

    final gap = SizedBox(
      height: MediaQuery.textScalerOf(context).scale(16) / 2,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text('Your plans', style: SGText.display(20, color: p.text)),
        ),
        const SizedBox(height: 16),
        mesosAsync.when(
          loading: () => const Center(child: LoadingMark()),
          error: (e, _) =>
              Text('Error: $e', style: SGText.body(13, color: p.warn)),
          data: (mesos) => Column(
            children: mesos.map((m) {
              final isActive = m.id == activeMeso?.id;
              return _MesoRow(
                meso: m,
                isActive: isActive,
                palette: p,
                onTap: isActive
                    ? () => Navigator.of(context).pop()
                    : () => _activate(m),
                onRename: (newName) => _handleRename(m, newName),
                onDuplicate: (newName) => _handleDuplicate(m, newName),
                onDelete: () => _handleDelete(m),
                onShare: isHistoryBlock(m.id) ? null : () => _handleShare(m),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 16),
        Semantics(header: true, child: const SGSectionLabel('New plan')),
        const SizedBox(height: 8),
        SGListItem(
          title: 'Starter plans',
          subtitle: 'Copy a ready-made plan',
          trailing: Icon(Icons.library_books_outlined, color: p.textDim),
          onTap: _handleStarterPlans,
        ),
        gap,
        SGListItem(
          title: 'Create blank plan',
          subtitle: 'Build each day yourself',
          trailing: Icon(Icons.add, color: p.textDim),
          onTap: () => setState(() => _creating = true),
        ),
        gap,
        SGListItem(
          title: 'Import shared plan',
          subtitle: 'Preview a plan file before copying',
          trailing: Icon(Icons.file_open_outlined, color: p.textDim),
          onTap: _handleImportShared,
        ),
        gap,
        AiPlanOption(
          title: 'Import a plan CSV',
          subtitle: 'Import a spreadsheet',
          icon: Icons.upload_file_outlined,
          onTap: _handleImportCsv,
        ),
        gap,
        AiPlanOption(
          title: 'Describe a plan',
          subtitle: 'Review an AI draft before saving',
          icon: Icons.auto_awesome_outlined,
          onTap: _handleGenerate,
        ),
      ],
    );
  }

  Future<void> _activate(Mesocycle meso) async {
    final db = ref.read(dbProvider);
    await db.activateMeso(meso.id);
    ref.invalidate(activeMesoProvider);
    ref.invalidate(allMesosProvider);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _handleRename(Mesocycle meso, String newName) async {
    final db = ref.read(dbProvider);
    await db.renameMeso(meso.id, newName);
    ref.invalidate(activeMesoProvider);
    ref.invalidate(allMesosProvider);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _handleDuplicate(Mesocycle meso, String newName) async {
    final db = ref.read(dbProvider);
    await db.duplicateMeso(meso.id, newName);
    ref.invalidate(activeMesoProvider);
    ref.invalidate(allMesosProvider);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _handleDelete(Mesocycle meso) async {
    final db = ref.read(dbProvider);
    await db.deleteMeso(meso.id);
    ref.invalidate(activeMesoProvider);
    ref.invalidate(allMesosProvider);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _handleCreate(String name) async {
    final db = ref.read(dbProvider);
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    await db.createMeso(trimmed);
    ref.invalidate(activeMesoProvider);
    ref.invalidate(allMesosProvider);
    if (mounted) {
      ref.read(tabIndexProvider.notifier).state = 1;
      Navigator.of(context).pop();
    }
  }

  void _handleStarterPlans() {
    final nav = Navigator.of(context);
    nav.pop();
    nav.push(MaterialPageRoute(builder: (_) => const StarterPlansScreen()));
  }

  void _handleShare(Mesocycle meso) {
    final nav = Navigator.of(context);
    nav.pop();
    nav.push(
      MaterialPageRoute(builder: (_) => SharePlanScreen(mesoId: meso.id)),
    );
  }

  Future<void> _handleImportShared() async {
    final bytes = await ref.read(planFilePickerProvider)();
    if (bytes == null || !mounted) return;
    final nav = Navigator.of(context);
    nav.pop();
    nav.push(MaterialPageRoute(builder: (_) => ImportPlanScreen(bytes: bytes)));
  }

  void _handleGenerate() {
    final nav = Navigator.of(context);
    nav.pop();
    nav.push(MaterialPageRoute(builder: (_) => const GenerateProgramScreen()));
  }

  Future<void> _handleImportCsv() async {
    final csvContent = await pickProgramCsv();
    if (csvContent == null || !mounted) return;
    final nav = Navigator.of(context);
    nav.pop();
    nav.push(
      MaterialPageRoute(
        builder: (_) => MesoImportScreen(csvContent: csvContent),
      ),
    );
  }
}

Future<String?> pickProgramCsv() async {
  final result = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['csv'],
    withData: true,
  );
  if (result == null) return null;

  try {
    final bytes = result.files.single.bytes;
    if (bytes == null) return null;

    try {
      return utf8.decode(bytes);
    } catch (_) {
      return latin1.decode(bytes);
    }
  } catch (e) {
    debugPrint('Error reading CSV: $e');
    return null;
  }
}

Future<String?> _showNameDialog(
  BuildContext context,
  String title,
  String initialValue,
) async {
  final controller = TextEditingController(text: initialValue);
  final p = pal(context);
  return showSGSheet<String>(
    context,
    isScrollControlled: true,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: SGText.display(20, color: p.text),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 16),
        SystemTextField(
          controller: controller,
          autofocus: true,
          style: SGText.body(15, color: p.text),
          decoration: InputDecoration(
            hintText: 'Name',
            hintStyle: SGText.body(15, color: p.textFaint),
          ),
          onSubmitted: (v) => Navigator.pop(context, v.trim()),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: SGButton.ghost(
                label: 'Cancel',
                color: p.textDim,
                fullWidth: true,
                onTap: () => Navigator.pop(context),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SGButton.solid(
                label: 'Confirm',
                fullWidth: true,
                onTap: () => Navigator.pop(context, controller.text.trim()),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class _MesoRow extends StatelessWidget {
  final Mesocycle meso;
  final bool isActive;
  final SGPalette palette;
  final VoidCallback? onTap;
  final Function(String newName)? onRename;
  final Function(String newName)? onDuplicate;
  final VoidCallback? onDelete;
  final VoidCallback? onShare;

  const _MesoRow({
    required this.meso,
    required this.isActive,
    required this.palette,
    required this.onTap,
    this.onRename,
    this.onDuplicate,
    this.onDelete,
    required this.onShare,
  });

  @override
  Widget build(BuildContext context) {
    void showActions() {
      showSGSheet(
        context,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              meso.name,
              style: SGText.display(20, color: palette.text),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 16),
            SGButton.ghost(
              label: 'Rename',
              color: palette.textDim,
              fullWidth: true,
              onTap: () async {
                Navigator.pop(context);
                final newName = await _showNameDialog(
                  context,
                  'Rename',
                  meso.name,
                );
                if (newName != null && newName.isNotEmpty) {
                  onRename?.call(newName);
                }
              },
            ),
            const SizedBox(height: 10),
            SGButton.ghost(
              label: 'Duplicate',
              color: palette.textDim,
              fullWidth: true,
              onTap: () async {
                Navigator.pop(context);
                final newName = await _showNameDialog(
                  context,
                  'Duplicate',
                  '${meso.name} (Copy)',
                );
                if (newName != null && newName.isNotEmpty) {
                  onDuplicate?.call(newName);
                }
              },
            ),
            if (onShare case final share?) ...[
              const SizedBox(height: 10),
              SGButton.ghost(
                label: 'Share plan',
                color: palette.textDim,
                fullWidth: true,
                onTap: () {
                  Navigator.pop(context);
                  share();
                },
              ),
            ],
            const SizedBox(height: 10),
            SGButton.ghost(
              label: 'Delete',
              color: palette.warn,
              fullWidth: true,
              onTap: () async {
                final confirm = await showSGConfirmation(
                  context,
                  title: 'Delete plan?',
                  message: 'Are you sure you want to delete "${meso.name}"?',
                  confirmLabel: 'Delete',
                );
                if (confirm == true) {
                  if (context.mounted) Navigator.pop(context);
                  onDelete?.call();
                }
              },
            ),
            const SizedBox(height: 10),
            SGButton.ghost(
              label: 'Cancel',
              color: palette.textDim,
              fullWidth: true,
              onTap: () => Navigator.pop(context),
            ),
          ],
        ),
      );
    }

    final radius = BorderRadius.circular(SGRadius.card);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        container: true,
        button: true,
        selected: isActive,
        child: Material(
          color: isActive
              ? palette.accent.withValues(alpha: 0.08)
              : palette.chipBg,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(
              color: isActive
                  ? palette.accent.withValues(alpha: 0.3)
                  : palette.border,
              width: isActive ? 1.5 : 0.5,
            ),
          ),
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            onLongPress: showActions,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isActive ? palette.accent : palette.textFaint,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          meso.name,
                          style: SGText.display(
                            16,
                            color: palette.text,
                            weight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${DateFormat('d MMM yyyy').format(meso.startDate)} · '
                          '${meso.numWeeks} weeks',
                          style: SGText.mono(11, color: palette.textFaint),
                        ),
                      ],
                    ),
                  ),
                  if (isActive) const SGChip('Active', tone: ChipTone.accent),
                  IconButton(
                    tooltip: 'Actions for ${meso.name}',
                    icon: Icon(Icons.more_vert, color: palette.textDim),
                    onPressed: showActions,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CreationForm extends StatelessWidget {
  final TextEditingController controller;
  final int mesosCount;
  final SGPalette palette;
  final Future<void> Function(String name) onCreate;
  final VoidCallback onCancel;

  const _CreationForm({
    required this.controller,
    required this.mesosCount,
    required this.palette,
    required this.onCreate,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final placeholder = 'Plan ${mesosCount + 1}';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Create a plan', style: SGText.display(20, color: palette.text)),
        const SizedBox(height: 4),
        Text(
          'Start with a five-week template. Edit any day or add weeks after creating.',
          style: SGText.body(13, color: palette.textDim),
        ),
        const SizedBox(height: 16),
        SystemTextField(
          controller: controller,
          autofocus: true,
          style: SGText.body(15, color: palette.text),
          decoration: InputDecoration(
            labelText: 'Plan name',
            hintText: placeholder,
            hintStyle: SGText.body(15, color: palette.textFaint),
          ),
          onSubmitted: (v) => onCreate(v.isEmpty ? placeholder : v),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: SGButton.ghost(
                label: 'Cancel',
                color: palette.textDim,
                fullWidth: true,
                onTap: onCancel,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SGButton.solid(
                label: 'Create plan',
                fullWidth: true,
                onTap: () {
                  final v = controller.text.trim();
                  onCreate(v.isEmpty ? placeholder : v);
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}
