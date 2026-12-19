import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

// Android refuses screenshots and recording while any guard is on screen (FLAG_SECURE,
// MainActivity.kt). iOS cannot refuse: it covers the screen while one is running and reports it
// here so players pause (AppDelegate.swift). iOS screenshots cannot be stopped.
const _channel = MethodChannel('edveo/screen');
int _guards = 0;

/// True while iOS says a protected screen is being recorded or mirrored.
final screenCaptured = ValueNotifier<bool>(false);

Future<void> _secure(bool on) async {
  _channel.setMethodCallHandler((call) async {
    if (call.method == 'captured') screenCaptured.value = call.arguments == true;
  });
  try {
    await _channel.invokeMethod<void>('secure', on);
  } on MissingPluginException {
    // No native side (desktop, tests).
  }
}

/// Protects the screen while [child] is shown.
class ScreenGuard extends StatefulWidget {
  const ScreenGuard({super.key, required this.child, this.enabled = true});

  final Widget child;
  final bool enabled;

  @override
  State<ScreenGuard> createState() => _ScreenGuardState();
}

class _ScreenGuardState extends State<ScreenGuard> {
  late final bool _on = widget.enabled;

  @override
  void initState() {
    super.initState();
    if (_on && _guards++ == 0) _secure(true);
  }

  @override
  void dispose() {
    if (_on && --_guards == 0) _secure(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
