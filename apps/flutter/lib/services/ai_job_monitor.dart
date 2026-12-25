import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:strength_guru_core/sync/client.dart';
import 'package:strength_guru_core/sync/protocol.dart';

import 'browser_sync.dart';
import 'llm_service.dart';

typedef AiJobOutcome = ({String workflow, AiJobKind kind, bool failed});

class AiJobMonitor {
  AiJobMonitor(this._api, this._drafts, this._llm, this._onFinished) {
    _llm.onTracked = _schedule;
  }

  static const interval = Duration(seconds: 5);

  final ApiClient _api;
  final BrowserSync _drafts;
  final LlmService _llm;
  final void Function(AiJobOutcome) _onFinished;
  Timer? _timer;
  bool _polling = false;
  bool _closed = false;

  bool get _hidden => const {
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  }.contains(WidgetsBinding.instance.lifecycleState);

  void _schedule() {
    if (_closed) return;
    _timer ??= Timer(interval, () {
      _timer = null;
      poll();
    });
  }

  Future<void> poll() async {
    if (_polling || _closed || _hidden) return;
    _polling = true;
    var waiting = false;
    try {
      for (final row in await _drafts.listDrafts('track:')) {
        final track = row['value'] as Map<String, dynamic>;
        if (track['notify'] != true) continue;
        waiting = true;
        final id = (row['key'] as String).substring('track:'.length);
        await _check(id, AiJobKind.named(track['kind'])!);
      }
    } catch (_) {
    } finally {
      _polling = false;
      if (waiting) _schedule();
    }
  }

  Future<void> _check(String id, AiJobKind kind) async {
    if (_llm.isWatched(id)) return;
    final state = await _stateOf(id);
    if (state == null || _closed || _hidden || _llm.isWatched(id)) return;
    if (!await _llm.silence(id) || state == 'cancelled') return;
    _onFinished((workflow: id, kind: kind, failed: state == 'failed'));
  }

  Future<String?> _stateOf(String id) async {
    try {
      final job = await _api.json('GET', 'jobs/${await _drafts.submitJob(id)}');
      final state = job['state'] as String;
      if (state == 'complete' && _llm.isFromAnotherDataset(job)) {
        return 'failed';
      }
      return const {'complete', 'failed', 'cancelled'}.contains(state)
          ? state
          : null;
    } on ProtocolException catch (error) {
      return LlmService.isFinalJobError(error) ? 'failed' : null;
    } catch (_) {
      return null;
    }
  }

  void close() {
    _closed = true;
    _timer?.cancel();
    _llm.onTracked = null;
  }
}
