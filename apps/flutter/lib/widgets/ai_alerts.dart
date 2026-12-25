import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import '../screens/meso_import_screen.dart';
import '../services/ai_job_monitor.dart';
import '../services/api.dart';

typedef AiAlert = ({String message, String action, WidgetBuilder page});

final aiAlertsProvider = Provider<StreamController<AiAlert>>((ref) {
  final alerts = StreamController<AiAlert>.broadcast();
  ref.onDispose(alerts.close);
  return alerts;
});

class AiAlerts extends ConsumerStatefulWidget {
  const AiAlerts({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AiAlerts> createState() => _AiAlertsState();
}

class _AiAlertsState extends ConsumerState<AiAlerts> {
  static const _duration = Duration(seconds: 10);

  late final StreamSubscription<AiAlert> _alerts;
  late final AppLifecycleListener _lifecycle;
  AiJobMonitor? _monitor;

  @override
  void initState() {
    super.initState();
    _alerts = ref.read(aiAlertsProvider).stream.listen(_show);
    if (ref.read(syncClientProvider) case final drafts?) {
      _monitor = AiJobMonitor(
        ref.read(apiProvider),
        drafts,
        ref.read(llmServiceProvider),
        _finished,
      )..poll();
    }
    _lifecycle = AppLifecycleListener(onShow: () => _monitor?.poll());
  }

  @override
  void dispose() {
    _monitor?.close();
    _lifecycle.dispose();
    _alerts.cancel();
    super.dispose();
  }

  void _finished(AiJobOutcome job) => _show((
    message: job.failed ? job.kind.failed : job.kind.ready,
    action: job.failed ? 'View' : 'Review',
    page: (_) => MesoImportScreen(workflow: job.workflow),
  ));

  void _show(AiAlert alert) {
    if (!mounted) return;
    final navigator = Navigator.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(alert.message),
        duration: _duration,
        persist: false,
        showCloseIcon: true,
        action: SnackBarAction(
          label: alert.action,
          onPressed: () =>
              navigator.push(MaterialPageRoute<void>(builder: alert.page)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
