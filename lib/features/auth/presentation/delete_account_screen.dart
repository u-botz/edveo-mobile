import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/widgets/workspace_widgets.dart';
import '../../student/courses/data/course_detail_data.dart' show J, studentDioProvider;
import '../../student/exams/data/exam_backup.dart';
import '../data/auth_repository.dart';
import 'forgot_password_dialog.dart';
import 'me_providers.dart';

const _requestPath = '/api/tenant/me/deletion-request';
const _red = Color(0xFFDC2626);
const _text = TextStyle(height: 1.5, color: workspaceInk);

/// Whether the signed-in person has an open deletion request.
final _pendingDeletionProvider = FutureProvider.autoDispose<bool>((ref) async {
  final res = await ref.read(studentDioProvider).get<Object?>(_requestPath);
  return J.map(res.data)['data'] != null;
});

/// "Delete account", which the app stores require. A learner or team member asks the academy to
/// delete them; the owner's account is the academy itself, so the owner closes the workspace.
class DeleteAccountScreen extends ConsumerStatefulWidget {
  const DeleteAccountScreen({super.key});

  @override
  ConsumerState<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen> {
  final _password = TextEditingController();
  final _slug = TextEditingController();
  final _code = TextEditingController();
  // Set once an SMS code is asked for; the code then replaces the password.
  Map<String, dynamic>? _sms;
  bool _understood = false;
  bool _busy = false;

  @override
  void dispose() {
    _password.dispose();
    _slug.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() call) async {
    setState(() => _busy = true);
    try {
      await call();
    } catch (e) {
      if (mounted) showWorkspaceError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _request(String academy) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Delete your account?'),
        content: Text('$academy will be asked to delete your account and personal details.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _red),
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Send request'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(() async {
      await ref.read(studentDioProvider).post<Object?>(_requestPath);
      ref.invalidate(_pendingDeletionProvider);
    });
  }

  Future<void> _withdraw() => _run(() async {
    await ref.read(studentDioProvider).delete<Object?>(_requestPath);
    ref.invalidate(_pendingDeletionProvider);
  });

  Future<void> _sendCode() => _run(() async {
    final res = await ref.read(studentDioProvider).post<Object?>('/api/tenant/self-deletion/code');
    if (mounted) setState(() => _sms = J.map(J.map(res.data)['data']));
  });

  // Only the delayed path: it can still be cancelled. Deleting at once stays on the website.
  Future<void> _closeWorkspace() => _run(() async {
    await ref.read(studentDioProvider).post<Object?>(
      '/api/tenant/self-deletion/initiate',
      data: {
        'path': 'scheduled',
        if (_sms == null) 'password': _password.text else ...{
          'challenge_id': _sms!['challenge_id'],
          'revision': _sms!['revision'],
          'code': _code.text,
        },
        'tenant_slug_confirm': _slug.text.trim(),
        'acknowledge_irreversible': true,
      },
    );
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (d) => AlertDialog(
        title: const Text('Deletion scheduled'),
        content: const Text('We have emailed you the deletion date and a link to cancel it.'),
        actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Text('Log out'))],
      ),
    );
    if (!mounted) return;
    final router = GoRouter.of(context);
    await ref.read(authRepositoryProvider).mobileLogout();
    ref.read(currentMeProvider.notifier).state = null;
    await ref.read(examBackupProvider).clearAll();
    router.go('/');
  });

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(currentMeProvider);
    return Scaffold(
      backgroundColor: workspaceBackground,
      appBar: AppBar(title: const Text('Delete account')),
      body: me == null
          ? const SizedBox.shrink()
          : me.role == 'owner'
          ? _owner(me.tenant.slug, me.email)
          : WorkspaceState<bool>(
              value: ref.watch(_pendingDeletionProvider),
              onRetry: () => ref.invalidate(_pendingDeletionProvider),
              builder: (pending) => _member(pending, me.tenant.name),
            ),
    );
  }

  Widget _member(bool pending, String academy) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      Text(
        pending
            ? 'Your request has been sent to $academy. You can withdraw it until they delete your account.'
            : '$academy reviews your request and deletes your account. After that you cannot sign in, and '
                  'your name, email, phone number and photo are removed. Records the law requires, such as '
                  'fee receipts, may be kept.',
        style: _text,
      ),
      const SizedBox(height: 24),
      pending
          ? OutlinedButton(onPressed: _busy ? null : _withdraw, child: const Text('Withdraw request'))
          : FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _red),
              onPressed: _busy ? null : () => _request(academy),
              child: const Text('Request account deletion'),
            ),
    ],
  );

  Widget _owner(String slug, String email) {
    final proven = _sms == null ? _password.text.isNotEmpty : _code.text.length == 6;
    final ready = _understood && proven && _slug.text.trim().toLowerCase() == slug.toLowerCase();
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'You own this academy, so deleting your account deletes the whole workspace: courses, learners, '
          'tests and records. It happens after a 7-day waiting period. Until then you can cancel it with '
          'the link we email you.',
          style: _text,
        ),
        const SizedBox(height: 20),
        TextField(
          controller: _slug,
          autocorrect: false,
          decoration: workspaceInput('Academy code', helper: 'Type $slug to confirm'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 16),
        if (_sms == null)
          TextField(
            controller: _password,
            obscureText: true,
            decoration: workspaceInput('Your password'),
            onChanged: (_) => setState(() {}),
          )
        else
          TextField(
            controller: _code,
            keyboardType: TextInputType.number,
            maxLength: 6,
            decoration: workspaceInput('6-digit code', helper: 'Sent by SMS to your number'),
            onChanged: (_) => setState(() {}),
          ),
        if (_sms == null)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _busy ? null : _sendCode,
              child: const Text('No password? Get an SMS code'),
            ),
          ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () => showForgotPassword(context, tenantSlug: slug, email: email),
            child: const Text('Set a password by email'),
          ),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _understood,
          onChanged: (v) => setState(() => _understood = v ?? false),
          title: const Text('I understand this cannot be undone after the waiting period.'),
        ),
        const SizedBox(height: 16),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: _red),
          onPressed: ready && !_busy ? _closeWorkspace : null,
          child: Text(_busy ? 'Please wait…' : 'Delete my workspace'),
        ),
      ],
    );
  }
}
