import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Pair of the server's captcha secret. Empty = no check step, as when the server has none.
const _siteKey = String.fromEnvironment('EDVEO_HCAPTCHA_SITE_KEY');

/// The page the check loads as, so the site key accepts the app.
const _hostUrl = String.fromEnvironment(
  'EDVEO_HCAPTCHA_HOST_URL',
  defaultValue: 'https://edveo.live/',
);

/// The human check before educator sign-up's first SMS, or null when the build has no key.
final captchaSolverProvider = Provider<Future<String?> Function(BuildContext)?>(
  (ref) => _siteKey.isEmpty ? null : _solve,
);

/// The same check before academy sign-in. Off unless the server has the shared captcha secret:
/// without it the server ignores the answer.
final signInCaptchaSolverProvider =
    Provider<Future<String?> Function(BuildContext)?>(
      (ref) => const bool.fromEnvironment('EDVEO_HCAPTCHA_SIGN_IN')
          ? ref.watch(captchaSolverProvider)
          : null,
    );

/// Returns the hCaptcha token, or null if the person goes back.
Future<String?> _solve(BuildContext context) =>
    Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => const _CaptchaScreen(),
        fullscreenDialog: true,
      ),
    );

class _CaptchaScreen extends StatefulWidget {
  const _CaptchaScreen();

  @override
  State<_CaptchaScreen> createState() => _CaptchaScreenState();
}

class _CaptchaScreenState extends State<_CaptchaScreen> {
  bool _answered = false;

  String get _html =>
      '''
<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
<script src="https://js.hcaptcha.com/1/api.js" async defer></script>
<style>body{margin:0;display:flex;align-items:center;justify-content:center;min-height:100vh}</style>
</head><body>
<div class="h-captcha" data-sitekey=${jsonEncode(_siteKey)} data-callback="done"></div>
<script>function done(token){window.flutter_inappwebview.callHandler('captcha', token);}</script>
</body></html>''';

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Quick check')),
    body: InAppWebView(
      initialData: InAppWebViewInitialData(
        data: _html,
        baseUrl: WebUri(_hostUrl),
      ),
      onWebViewCreated: (web) => web.addJavaScriptHandler(
        handlerName: 'captcha',
        callback: (args) {
          final token = args.isEmpty ? '' : '${args.first}';
          if (_answered || token.isEmpty || !mounted) return;
          _answered = true;
          Navigator.of(context).pop(token);
        },
      ),
    ),
  );
}
