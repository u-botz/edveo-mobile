import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:edveo/core/api/api_client.dart';
import 'package:edveo/features/auth/data/auth_repository.dart';
import 'package:edveo/features/auth/data/models/me_model.dart';
import 'package:edveo/features/auth/presentation/delete_account_screen.dart';
import 'package:edveo/features/auth/presentation/me_providers.dart';
import 'package:edveo/features/student/courses/data/course_detail_data.dart' show studentDioProvider;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

MeModel _me(String role) => MeModel.fromJson({
  'id': 1,
  'email': 'someone@example.test',
  'role': role,
  'tenant': {'id': 2, 'name': 'Bright Academy', 'slug': 'bright', 'tenant_category': 'standalone_teacher'},
});

/// Records calls. Holds one deletion request; refuses workspace deletion as a wrong password.
Dio _fakeServer(List<RequestOptions> sent) {
  var pending = false;
  final dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (o, handler) {
        sent.add(o);
        if (o.path.endsWith('/self-deletion/initiate')) {
          handler.reject(
            DioException(
              requestOptions: o,
              response: Response(
                requestOptions: o,
                statusCode: 422,
                data: {'error': {'message': 'Invalid password.'}},
              ),
            ),
          );
          return;
        }
        if (o.method == 'POST') pending = true;
        if (o.method == 'DELETE') pending = false;
        handler.resolve(
          Response(requestOptions: o, statusCode: 200, data: jsonDecode(jsonEncode({'data': pending ? {'id': 1} : null}))),
        );
      },
    ),
  );
  return dio;
}

Future<List<RequestOptions>> _open(WidgetTester tester, String role) async {
  tester.view.physicalSize = const Size(360, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final sent = <RequestOptions>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        studentDioProvider.overrideWithValue(_fakeServer(sent)),
        currentMeProvider.overrideWith((ref) => _me(role)),
      ],
      child: const MaterialApp(home: DeleteAccountScreen()),
    ),
  );
  await tester.pumpAndSettle();
  return sent;
}

void main() {
  testWidgets('a learner sends a deletion request and can withdraw it', (tester) async {
    final sent = await _open(tester, 'student');

    await tester.tap(find.text('Request account deletion'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send request'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Withdraw request'));
    await tester.pumpAndSettle();

    expect(sent.where((r) => r.method != 'GET').map((r) => r.method), ['POST', 'DELETE']);
    expect(find.text('Request account deletion'), findsOneWidget);
  });

  testWidgets('an owner must confirm everything, and only the cancellable deletion is sent', (tester) async {
    final sent = await _open(tester, 'owner');
    final button = find.widgetWithText(FilledButton, 'Delete my workspace');
    expect(tester.widget<FilledButton>(button).onPressed, isNull);

    await tester.enterText(find.byType(TextField).first, 'bright');
    await tester.enterText(find.byType(TextField).last, 'wrong');
    await tester.pump();
    expect(tester.widget<FilledButton>(button).onPressed, isNull);

    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(sent.single.data, {
      'path': 'scheduled',
      'password': 'wrong',
      'tenant_slug_confirm': 'bright',
      'acknowledge_irreversible': true,
    });
    expect(find.text('Invalid password.'), findsOneWidget);
  });

  test('forgot password goes to the academy without the signed-in token', () async {
    final sent = <RequestOptions>[];
    final client = ApiClient(); // the real auth interceptor runs first
    client.dio.interceptors.add(_fakeServer(sent).interceptors.last);
    await AuthRepository(client).forgotPassword(email: 'a@example.test', tenantSlug: 'bright');

    expect(sent.single.path, '/api/tenant/auth/forgot-password');
    expect(sent.single.headers['X-Tenant-Slug'], 'bright');
    expect(sent.single.headers.containsKey('Authorization'), isFalse);
  });
}
