import 'package:flutter/material.dart';
import 'package:strength_guru/widgets/system_text_field.dart';

import '../models/meso_import_data.dart';
import '../models/plan_revision_diff.dart';
import '../services/llm_service.dart';
import '../theme/sg_atoms.dart';
import '../theme/tokens.dart';

class PlanRevisionDialog extends StatefulWidget {
  const PlanRevisionDialog({
    super.key,
    required this.original,
    required this.propose,
    required this.accept,
    this.saved,
    this.pending,
    this.onBackground,
  });

  final MesoImportData original;
  final Future<MesoImportData> Function(MesoImportData, String) propose;
  final Future<void> Function(MesoImportData) accept;
  final SavedRevision? saved;
  final Future<MesoImportData>? pending;
  final VoidCallback? onBackground;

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
  void initState() {
    super.initState();
    if (widget.saved case final saved?) {
      _requests.addAll(saved.requests);
      _request.text = saved.request;
      if (saved.proposal case final proposal?) _show(proposal);
    }
    if (widget.pending case final pending?) _receive(pending);
  }

  void _show(MesoImportData proposal) {
    _proposal = proposal;
    _changes = planRevisionDiff(widget.original, proposal);
  }

  @override
  void dispose() {
    _request.dispose();
    super.dispose();
  }

  Future<void> _propose() async {
    final request = _request.text.trim();
    if (request.isEmpty || _busy) return;
    FocusScope.of(context).unfocus();
    await _receive(widget.propose(_proposal ?? widget.original, request));
  }

  Future<void> _receive(Future<MesoImportData> pending) async {
    final request = _request.text.trim();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final proposal = await pending;
      if (!mounted) return;
      _request.clear();
      setState(() {
        _requests.add(request);
        _show(proposal);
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
    final p = pal(context);
    final detailStyle = SGText.body(14, color: p.textDim);
    return PopScope(
      canPop: !_accepting && (!_loading || widget.onBackground == null),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _loading) widget.onBackground?.call();
      },
      child: AlertDialog(
        backgroundColor: p.surface,
        title: Text('Revise with AI', style: SGText.display(20, color: p.text)),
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
                  child: Text('You · $request', style: detailStyle),
                ),
              if (_proposal != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: p.accent.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(SGRadius.card),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.edit_note_rounded, color: p.accent, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Proposed changes',
                          style: SGText.display(15, color: p.text),
                        ),
                      ),
                      Text(
                        '${_changes.length}',
                        style: SGText.mono(11, color: p.accent),
                      ),
                    ],
                  ),
                ),
                if (_changes.isEmpty)
                  Text('No changes to the plan.', style: detailStyle),
                for (final change in _changes) ...[
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: p.inputBg,
                      borderRadius: BorderRadius.circular(SGRadius.card),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          change.label,
                          style: SGText.body(
                            13,
                            weight: FontWeight.w700,
                            color: p.text,
                          ),
                        ),
                        if (change.before case final before?) ...[
                          const SizedBox(height: 6),
                          Text('Before  $before', style: detailStyle),
                        ],
                        Text(
                          'After   ${change.after ?? 'Removed'}',
                          style: SGText.body(
                            14,
                            color: change.after == null ? p.textDim : p.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
              ],
              SystemTextField(
                controller: _request,
                style: SGText.body(14, color: p.text),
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
              if (_busy) LinearProgressIndicator(color: p.accent),
              const SizedBox(height: 8),
              if (_loading && widget.onBackground != null) ...[
                Text(
                  "You can leave. We'll tell you when it's ready.",
                  style: detailStyle,
                ),
                const SizedBox(height: 8),
                SGButton.soft(
                  label: 'Continue in background',
                  onTap: widget.onBackground,
                ),
              ] else
                SGButton.soft(
                  label: 'Preview changes',
                  onTap: _busy || _request.text.trim().isEmpty
                      ? null
                      : _propose,
                ),
            ],
          ),
        ),
        actions: [
          SGButton.ghost(
            label: 'Discard',
            color: p.textDim,
            onTap: _accepting ? null : () => Navigator.of(context).pop(),
          ),
          SGButton.solid(
            label: 'Accept changes',
            onTap: _busy || _changes.isEmpty ? null : _accept,
          ),
        ],
      ),
    );
  }
}
