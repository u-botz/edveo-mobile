import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/workspace_widgets.dart';
import '../data/auth_repository.dart';

/// Asks for the email and sends the reset link. The new password is set on the web page the
/// email opens; also how a Google-only account gets its first password.
Future<void> showForgotPassword(BuildContext context, {required String tenantSlug, String email = ''}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _ForgotPasswordDialog(tenantSlug: tenantSlug, email: email),
    );

class _ForgotPasswordDialog extends ConsumerStatefulWidget {
  const _ForgotPasswordDialog({required this.tenantSlug, required this.email});

  final String tenantSlug;
  final String email;

  @override
  ConsumerState<_ForgotPasswordDialog> createState() => _ForgotPasswordDialogState();
}

class _ForgotPasswordDialogState extends ConsumerState<_ForgotPasswordDialog> {
  late final _email = TextEditingController(text: widget.email);
  bool _busy = false;
  bool _sent = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final email = _email.text.trim();
    if (!email.contains('@')) {
      setState(() => _error = 'Enter your email address.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authRepositoryProvider).forgotPassword(email: email, tenantSlug: widget.tenantSlug);
      if (mounted) setState(() => _sent = true);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(_sent ? 'Check your email' : 'Reset password'),
    content: _sent
        ? const Text(
            'If an account exists for this email, we have sent a reset link. It works for 15 minutes.',
          )
        : TextField(
            controller: _email,
            autofocus: widget.email.isEmpty,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            onSubmitted: (_) => _busy ? null : _send(),
            decoration: workspaceInput('Email address').copyWith(errorText: _error, errorMaxLines: 3),
          ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: Text(_sent ? 'Done' : 'Cancel')),
      if (!_sent) FilledButton(onPressed: _busy ? null : _send, child: Text(_busy ? 'Sending…' : 'Send link')),
    ],
  );
}
