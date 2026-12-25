import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../db/queries.dart';
import '../providers.dart';
import '../services/api.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_list.dart';
import '../theme/tokens.dart';
import '../widgets/about_sheet.dart';
import '../widgets/ai_jobs_sheet.dart';
import '../widgets/sync_status.dart';
import '../widgets/training_data_actions.dart';
import '../widgets/brand_mark.dart';
import '../widgets/rest_settings_section.dart';
import 'body_weight_screen.dart';
import 'history_import_screen.dart';

class AccountProfileScreen extends ConsumerStatefulWidget {
  const AccountProfileScreen({
    super.key,
    required this.onAppearance,
    required this.onInvitations,
    this.signOut,
  });

  final VoidCallback onAppearance;
  final VoidCallback onInvitations;
  final VoidCallback? signOut;

  @override
  ConsumerState<AccountProfileScreen> createState() =>
      _AccountProfileScreenState();
}

class _AccountProfileScreenState extends ConsumerState<AccountProfileScreen> {
  String _version = '…';

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((info) {
      if (mounted) setState(() => _version = info.version);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final owner = ref.watch(accountOwnerProvider);
    final guidance = ref.watch(targetGuidanceProvider).value;
    final sync = ref.watch(syncClientProvider);
    final rowGap = MediaQuery.textScalerOf(context).scale(16) / 2;
    return StreamBuilder<void>(
      stream: sync?.events.stream,
      builder: (context, _) => Scaffold(
        body: Semantics(
          container: true,
          explicitChildNodes: true,
          label: 'Profile',
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            children: [
              SGPanel(
                child: Row(
                  spacing: 12,
                  children: [
                    const BrandMark(height: 45),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Your account',
                            style: SGText.display(19, color: p.text),
                          ),
                          Text(
                            sync == null
                                ? 'Saved on this device'
                                : 'Private training account',
                            style: SGText.body(14, color: p.textDim),
                          ),
                        ],
                      ),
                    ),
                    if (sync != null)
                      SGChip(
                        owner ? 'Owner' : 'Member',
                        tone: owner ? ChipTone.accent : ChipTone.neutral,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              _heading('PREFERENCES', p.textFaint),
              SGListItem(
                title: 'Appearance',
                subtitle: 'Dark, light or system',
                trailing: Icon(Icons.chevron_right, color: p.textDim),
                onTap: widget.onAppearance,
              ),
              SizedBox(height: rowGap),
              SGListItem(
                title: 'Target guidance',
                subtitle: 'Show training suggestions in the workout logger',
                trailing: Semantics(
                  label: 'Target guidance',
                  child: Switch(
                    value: guidance ?? true,
                    onChanged: guidance == null
                        ? null
                        : (value) async {
                            try {
                              await ref
                                  .read(dbProvider)
                                  .setSetting(
                                    targetGuidanceKey,
                                    value ? 'on' : 'off',
                                  );
                            } catch (_) {
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Could not save target guidance.',
                                  ),
                                ),
                              );
                            }
                          },
                  ),
                ),
              ),
              const SizedBox(height: 24),
              _heading('REST TIMER', p.textFaint),
              RestSettingsSection(rowGap: rowGap),
              const SizedBox(height: 24),
              _heading('DATA', p.textFaint),
              SGListItem(
                title: 'Import workout history',
                subtitle: 'Hevy or Strong CSV export',
                trailing: Icon(Icons.chevron_right, color: p.textDim),
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => const HistoryImportScreen(),
                  ),
                ),
              ),
              SizedBox(height: rowGap),
              SGListItem(
                title: 'Body weight',
                subtitle: 'Optional, stays on this device',
                trailing: Icon(Icons.chevron_right, color: p.textDim),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const BodyWeightScreen(),
                  ),
                ),
              ),
              SizedBox(height: rowGap),
              TrainingDataActions(rowGap: rowGap),
              const SizedBox(height: 24),
              if (sync != null) ...[
                _heading('ACCOUNT', p.textFaint),
                SGListItem(
                  title: 'Invitations',
                  subtitle: owner
                      ? 'Manage private invitation links'
                      : 'Owner access required',
                  trailing: Icon(Icons.chevron_right, color: p.textDim),
                  onTap: widget.onInvitations,
                ),
                SizedBox(height: rowGap),
                SGListItem(
                  title: 'Sync and pending changes',
                  subtitle: syncLabel(sync),
                  trailing: Icon(Icons.chevron_right, color: p.textDim),
                  onTap: () => showSyncReview(context, ref),
                ),
                SizedBox(height: rowGap),
                SGListItem(
                  title: 'Saved jobs',
                  subtitle: 'Review drafts and generation results',
                  trailing: Icon(Icons.chevron_right, color: p.textDim),
                  onTap: () => showSGSheet<void>(
                    context,
                    maxHeightFraction: .72,
                    child: const AiJobsSheet(),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              _heading('ABOUT', p.textFaint),
              SGListItem(
                title: 'About Strength Guru',
                subtitle: 'Source code, licences · Version $_version',
                trailing: Icon(Icons.chevron_right, color: p.textDim),
                onTap: () =>
                    showSGSheet<void>(context, child: const AboutSheet()),
              ),
              if (widget.signOut != null) ...[
                const SizedBox(height: 24),
                SGButton.ghost(
                  label: 'Sign out',
                  color: p.warn,
                  fullWidth: true,
                  onTap: widget.signOut,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _heading(String label, Color color) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Semantics(
      header: true,
      child: Text(label, style: SGText.mono(10, color: color, ls: 1.2)),
    ),
  );
}
