import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../services/api.dart';
import '../theme/sg_atoms.dart';
import '../theme/sg_list.dart';
import '../theme/tokens.dart';

class InvitationsScreen extends ConsumerStatefulWidget {
  const InvitationsScreen({super.key, this.onBack});

  final VoidCallback? onBack;

  @override
  ConsumerState<InvitationsScreen> createState() => _InvitationsScreenState();
}

class _InvitationsScreenState extends ConsumerState<InvitationsScreen> {
  List<Map<String, dynamic>> _invitations = [];
  String? _url;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (ref.read(accountOwnerProvider)) _load();
  }

  Future<void> _refresh() async {
    final response = await ref.read(apiProvider).json('GET', 'auth/invites');
    final invites = (response['invites'] as List).cast<Map<String, dynamic>>();
    if (mounted) setState(() => _invitations = invites);
  }

  Future<void> _load() => _run(_refresh);

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _create() => _run(() async {
    final api = ref.read(apiProvider);
    final result = await api.json('POST', 'auth/invites', body: {});
    if (!mounted) return;
    final url = result['url'] as String;
    setState(() => _url = url);
    await _refresh();
  });

  Future<void> _copy() async {
    final url = _url;
    if (url == null) return;
    try {
      await Clipboard.setData(ClipboardData(text: url));
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Invitation link copied')));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not copy the invitation link.');
      }
    }
  }

  Future<void> _revoke(String id) async {
    final ok = await showSGConfirmation(
      context,
      title: 'Revoke invitation?',
      message: 'Anyone who has not used this link can no longer join.',
      confirmLabel: 'Revoke',
    );
    if (ok != true || !mounted) return;
    await _run(() async {
      await ref.read(apiProvider).json('DELETE', 'auth/invites/$id', body: {});
      if (!mounted) return;
      setState(() => _url = null);
      await _refresh();
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Scaffold(
      appBar: sgAppBar(context, 'Invitations', onBack: widget.onBack),
      body: !ref.watch(accountOwnerProvider)
          ? const SGListMessage('Only the account owner can invite people.')
          : SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              child: Column(
                spacing: 12,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SGButton.solid(
                    label: 'Create invitation',
                    color: p.accent,
                    onTap: _busy ? null : _create,
                    fullWidth: true,
                  ),
                  if (_url case final link?)
                    SGPanel(
                      child: Column(
                        spacing: 12,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Invitation link',
                            style: SGText.display(16, color: p.text),
                          ),
                          SelectableText(
                            link,
                            style: SGText.body(14, color: p.text),
                          ),
                          SGButton.soft(
                            label: 'Copy invitation link',
                            color: p.accent,
                            onTap: _busy ? null : _copy,
                          ),
                        ],
                      ),
                    ),
                  if (_busy) LinearProgressIndicator(color: p.accent),
                  if (_error == null && !_busy) _summary(p),
                  if (_error case final error?) ...[
                    SGListMessage(error, error: true),
                    SGButton.ghost(
                      label: 'Refresh invitations',
                      color: p.accent,
                      onTap: _busy ? null : _load,
                    ),
                  ] else if (_invitations.isEmpty && !_busy)
                    const SGListMessage('No invitations yet.'),
                  for (final invite in _invitations) _invitation(invite),
                ],
              ),
            ),
    );
  }

  Widget _summary(SGPalette palette) {
    final active = _invitations
        .where((invite) => invite['status'] == 'active')
        .length;
    final accepted = _invitations
        .where((invite) => invite['status'] == 'used')
        .length;
    return Row(
      spacing: 12,
      children: [
        Expanded(
          child: SGStat(
            label: 'ACTIVE',
            value: '$active',
            accentBar: palette.accent,
          ),
        ),
        Expanded(
          child: SGStat(
            label: 'ACCEPTED',
            value: '$accepted',
            accentBar: palette.success,
          ),
        ),
      ],
    );
  }

  Widget _invitation(Map<String, dynamic> invite) {
    final expires = DateTime.parse(invite['expiresAt'] as String).toLocal();
    final status = invite['status'] as String? ?? 'unknown';
    final detail = switch (status) {
      'active' => 'Expires ${DateFormat.yMMMd().format(expires)}',
      'used' => 'Accepted',
      'revoked' => 'Revoked',
      _ => 'Expired ${DateFormat.yMMMd().format(expires)}',
    };
    return SGListItem(
      title: 'Invitation',
      subtitle: detail,
      trailing: invite['status'] == 'active'
          ? SGButton.ghost(
              label: 'Revoke invitation',
              color: pal(context).warn,
              onTap: _busy ? null : () => _revoke(invite['id'] as String),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 13),
            )
          : null,
    );
  }
}
