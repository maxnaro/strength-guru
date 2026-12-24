import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/queries.dart';
import '../providers.dart';
import '../seed/seeder.dart';
import '../services/backup_service.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_list.dart';
import '../theme/tokens.dart';

class TrainingDataActions extends ConsumerStatefulWidget {
  const TrainingDataActions({super.key, required this.rowGap});

  final double rowGap;

  @override
  ConsumerState<TrainingDataActions> createState() =>
      _TrainingDataActionsState();
}

class _TrainingDataActionsState extends ConsumerState<TrainingDataActions> {
  bool _working = false;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: widget.rowGap,
      children: [
        _action(
          title: 'Backup',
          subtitle: 'Save a copy of your training data',
          icon: Icons.backup_outlined,
          onTap: _backup,
        ),
        _action(
          title: 'Restore',
          subtitle: 'Replace training data with a backup file',
          icon: Icons.settings_backup_restore,
          onTap: _restore,
        ),
        _action(
          title: 'Re-seed',
          subtitle: 'Delete training data and load the demo plan',
          icon: Icons.refresh,
          destructive: true,
          onTap: _reseed,
        ),
        _action(
          title: 'Wipe data',
          subtitle: 'Permanently delete all training data',
          icon: Icons.delete_outline,
          destructive: true,
          onTap: _wipe,
        ),
        if (_working)
          LinearProgressIndicator(color: p.accent, backgroundColor: p.chipBg),
      ],
    );
  }

  Widget _action({
    required String title,
    required String subtitle,
    required IconData icon,
    required Future<void> Function() onTap,
    bool destructive = false,
  }) {
    final p = pal(context);
    return SGListItem(
      title: title,
      subtitle: subtitle,
      enabled: !_working,
      destructive: destructive,
      trailing: Icon(icon, color: destructive ? p.warn : p.textDim),
      onTap: _working ? null : onTap,
    );
  }

  Future<void> _run(String failure, Future<void> Function() action) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _working = true);
    try {
      await action();
    } catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('$failure: $error')));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _backup() =>
      _run('Backup failed', () => BackupService.backup(ref));

  Future<void> _restore() => _run('Restore failed', () async {
    final messenger = ScaffoldMessenger.of(context);
    if (await BackupService.restore(ref)) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Data restored successfully')),
      );
    }
  });

  Future<void> _reseed() async {
    final confirmed = await showSGConfirmation(
      context,
      title: 'Delete everything and re-seed?',
      message:
          'All plans, exercises and logged sets are permanently deleted and replaced with the demo plan. This cannot be undone.',
      confirmLabel: 'Delete and re-seed',
    );
    if (confirmed != true || !mounted) return;
    await _run('Re-seed failed', () async {
      final db = ref.read(dbProvider);
      if (db.hasDispatcher) {
        await db.dispatch<void>('forceReseed', {});
      } else {
        await Seeder.forceReseed(db);
      }
      _reloadPlans();
    });
  }

  Future<void> _wipe() async {
    final confirmed = await showSGConfirmation(
      context,
      title: 'Delete all training data?',
      message:
          'All plans, exercises and logged sets are permanently deleted. This cannot be undone.',
      confirmLabel: 'Delete all data',
    );
    if (confirmed != true || !mounted) return;
    await _run('Wipe failed', () async {
      await ref.read(dbProvider).wipeAllData();
      _reloadPlans();
    });
  }

  void _reloadPlans() {
    if (!mounted) return;
    ref.invalidate(activeMesoProvider);
    ref.invalidate(allMesosProvider);
    ref.invalidate(allExercisesProvider);
  }
}
