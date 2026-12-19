import 'dart:async';
import 'dart:io' show Platform;

import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

/// Phone notifications through Firebase Cloud Messaging, ported from edufill-app's push.dart. The
/// server pushes a copy of every in-app notification to each phone registered for the user
/// (`POST /api/tenant/push-devices`); this registers the phone after sign-in and removes it on
/// sign-out. Tapping one opens the Notifications list (pushes carry no screen to open yet).
///
/// Firebase starts only when the build carries its config (android/app/google-services.json from
/// the same Firebase project the server sends through). Without it [enabled] stays false and the
/// app runs exactly as before.
class Push {
  Push._();

  /// Set once in main() when Firebase started.
  static bool enabled = false;

  /// The token this phone registered, kept to remove it again on sign-out.
  static String? _token;
  static StreamSubscription<String>? _refresh;

  /// A push tapped while the app was closed, opened once the user is signed in and home.
  static RemoteMessage? _pendingTap;

  /// Opens a tapped push (set by the app; needs a navigator).
  static void Function(RemoteMessage message)? onTap;

  static Future<void> start() async {
    if (kIsWeb) return;
    try {
      await Firebase.initializeApp();
      enabled = true;
    } on Object {
      return; // no google-services.json in this build: push stays off
    }
    // Tapped in the shade while the app was in the background.
    FirebaseMessaging.onMessageOpenedApp.listen((m) => onTap?.call(m));
    // Launched from closed by a tap: wait until sign-in has put the user on a home screen.
    _pendingTap = await FirebaseMessaging.instance.getInitialMessage();
  }

  /// Called once the signed-in user's home screen is showing.
  static void openPendingTap() {
    final m = _pendingTap;
    _pendingTap = null;
    if (m != null) onTap?.call(m);
  }

  /// After sign-in: ask to show notifications (Android 13+, iPhone), then register the phone.
  /// A refusal or no network just leaves push off; the Notifications list still has everything.
  static Future<void> register(Dio dio) async {
    if (!enabled) return;
    try {
      final messaging = FirebaseMessaging.instance;
      final asked = await messaging.requestPermission();
      if (asked.authorizationStatus == AuthorizationStatus.denied) return;
      // shortcut: the classic registration token, which the server's FCM v1 send ('token' target)
      // needs; as in edufill-app. Move both sides together if the server ever switches.
      // ignore: deprecated_member_use
      final token = await messaging.getToken();
      if (token != null) await _send(dio, token);
      // FCM rotates tokens now and then; the server must always hold the current one.
      // ignore: deprecated_member_use
      _refresh ??= messaging.onTokenRefresh.listen((t) => unawaited(_send(dio, t).catchError((_) {})));
    } on Object {
      // Push is a convenience: the in-app list still delivers.
    }
  }

  static Future<void> _send(Dio dio, String token) async {
    _token = token;
    await dio.post<Object?>('/api/tenant/push-devices',
        data: {'token': token, 'platform': Platform.isIOS ? 'ios' : 'android'});
  }

  /// Before sign-out, while still signed in: this phone stops receiving the user's pushes. The
  /// server also drops it on a password reset or forced sign-out, so a failure here is not a leak.
  static Future<void> unregister(Dio dio) async {
    final token = _token;
    await _refresh?.cancel();
    _refresh = null;
    _pendingTap = null;
    if (!enabled || token == null) return;
    _token = null;
    try {
      await dio.post<Object?>('/api/tenant/push-devices/revoke', data: {'token': token});
    } on Object {
      // Offline: the server retires it on the next security event or prune.
    }
  }
}
