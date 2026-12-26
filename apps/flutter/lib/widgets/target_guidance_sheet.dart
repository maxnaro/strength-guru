import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme/sg_atoms.dart';
import '../theme/tokens.dart';
import 'set_target.dart';

class TargetGuidanceSheet extends ConsumerWidget {
  const TargetGuidanceSheet({
    super.key,
    required this.request,
    required this.onError,
  });

  final SetTargetRequest request;
  final ValueChanged<String> onError;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = pal(context);
    final target = watchSetTarget(ref, request);
    final explanation = target.dismissed
        ? 'Suggestions are hidden for this exercise today.'
        : target.guidance ?? 'There is no suggestion for this set.';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: MediaQuery.textScalerOf(context).scale(12),
      children: [
        Text('Why this target?', style: SGText.display(20, color: p.text)),
        Text(explanation, style: SGText.body(14, color: p.textDim)),
        if (target.dismissed)
          SGButton.soft(
            label: 'Show suggestion',
            color: p.accent,
            onTap: () => _setDismissed(ref, false),
          )
        else if (target.guidance != null)
          SGButton.soft(
            label: 'Dismiss',
            onTap: () {
              _setDismissed(ref, true);
              Navigator.pop(context);
            },
          ),
      ],
    );
  }

  Future<void> _setDismissed(WidgetRef ref, bool dismissed) =>
      setGuidanceDismissed(ref, request.guidanceKey!, dismissed, onError);
}
