import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../services/api.dart';
import '../theme/sg_atoms.dart';
import '../theme/tokens.dart';

class InvitationsScreen extends ConsumerStatefulWidget {
  const InvitationsScreen({super.key});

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

  Future<List<Map<String, dynamic>>> _fetchInvitations() async {
    final response = await ref.read(apiProvider).json('GET', 'auth/invites');
    return (response['invites'] as List).cast<Map<String, dynamic>>();
  }

  Future<void> _load() => _run(() async {
    final list = await _fetchInvitations();
    if (mounted) setState(() => _invitations = list);
  });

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
    final list = await _fetchInvitations();
    if (!mounted) return;
    setState(() => _invitations = list);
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
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: pal(context).surface,
        title: Text(
          'Revoke invitation?',
          style: SGText.display(20, color: pal(context).text),
        ),
        content: Text(
          'Anyone who has not used this link can no longer join.',
          style: SGText.body(14, color: pal(context).textDim),
        ),
        actions: [
          SGButton.ghost(
            label: 'Cancel',
            color: pal(context).textDim,
            onTap: () => Navigator.pop(context, false),
          ),
          SGButton.solid(
            label: 'Revoke',
            color: pal(context).warn,
            onTap: () => Navigator.pop(context, true),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(() async {
      await ref.read(apiProvider).json('DELETE', 'auth/invites/$id', body: {});
      if (!mounted) return;
      setState(() => _url = null);
      final list = await _fetchInvitations();
      if (mounted) setState(() => _invitations = list);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    final owner = ref.watch(accountOwnerProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text('Invitations', style: SGText.display(20, color: p.text)),
      ),
      body: !owner
          ? const Center(
              child: Text('Only the account owner can invite people.'),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 90),
              children: [
                SGButton.solid(
                  label: 'Create invitation',
                  onTap: _busy ? null : _create,
                  fullWidth: true,
                ),
                if (_url case final link?) ...[
                  Text(
                    'Invitation link',
                    style: SGText.display(16, color: p.text),
                  ),
                  SelectableText(link, style: SGText.body(14, color: p.text)),
                  SGButton.soft(
                    label: 'Copy invitation link',
                    color: p.accent,
                    onTap: _busy ? null : _copy,
                  ),
                ],
                if (_error case final error?) ...[
                  Semantics(
                    liveRegion: true,
                    child: Text(error, style: SGText.body(14, color: p.warn)),
                  ),
                  SGButton.ghost(
                    label: 'Refresh invitations',
                    color: p.accent,
                    onTap: _busy ? null : _load,
                  ),
                ],
                if (_invitations.isEmpty && !_busy)
                  ListTile(
                    title: Text(
                      'No invitations yet.',
                      style: SGText.body(14, color: p.textDim),
                    ),
                  ),
                for (final invite in _invitations)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${invite['status']} · ${DateFormat.yMMMd().format(DateTime.parse(invite['expiresAt'] as String).toLocal())}',
                      style: SGText.body(14, color: p.text),
                    ),
                    trailing: invite['status'] == 'active'
                        ? Semantics(
                            container: true,
                            button: true,
                            enabled: !_busy,
                            child: SGButton.ghost(
                              label: 'Revoke invitation',
                              color: p.warn,
                              onTap: _busy
                                  ? null
                                  : () => _revoke(invite['id'] as String),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 13,
                              ),
                            ),
                          )
                        : null,
                  ),
              ],
            ),
    );
  }
}
