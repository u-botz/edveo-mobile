import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/widgets/edveo_brand.dart';
import '../../../core/widgets/workspace_widgets.dart';
import '../../auth/presentation/captcha_screen.dart';
import '../../auth/presentation/login_screen.dart' show indianMobile;
import '../../auth/presentation/me_providers.dart';
import '../data/educator_onboarding_repository.dart';

class EducatorOnboardingScreen extends ConsumerStatefulWidget {
  const EducatorOnboardingScreen({super.key});
  @override
  ConsumerState<EducatorOnboardingScreen> createState() =>
      _EducatorOnboardingScreenState();
}

class _EducatorOnboardingScreenState
    extends ConsumerState<EducatorOnboardingScreen> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _form = GlobalKey<FormState>();
  EducatorOnboardingStep? _step;
  ({String id, int revision, int resendIn})? _challenge;
  String _sentTo = '';
  int _resendIn = 0;
  Timer? _ticker;
  int _page = 0;
  bool _busy = false;
  String? _error;
  @override
  void dispose() {
    _ticker?.cancel();
    _phone.dispose();
    _code.dispose();
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  void _accept(EducatorOnboardingStep step) {
    if (step.status == 'authenticated') {
      ref.invalidate(currentMeProvider);
      context.go('/role-router');
      return;
    }
    setState(() {
      _step = step;
      _page = step.status == 'workspace_required' ? 3 : 1;
    });
  }

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
    } catch (error) {
      if (mounted) setState(() => _error = friendlyError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send({bool resend = false}) => _run(() async {
    final phone = resend ? _sentTo : indianMobile(_phone.text);
    if (phone == null) {
      setState(() => _error = 'Enter your 10-digit mobile number.');
      return;
    }
    String? captcha;
    final solve = ref.read(captchaSolverProvider);
    if (!resend && solve != null) {
      captcha = await solve(context);
      if (captcha == null || !mounted) return;
    }
    final challenge = await ref
        .read(educatorOnboardingRepositoryProvider)
        .requestCode(
          phone: phone,
          challengeId: resend ? _challenge?.id : null,
          captchaToken: captcha,
        );
    if (!mounted) return;
    setState(() {
      _sentTo = phone;
      _challenge = challenge;
      _resendIn = challenge.resendIn;
      if (!resend) _code.clear();
    });
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_resendIn <= 1) timer.cancel();
      setState(() => _resendIn--);
    });
  });

  Future<void> _verify() => _run(() async {
    if (_code.text.length != 6) {
      setState(() => _error = 'Enter the 6-digit code.');
      return;
    }
    final step = await ref
        .read(educatorOnboardingRepositoryProvider)
        .start(
          phone: _sentTo,
          challengeId: _challenge!.id,
          revision: _challenge!.revision,
          code: _code.text,
        );
    if (mounted) _accept(step);
  });

  void _startAgain() {
    _ticker?.cancel();
    setState(() {
      _step = null;
      _challenge = null;
      _resendIn = 0;
      _page = 0;
      _error = null;
    });
  }

  Future<void> _complete({String? persona, String? workspace}) async {
    if (_busy || _step == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await ref
          .read(educatorOnboardingRepositoryProvider)
          .complete(
            token: _step!.token,
            name: workspace == null ? _name.text.trim() : null,
            email: workspace == null ? _email.text.trim() : null,
            persona: persona,
            workspaceSlug: workspace,
          );
      if (mounted) _accept(result);
    } catch (error) {
      if (mounted) setState(() => _error = friendlyError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _next() {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _page = 2;
      _error = null;
    });
  }

  void _back() {
    if (_page == 2) {
      setState(() {
        _page = 1;
        _error = null;
      });
    } else {
      context.go('/');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy && _page != 2,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) _back();
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          backgroundColor: Colors.white,
          title: const Text('Educator'),
          leading: IconButton(
            tooltip: _page == 2 ? 'Back to your details' : 'Change role',
            onPressed: _busy ? null : _back,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
        ),
        body: _busy && _page >= 2
            ? const _WorkspaceSetupProgress()
            : SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 500),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Align(
                            alignment: Alignment.centerLeft,
                            child: EdveoBrand(height: 30),
                          ),
                          const SizedBox(height: 32),
                          Text(
                            switch (_page) {
                              1 => 'About\nyou.',
                              2 => 'Which sounds\nlike you?',
                              3 => 'Choose your\nworkspace.',
                              _ => 'Your knowledge.\nYour next chapter.',
                            },
                            style: const TextStyle(
                              fontSize: 34,
                              height: 1.15,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -1,
                              color: workspaceInk,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            switch (_page) {
                              1 =>
                                'Your name and email for your educator account.',
                              2 =>
                                'Choose a profile and we’ll set up your workspace.',
                              3 =>
                                'You already have educator accounts. Pick one to continue.',
                              _ =>
                                'Sign in or get started with your mobile number. Your own teaching space is just a few taps away.',
                            },
                            style: const TextStyle(
                              fontSize: 15,
                              height: 1.6,
                              color: Color(0xFF686978),
                            ),
                          ),
                          const SizedBox(height: 28),
                          if (_page == 0) ...[
                            if (_challenge == null) ...[
                              const Text('We’ll send a code to this number.'),
                              const SizedBox(height: 12),
                              TextField(
                                key: const ValueKey('educator-phone'),
                                controller: _phone,
                                keyboardType: TextInputType.phone,
                                autofillHints: const [
                                  AutofillHints.telephoneNumberNational,
                                ],
                                textInputAction: TextInputAction.done,
                                onSubmitted: (_) => _send(),
                                decoration: workspaceInput(
                                  'Mobile number',
                                ).copyWith(prefixText: '+91  '),
                              ),
                            ] else ...[
                              Text('Enter the 6-digit code sent to +91 $_sentTo.'),
                              const SizedBox(height: 12),
                              TextField(
                                key: const ValueKey('educator-code'),
                                controller: _code,
                                keyboardType: TextInputType.number,
                                autofillHints: const [
                                  AutofillHints.oneTimeCode,
                                ],
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                  LengthLimitingTextInputFormatter(6),
                                ],
                                onSubmitted: (_) => _verify(),
                                decoration: workspaceInput('Code'),
                              ),
                            ],
                            const SizedBox(height: 20),
                            FilledButton(
                              onPressed: _busy
                                  ? null
                                  : (_challenge == null ? _send : _verify),
                              child: Text(
                                _challenge == null ? 'Send code' : 'Continue',
                              ),
                            ),
                            if (_challenge != null) ...[
                              TextButton(
                                onPressed: _busy || _resendIn > 0
                                    ? null
                                    : () => _send(resend: true),
                                child: Text(
                                  _resendIn > 0
                                      ? 'Resend code in ${_resendIn}s'
                                      : 'Resend code',
                                ),
                              ),
                              TextButton(
                                onPressed: _busy ? null : _startAgain,
                                child: const Text('Change number'),
                              ),
                            ],
                            const SizedBox(height: 16),
                            const Text(
                              'New here? We’ll help you set up your account next.',
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.5,
                                color: Color(0xFF686978),
                              ),
                            ),
                          ],
                          if (_page == 1)
                            Form(
                              key: _form,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  TextFormField(
                                    key: const ValueKey('educator-name'),
                                    controller: _name,
                                    textCapitalization:
                                        TextCapitalization.words,
                                    autofillHints: const [AutofillHints.name],
                                    textInputAction: TextInputAction.next,
                                    decoration: workspaceInput('Your name'),
                                    validator: (v) => (v ?? '').trim().isEmpty
                                        ? 'Enter your name.'
                                        : null,
                                  ),
                                  const SizedBox(height: 16),
                                  TextFormField(
                                    key: const ValueKey('educator-email'),
                                    controller: _email,
                                    keyboardType: TextInputType.emailAddress,
                                    autofillHints: const [AutofillHints.email],
                                    autocorrect: false,
                                    textInputAction: TextInputAction.done,
                                    decoration: workspaceInput('Email address'),
                                    validator: (v) =>
                                        RegExp(
                                          r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
                                        ).hasMatch((v ?? '').trim())
                                        ? null
                                        : 'Enter a valid email address.',
                                    onFieldSubmitted: (_) => _next(),
                                  ),
                                  const SizedBox(height: 20),
                                  FilledButton.icon(
                                    onPressed: _busy ? null : _next,
                                    icon: const Icon(
                                      Icons.arrow_forward_rounded,
                                      size: 20,
                                    ),
                                    label: const Text('Next'),
                                  ),
                                ],
                              ),
                            ),
                          if (_page == 2) ...[
                            for (final p in _step!.rows('personas'))
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: _ProfileCard(
                                  title: p['label'] as String,
                                  description:
                                      p['description'] as String? ?? '',
                                  icon: switch (p['code']) {
                                    'youtuber' => Icons.smart_display_outlined,
                                    'coaching_centre' => Icons.groups_outlined,
                                    'school_teacher' => Icons.school_outlined,
                                    'solo_tutor' =>
                                      Icons.person_outline_rounded,
                                    _ => Icons.auto_stories_outlined,
                                  },
                                  onTap: _busy
                                      ? null
                                      : () => _complete(
                                          persona: p['code'] as String,
                                        ),
                                ),
                              ),
                          ],
                          if (_page == 3) ...[
                            for (final workspace in _step!.rows('workspaces'))
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: _ProfileCard(
                                  title: workspace['name'] as String,
                                  description: workspace['slug'] as String,
                                  icon: Icons.auto_stories_outlined,
                                  onTap: _busy
                                      ? null
                                      : () => _complete(
                                          workspace:
                                              workspace['slug'] as String,
                                        ),
                                ),
                              ),
                          ],
                          if (_busy && _page != 0) ...[
                            const SizedBox(height: 16),
                            const LinearProgressIndicator(),
                            const SizedBox(height: 12),
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                'Preparing your workspace…',
                                style: TextStyle(
                                  color: Color(0xFF686978),
                                  height: 1.5,
                                ),
                              ),
                            ),
                          ],
                          if (_error != null) ...[
                            const SizedBox(height: 20),
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                _error!,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                  height: 1.5,
                                ),
                              ),
                            ),
                          ],
                          if (_page != 0 && !_busy)
                            TextButton(
                              onPressed: _startAgain,
                              child: const Text('Use another number'),
                            ),
                          const SizedBox(height: 20),
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => context.go('/academy?entry=educator'),
                            child: const Text('Sign in to an existing academy'),
                          ),
                          const SizedBox(height: 16),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.title,
    required this.description,
    required this.icon,
    this.onTap,
  });
  final String title, description;
  final IconData icon;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    child: WorkspaceCard(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: workspaceBlue, size: 25),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      description,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF686978),
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: Color(0xFF686978),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _WorkspaceSetupProgress extends StatelessWidget {
  const _WorkspaceSetupProgress();
  @override
  Widget build(BuildContext context) => SafeArea(
    child: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 24),
            Semantics(
              liveRegion: true,
              child: const Text(
                'Preparing your workspace…',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: workspaceInk,
                ),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'We’re getting your teaching space ready.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                height: 1.6,
                color: Color(0xFF686978),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
