import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import 'api.dart';
import 'guidance_dismissal_native.dart'
    if (dart.library.js_interop) 'guidance_dismissal_web.dart';

class GuidanceDismissalStore {
  const GuidanceDismissalStore({
    required this.readValue,
    required this.writeValue,
  });

  final Future<Object?> Function() readValue;
  final Future<void> Function(List<String>) writeValue;

  Future<Set<String>> read() async => switch (await readValue()) {
    final List<Object?> keys => keys.whereType<String>().toSet(),
    _ => {},
  };

  Future<void> write(Set<String> keys) => writeValue(keys.toList());
}

final guidanceDismissalStoreProvider = Provider<GuidanceDismissalStore>((ref) {
  final sync = ref.watch(syncClientProvider);
  if (sync != null) {
    const key = 'dismissed-guidance';
    return GuidanceDismissalStore(
      readValue: () => sync.readDraft(key),
      writeValue: (value) => sync.writeDraft(key, value),
    );
  }

  return localGuidanceDismissalStore(ref.watch(accountIdProvider));
});

class DismissedGuidance extends AsyncNotifier<Set<String>> {
  @override
  Future<Set<String>> build() async {
    final store = ref.watch(guidanceDismissalStoreProvider);
    try {
      return await store.read();
    } catch (_) {
      return {};
    }
  }

  Future<void> setDismissed(String key, bool dismissed) async {
    final keys = {...await future};
    dismissed ? keys.add(key) : keys.remove(key);
    state = AsyncData(keys);
    await ref.read(guidanceDismissalStoreProvider).write(keys);
  }
}

final dismissedGuidanceProvider =
    AsyncNotifierProvider<DismissedGuidance, Set<String>>(
      DismissedGuidance.new,
    );
