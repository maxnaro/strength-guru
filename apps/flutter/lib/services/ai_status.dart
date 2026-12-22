import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api.dart';

final aiAvailableProvider = FutureProvider.autoDispose<bool?>((ref) async {
  try {
    final status = await ref.watch(apiProvider).json('GET', 'ai/status');
    return status['aiAvailable'] as bool?;
  } catch (_) {
    return null;
  }
});
