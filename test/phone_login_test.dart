import 'package:dio/dio.dart';
import 'package:edveo/core/api/api_client.dart';
import 'package:edveo/features/auth/data/auth_repository.dart';
import 'package:edveo/features/auth/data/branding_repository.dart';
import 'package:edveo/features/auth/presentation/captcha_screen.dart';
import 'package:edveo/features/auth/presentation/login_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _NoBranding implements BrandingRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('only Indian mobile numbers are sent', () {
    expect(indianMobile('+91 98765 43210'), '9876543210');
    expect(indianMobile('09876543210'), '9876543210');
    expect(indianMobile('12345 67890'), isNull);
    expect(indianMobile('98765'), isNull);
  });

  testWidgets('number, then code; a refused code shows the server message', (tester) async {
    const storage = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(storage, (_) async => null);
    final client = ApiClient();
    client.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (o, handler) {
          if (o.path.endsWith('request')) {
            handler.resolve(
              Response(
                requestOptions: o,
                statusCode: 200,
                data: <String, dynamic>{
                  'data': {'challenge_id': 'c1', 'revision': 1, 'retry_after_seconds': 2},
                },
              ),
            );
          } else {
            handler.reject(
              DioException(
                requestOptions: o,
                response: Response(requestOptions: o, statusCode: 422, data: {'message': 'The code is incorrect.'}),
              ),
            );
          }
        },
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(AuthRepository(client)),
          brandingRepositoryProvider.overrideWithValue(_NoBranding()),
          // A build with the sign-up check must not ask for it at sign-in.
          captchaSolverProvider.overrideWithValue((_) async => fail('check shown at sign-in')),
        ],
        child: const MaterialApp(home: LoginScreen(tenantSlug: 'bright')),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('phone-number')), '98765 43210');
    await tester.tap(find.text('Send code'));
    // Dio schedules on timers, which a bare pump() does not advance.
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Resend code in 2s'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Resend code'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('phone-code')), '000000');
    await tester.tap(find.text('Sign in'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('The code is incorrect.'), findsOneWidget);
  });

  test('code is asked for and checked at the chosen academy, signed out', () async {
    final sent = <RequestOptions>[];
    final client = ApiClient(); // the real auth interceptor runs first
    client.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (o, handler) {
          sent.add(o);
          handler.resolve(
            Response(
              requestOptions: o,
              statusCode: 200,
              data: <String, dynamic>{
                'data': o.path.endsWith('request')
                    ? {'challenge_id': 'c1', 'revision': 1, 'retry_after_seconds': 45}
                    : {'name_required': true},
              },
            ),
          );
        },
      ),
    );
    final repository = AuthRepository(client);

    final challenge = await repository.requestCode(phone: '9876543210', tenantSlug: 'bright');
    final signedIn = await repository.verifyCode(
      phone: '9876543210',
      tenantSlug: 'bright',
      challengeId: challenge.id,
      revision: challenge.revision,
      code: '123456',
    );

    expect(challenge.resendIn, 45);
    expect(signedIn, isFalse); // a new number gets no session
    expect(sent.map((o) => o.path), ['/api/tenant/auth/login-otp/request', '/api/tenant/auth/login-otp/verify']);
    expect(sent.first.data, {'phone': '9876543210'});
    expect(sent.every((o) => o.headers['X-Tenant-Slug'] == 'bright'), isTrue);
    expect(sent.any((o) => o.headers.containsKey('Authorization')), isFalse);
  });
}
