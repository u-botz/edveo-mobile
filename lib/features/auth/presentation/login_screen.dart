import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:edveo/features/auth/data/auth_repository.dart';
import 'package:edveo/features/auth/data/branding_repository.dart';
import 'package:edveo/features/auth/presentation/widgets/institution_avatar.dart';
import 'package:edveo/core/models/tenant_branding.dart';
import '../../../core/storage/token_storage.dart';
import '../../../core/widgets/workspace_widgets.dart';
import '../../onboarding/data/entry_role.dart';
import 'captcha_screen.dart';

/// `98765 43210`, `09876543210` and `+91 98765 43210` alike → the ten digits, or null.
String? indianMobile(String input) {
  var digits = input.replaceAll(RegExp(r'\D'), '');
  if (digits.length == 12 && digits.startsWith('91')) {
    digits = digits.substring(2);
  }
  if (digits.length == 11 && digits.startsWith('0')) {
    digits = digits.substring(1);
  }
  return RegExp(r'^[6-9]\d{9}$').hasMatch(digits) ? digits : null;
}

class LoginScreen extends ConsumerStatefulWidget {
  final String tenantSlug;
  const LoginScreen({
    super.key,
    required this.tenantSlug,
    this.entryRole = EntryRole.student,
  });
  final EntryRole entryRole;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  TenantBranding? _branding;
  bool _brandingLoading = true;

  final _numberController = TextEditingController();
  final _codeController = TextEditingController();
  String _phone = '';
  ({String id, int revision, int resendIn})? _challenge;
  int _resendIn = 0;
  Timer? _ticker;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadBranding();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _numberController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _loadBranding() async {
    try {
      await TokenStorage.saveTenantSlug(widget.tenantSlug);
      final branding = await ref
          .read(brandingRepositoryProvider)
          .fetchBranding(widget.tenantSlug);
      if (mounted) {
        setState(() {
          _branding = branding;
        });
      }
    } catch (_) {
      // Branding failure is non-fatal — login still works without it
    } finally {
      if (mounted) {
        setState(() {
          _brandingLoading = false;
        });
      }
    }
  }

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
    } on DioException catch (e) {
      final data = e.response?.data;
      final message = data is Map
          ? (data['error'] is Map ? data['error']['message'] : data['message'])
          : null;
      if (mounted) {
        setState(
          () => _error = message is String
              ? message
              : 'Something went wrong. Check your connection and try again.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Something went wrong. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send({bool resend = false}) => _run(() async {
    final phone = resend ? _phone : indianMobile(_numberController.text);
    if (phone == null) {
      setState(() => _error = 'Enter your 10-digit mobile number.');
      return;
    }
    String? captcha;
    final solve = ref.read(signInCaptchaSolverProvider);
    if (!resend && solve != null) {
      captcha = await solve(context);
      if (captcha == null || !mounted) return;
    }
    final challenge = await ref
        .read(authRepositoryProvider)
        .requestCode(
          phone: phone,
          tenantSlug: widget.tenantSlug,
          challengeId: resend ? _challenge?.id : null,
          captchaToken: captcha,
        );
    if (!mounted) return;
    setState(() {
      _phone = phone;
      _challenge = challenge;
      _resendIn = challenge.resendIn;
      if (!resend) _codeController.clear();
    });
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_resendIn <= 1) timer.cancel();
      setState(() => _resendIn--);
    });
  });

  Future<void> _verify() => _run(() async {
    final code = _codeController.text;
    if (code.length != 6) {
      setState(() => _error = 'Enter the 6-digit code.');
      return;
    }
    final signedIn = await ref
        .read(authRepositoryProvider)
        .verifyCode(
          phone: _phone,
          tenantSlug: widget.tenantSlug,
          challengeId: _challenge!.id,
          revision: _challenge!.revision,
          code: code,
        );
    if (!mounted) return;
    if (signedIn) {
      context.go('/role-router');
    } else {
      setState(
        () => _error =
            'This academy has no account for this number. Ask your academy.',
      );
    }
  });

  void _changeNumber() {
    _ticker?.cancel();
    setState(() {
      _challenge = null;
      _error = null;
      _resendIn = 0;
    });
  }

  Color get _accentColor {
    final hex = _branding?.primaryColor ?? '#2563EB';
    return _parseHex(hex);
  }

  static Color _parseHex(String hex) {
    final cleaned = hex.replaceFirst('#', '');
    final value = int.tryParse(
      cleaned.length == 6 ? 'FF$cleaned' : cleaned,
      radix: 16,
    );
    return value != null ? Color(value) : const Color(0xFF2563EB);
  }

  @override
  Widget build(BuildContext context) {
    if (_brandingLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.entryRole.signInTitle),
        leading: IconButton(
          tooltip: 'Change role',
          onPressed: _busy
              ? null
              : () => context.go(
                  Uri(
                    path: '/',
                    queryParameters: {'tenant': widget.tenantSlug},
                  ).toString(),
                ),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_branding != null) ...[
                      Align(
                        alignment: Alignment.centerLeft,
                        child: InstitutionAvatar(
                          institutionName: _branding!.name,
                          logoUrl: _branding!.logoUrl,
                          accentColor: _accentColor,
                          size: 64,
                          borderRadius: 18,
                        ),
                      ),
                      const SizedBox(height: 24),
                    ],
                    Text(
                      _branding?.name ?? 'Welcome back',
                      style: const TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.7,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      widget.entryRole == EntryRole.educator
                          ? 'Sign in to manage your courses and connect with your learners.'
                          : 'Your next lesson is waiting. Sign in to your academy to continue.',
                      style: TextStyle(
                        fontSize: 15,
                        color: Color(0xFF686978),
                        height: 1.6,
                      ),
                    ),
                    const SizedBox(height: 32),
                    if (_challenge == null) ...[
                      const Text('We’ll send a code to this number.'),
                      const SizedBox(height: 12),
                      TextField(
                        key: const Key('phone-number'),
                        controller: _numberController,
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
                      Text('Enter the 6-digit code sent to +91 $_phone.'),
                      const SizedBox(height: 12),
                      TextField(
                        key: const Key('phone-code'),
                        controller: _codeController,
                        keyboardType: TextInputType.number,
                        autofillHints: const [AutofillHints.oneTimeCode],
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(6),
                        ],
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _verify(),
                        decoration: workspaceInput('Code'),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 16),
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
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: _busy
                          ? null
                          : (_challenge == null ? _send : _verify),
                      child: _busy
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(_challenge == null ? 'Send code' : 'Sign in'),
                    ),
                    if (_challenge != null) ...[
                      const SizedBox(height: 8),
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
                        onPressed: _busy ? null : _changeNumber,
                        child: const Text('Change number'),
                      ),
                      // The server never says a number is unknown: do not leave them waiting.
                      const Text(
                        'No code? Your academy may not have this number, or may not '
                        'have code sign-in switched on. Ask your academy.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          color: Color(0xFF686978),
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => context.go(
                              '/academy?entry=${widget.entryRole.name}',
                            ),
                      child: const Text('Choose another academy'),
                    ),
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
