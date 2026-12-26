import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/reserved_height.dart';

class MessageClearance extends ConsumerWidget {
  const MessageClearance({
    super.key,
    required this.enabled,
    required this.child,
  });

  static const _margin = EdgeInsets.fromLTRB(15, 5, 15, 10);

  static const _actionShareBeforeWrapping = .4;

  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context).snackBarTheme;
    final height =
        ref.watch(loggingAreaHeightProvider) +
        ref.watch(dayControlHeightProvider);
    return SnackBarTheme(
      data: enabled && height > 0
          ? theme.copyWith(
              insetPadding: _margin + EdgeInsets.only(bottom: height),
              actionOverflowThreshold: _actionShareBeforeWrapping,
            )
          : theme,
      child: child,
    );
  }
}
