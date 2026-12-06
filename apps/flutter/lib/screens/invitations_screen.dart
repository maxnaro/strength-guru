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
        title: const Text('Revoke invitation?'),
        content: const Text(
          'Anyone who has not used this link can no longer join.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Revoke'),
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
                  const Text('Invitation link'),
                  SelectableText(link),
                  SGButton.soft(
                    label: 'Copy invitation link',
                    color: p.accent,
                    onTap: _busy ? null : _copy,
                  ),
                ],
                if (_error case final error?) ...[
                  Semantics(liveRegion: true, child: Text(error)),
                  TextButton(
                    onPressed: _busy ? null : _load,
                    child: const Text('Refresh invitations'),
                  ),
                ],
                if (_invitations.isEmpty && !_busy)
                  const ListTile(title: Text('No invitations yet.')),
                for (final invite in _invitations)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${invite['status']} · ${DateFormat.yMMMd().format(DateTime.parse(invite['expiresAt'] as String).toLocal())}',
                    ),
                    trailing: invite['status'] == 'active'
                        ? TextButton(
                            onPressed: _busy
                                ? null
                                : () => _revoke(invite['id'] as String),
                            child: const Text('Revoke invitation'),
                          )
                        : null,
                  ),
              ],
            ),
    );
  }
}
