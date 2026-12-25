import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../db/queries.dart';
import '../providers.dart';
import '../services/rest_settings.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_list.dart';

final restSettingSavingProvider = NotifierProvider<RestSettingSaving, bool>(
  RestSettingSaving.new,
);

class RestSettingSaving extends Notifier<bool> {
  @override
  bool build() => false;

  Future<bool> save(Future<void> Function(AppDatabase) write) async {
    final db = ref.read(dbProvider);
    state = true;
    try {
      await write(db);
      return true;
    } catch (_) {
      return false;
    } finally {
      state = false;
    }
  }
}

Future<void> saveRestSetting(
  BuildContext context,
  WidgetRef ref,
  Future<void> Function(AppDatabase) write, {
  required String failure,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final saved = await ref.read(restSettingSavingProvider.notifier).save(write);
  if (saved) return;
  messenger.showSnackBar(SnackBar(content: Text(failure)));
}

class RestSettingsSection extends ConsumerWidget {
  const RestSettingsSection({super.key, required this.rowGap});

  final double rowGap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stored = ref.watch(restSettingsProvider).value;
    final saving = ref.watch(restSettingSavingProvider);
    final settings = stored ?? readRestSettings(const {});
    final canChange = stored != null && !saving;

    Widget restTime(String label, String key, int seconds) => _RestTimeStepper(
      label: label,
      seconds: seconds,
      enabled: canChange && settings.enabled,
      onChanged: (next) => _save(context, ref, key, '$next'),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: rowGap,
      children: [
        _SettingSwitch(
          title: 'Rest timer',
          subtitle: 'Count down after each saved set',
          value: settings.enabled,
          onChanged: canChange
              ? (on) => _save(context, ref, restTimerKey, on ? 'on' : 'off')
              : null,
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
        _SettingSwitch(
          title: 'End sound',
          subtitle: 'Play a short tone while the app is open',
          value: settings.sound,
          onChanged: canChange && settings.enabled
              ? (on) => _save(context, ref, restSoundKey, on ? 'on' : 'off')
              : null,
        ),
      ],
    );
  }

  Future<void> _save(
    BuildContext context,
    WidgetRef ref,
    String key,
    String value,
  ) => saveRestSetting(
    context,
    ref,
    (db) => db.setSetting(key, value),
    failure: 'Could not save the rest timer setting.',
  );
}

class _SettingSwitch extends StatelessWidget {
  const _SettingSwitch({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => SGListItem(
    title: title,
    subtitle: subtitle,
    trailing: Semantics(
      label: title,
      child: Switch(value: value, onChanged: onChanged),
    ),
  );
}

class _RestTimeStepper extends StatelessWidget {
  const _RestTimeStepper({
    required this.label,
    required this.seconds,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final int seconds;
  final bool enabled;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => SGStepper(
    label: label,
    value: seconds,
    min: minRestSeconds,
    max: maxRestSeconds,
    step: restStepSeconds,
    format: (value) => formatRest(value.toInt()),
    directInput: false,
    enabled: enabled,
    onChanged: (value) => onChanged(value.toInt()),
  );
}
