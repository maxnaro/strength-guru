import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../platform/lifecycle.dart';

class AppVisibility extends Notifier<bool> {
  @override
  bool build() {
    final listener = AppLifecycleListener(onStateChange: (_) => _update());
    ref.onDispose(listener.dispose);
    ref.onDispose(watchOnlineOrVisible(_update));
    return _isVisible;
  }

  bool get _isVisible =>
      !appHidden() &&
      !const {
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      }.contains(WidgetsBinding.instance.lifecycleState);

  void _update() => state = _isVisible;
}

final appVisibleProvider = NotifierProvider<AppVisibility, bool>(
  AppVisibility.new,
);
