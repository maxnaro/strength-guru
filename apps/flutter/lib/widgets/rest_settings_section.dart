import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/queries.dart';
import '../providers.dart';
import '../services/rest_settings.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_list.dart';

final _restSettingSavingProvider = NotifierProvider<_RestSettingSaving, bool>(
  _RestSettingSaving.new,
);

class _RestSettingSaving extends Notifier<bool> {
  @override
  bool build() => false;

  Future<bool> save(String key, String value) async {
    final db = ref.read(dbProvider);
    state = true;
    try {
      await db.setSetting(key, value);
      return true;
    } catch (_) {
      return false;
    } finally {
      state = false;
    }
  }
}

class RestSettingsSection extends ConsumerWidget {
  const RestSettingsSection({super.key, required this.rowGap});

  final double rowGap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stored = ref.watch(restSettingsProvider).value;
    final saving = ref.watch(_restSettingSavingProvider);
    final settings = stored ?? readRestSettings(const {});
    final canChange = stored != null && !saving;

    Future<void> save(String key, String value) async {
      final messenger = ScaffoldMessenger.of(context);
      final saved = await ref
          .read(_restSettingSavingProvider.notifier)
          .save(key, value);
      if (saved) return;
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not save the rest timer setting.')),
      );
    }

    Widget restTime(String label, String key, int seconds) => SGStepper(
      label: label,
      value: seconds,
      min: minRestSeconds,
      max: maxRestSeconds,
      step: restStepSeconds,
      format: (value) => formatRest(value.toInt()),
      directInput: false,
      enabled: canChange && settings.enabled,
      onChanged: (value) => save(key, '${value.toInt()}'),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: rowGap,
      children: [
        SGListItem(
          title: 'Rest timer',
          subtitle: 'Count down after each saved set',
          trailing: Semantics(
            label: 'Rest timer',
            child: Switch(
              value: settings.enabled,
              onChanged: canChange
                  ? (value) => save(restTimerKey, value ? 'on' : 'off')
                  : null,
            ),
          ),
        ),
        restTime(
          'Compound rest',
          restCompoundSecondsKey,
          settings.compoundSeconds,
        ),
        restTime(
          'Accessory rest',
          restAccessorySecondsKey,
          settings.accessorySeconds,
        ),
      ],
    );
  }
}
