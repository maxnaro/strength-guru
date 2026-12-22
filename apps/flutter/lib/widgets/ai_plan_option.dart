import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/ai_status.dart';
import '../theme/sg_list.dart';
import '../theme/tokens.dart';

const aiUnavailableReason = 'Unavailable: AI is not running on this server.';

class AiPlanOption extends ConsumerWidget {
  const AiPlanOption({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = pal(context);
    final enabled = ref.watch(aiAvailableProvider).value != false;
    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      child: SGListItem(
        title: title,
        subtitle: enabled ? subtitle : aiUnavailableReason,
        trailing: Icon(icon, color: enabled ? p.textDim : p.textFaint),
        enabled: enabled,
        onTap: enabled ? onTap : null,
      ),
    );
  }
}
