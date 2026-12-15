import 'package:flutter/material.dart';

import '../models/meso_import_data.dart';
import '../models/plan_revision_diff.dart';
import '../services/llm_service.dart';

class PlanRevisionDialog extends StatefulWidget {
  const PlanRevisionDialog({
    super.key,
    required this.original,
    required this.propose,
    required this.accept,
  });

  final MesoImportData original;
  final Future<MesoImportData> Function(MesoImportData, String) propose;
  final Future<void> Function(MesoImportData) accept;

  @override
  State<PlanRevisionDialog> createState() => _PlanRevisionDialogState();
}

class _PlanRevisionDialogState extends State<PlanRevisionDialog> {
  final _request = TextEditingController();
  final _requests = <String>[];
  MesoImportData? _proposal;
  List<PlanRevisionChange> _changes = [];
  bool _loading = false;
  bool _accepting = false;
  String? _error;

  bool get _busy => _loading || _accepting;

  @override
  void dispose() {
    _request.dispose();
    super.dispose();
  }

  Future<void> _propose() async {
    final request = _request.text.trim();
    if (request.isEmpty || _busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final proposal = await widget.propose(
        _proposal ?? widget.original,
        request,
      );
      if (!mounted) return;
      final changes = planRevisionDiff(widget.original, proposal);
      _request.clear();
      setState(() {
        _requests.add(request);
        _proposal = proposal;
        _changes = changes;
      });
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _accept() async {
    if (_busy || _changes.isEmpty) return;
    setState(() {
      _accepting = true;
      _error = null;
    });
    try {
      final proposal = _proposal!;
      await widget.accept(proposal);
      if (mounted) Navigator.of(context).pop(proposal);
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _accepting = false);
    }
  }

  String _message(Object error) =>
      error is LlmException ? error.message : error.toString();

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_accepting,
      child: AlertDialog(
        title: const Text('Revise with AI'),
        scrollable: true,
        content: SizedBox(
          width: 460,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final request in _requests)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('You · $request'),
                ),
              if (_proposal != null) ...[
                Text(
                  'Proposed changes',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (_changes.isEmpty) const Text('No changes to the plan.'),
                for (final change in _changes) ...[
                  const Divider(),
                  Text(
                    change.label,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  if (change.before case final before?)
                    Text('Before · $before'),
                  if (change.after case final after?) Text('After · $after'),
                  if (change.after == null) const Text('Removed'),
                ],
                const SizedBox(height: 16),
              ],
              TextField(
                controller: _request,
                enabled: !_busy,
                minLines: 2,
                maxLines: 4,
                maxLength: 2000,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: _proposal == null
                      ? 'Describe a change'
                      : 'Follow-up request',
                  hintText: 'Replace barbell squats with leg presses',
                  errorText: _error,
                  errorMaxLines: 5,
                ),
              ),
              if (_busy) const LinearProgressIndicator(),
              OutlinedButton(
                onPressed: _busy || _request.text.trim().isEmpty
                    ? null
                    : _propose,
                child: const Text('Preview changes'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _accepting ? null : () => Navigator.of(context).pop(),
            child: const Text('Discard'),
          ),
          FilledButton(
            onPressed: _busy || _changes.isEmpty ? null : _accept,
            child: const Text('Accept changes'),
          ),
        ],
      ),
    );
  }
}
