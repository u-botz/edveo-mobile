import 'dart:io';
import 'dart:ui' as ui;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:edveo/core/api/api_client.dart';
import 'package:edveo/core/api/auth_interceptor.dart';
import 'package:edveo/core/storage/token_storage.dart';
import 'package:edveo/core/theme/workspace_theme.dart';
import 'package:edveo/features/onboarding/data/educator_onboarding_repository.dart';
import 'package:edveo/features/onboarding/presentation/educator_onboarding_screen.dart';

const _personas = [
  {
    'code': 'youtuber',
    'label': 'I’m a YouTuber',
    'description': 'Turn your audience into a learning community.',
  },
  {
    'code': 'online_educator',
    'label': 'I’m an online educator',
    'description': 'Create courses and teach your audience.',
  },
  {
    'code': 'solo_tutor',
    'label': 'I’m a solo tutor',
    'description': 'Teach independently and manage your learners.',
  },
  {
    'code': 'coaching_centre',
    'label': 'I run a coaching centre',
    'description': 'Build an online coaching business with your team.',
  },
  {
    'code': 'school_teacher',
    'label': 'I’m a school teacher',
    'description': 'Start your own space to teach online.',
  },
];

void main() {
  const storage = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  setUpAll(() async {
    final font = FontLoader('EdveoSans');
    for (final name in ['Regular', 'Medium', 'Bold', 'Black']) {
      font.addFont(rootBundle.load('assets/fonts/Roboto-$name.ttf'));
    }
    await font.load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(storage, (_) async => null);
    await TokenStorage.clearSession();
  });
  tearDown(() async {
    await TokenStorage.clearSession();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(storage, null);
  });

  testWidgets(
    'number, code, details, profile creates the native session in the app',
    (tester) async {
      final f = _Fixture();
      await _mount(tester, f);
      await tester.runAsync(() async {
        await precacheImage(
          const AssetImage('assets/images/edveo-logo.png'),
          tester.element(find.byType(EducatorOnboardingScreen)),
        );
      });
      await tester.pumpAndSettle();
      await _preview(tester, f.key, 'educator-number');
      await _verifyNumber(tester);
      expect(f.requests[0].data, {'phone': '9876543210'});
      expect(f.requests[1].data, {
        'phone': '9876543210',
        'challenge_id': 'c1',
        'revision': 1,
        'code': '123456',
      });
      await _preview(tester, f.key, 'educator-details');
      await tester.ensureVisible(find.text('Next'));
      await tester.tap(find.text('Next'));
      await tester.pump();
      expect(find.text('Enter your name.'), findsOneWidget);
      await _fillDetails(tester);
      await _preview(tester, f.key, 'educator-profile');
      await tester.ensureVisible(find.text('I’m a YouTuber'));
      await tester.tap(find.text('I’m a YouTuber'));
      await tester.pumpAndSettle();
      expect(find.text('Creator workspace'), findsOneWidget);
      expect(f.requests.last.data, {
        'signup_token': 'opaque-signup-ticket',
        'name': 'Maya Shah',
        'email': 'maya@example.test',
        'persona': 'youtuber',
      });
      expect(f.requests.every((r) => r.extra['publicRequest'] == true), isTrue);
      expect(await TokenStorage.getTenantSlug(), 'maya-native');
      expect(await TokenStorage.getAccessToken(), 'edveo-session-token');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('returning educator enters directly after the code', (
    tester,
  ) async {
    final f = _Fixture(status: 'authenticated');
    await _mount(tester, f);
    await _verifyNumber(tester);
    expect(find.text('Creator workspace'), findsOneWidget);
    expect(f.requests, hasLength(2));
  });

  testWidgets('a bad number makes no API request', (tester) async {
    final f = _Fixture();
    await _mount(tester, f);
    await tester.enterText(
      find.byKey(const ValueKey('educator-phone')),
      '12345',
    );
    await tester.tap(find.text('Send code'));
    await tester.pumpAndSettle();
    expect(f.requests, isEmpty);
    expect(find.text('Enter your 10-digit mobile number.'), findsOneWidget);
  });

  testWidgets('failed completion keeps the details and can be retried', (
    tester,
  ) async {
    final f = _Fixture(failCompleteOnce: true);
    await _mount(tester, f);
    await _verifyNumber(tester);
    await _fillDetails(tester);
    await tester.ensureVisible(find.text('I’m a YouTuber'));
    await tester.tap(find.text('I’m a YouTuber'));
    await tester.pumpAndSettle();
    expect(find.text('Creator workspace'), findsNothing);
    await tester.ensureVisible(
      find.text('Setup is taking longer. Please try again.'),
    );
    expect(
      find.text('Setup is taking longer. Please try again.'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('I’m a YouTuber'));
    await tester.tap(find.text('I’m a YouTuber'));
    await tester.pumpAndSettle();
    expect(find.text('Creator workspace'), findsOneWidget);
    expect(f.requests[2].data, f.requests[3].data);
  });

  testWidgets(
    'existing workspace picker sends only the selected slug and ticket',
    (tester) async {
      final f = _Fixture(status: 'workspace_required');
      await _mount(tester, f);
      await _verifyNumber(tester);
      await tester.tap(find.text('Maya Studio'));
      await tester.pumpAndSettle();
      expect(find.text('Creator workspace'), findsOneWidget);
      expect(f.requests.last.data, {
        'signup_token': 'opaque-signup-ticket',
        'workspace_slug': 'maya-studio',
      });
      expect(await TokenStorage.getTenantSlug(), 'maya-studio');
    },
  );

  testWidgets(
    'all steps fit small phone, keyboard and double text',
    (tester) async {
      final f = _Fixture();
      await _mount(tester, f, large: true);
      await _verifyNumber(tester);
      await _fillDetails(tester);
      await tester.ensureVisible(find.text('I’m a school teacher'));
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'public sign-up failure does not refresh or erase an unrelated session',
    () async {
      await TokenStorage.saveSession(
        accessToken: 'existing-token',
        tenantSlug: 'existing-academy',
      );
      final client = ApiClient();
      var redirects = 0;
      AuthInterceptor.setRedirectCallback(() => redirects++);
      addTearDown(() => AuthInterceptor.setRedirectCallback(() {}));
      final requests = <RequestOptions>[];
      client.dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (r, handler) {
            requests.add(r);
            handler.reject(
              DioException(
                requestOptions: r,
                response: Response(
                  requestOptions: r,
                  statusCode: 401,
                  data: {'message': 'The code is incorrect.'},
                ),
                type: DioExceptionType.badResponse,
              ),
            );
          },
        ),
      );
      await expectLater(
        EducatorOnboardingRepository(
          client.dio,
        ).requestCode(phone: '9876543210'),
        throwsA(isA<DioException>()),
      );
      expect(requests, hasLength(1));
      expect(requests.single.headers.containsKey('Authorization'), isFalse);
      expect(requests.single.headers.containsKey('X-Tenant-Slug'), isFalse);
      expect(await TokenStorage.getAccessToken(), 'existing-token');
      expect(redirects, 0);
    },
  );
}

/// pumpAndSettle alone does not run Dio's zero-length timers.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pumpAndSettle();
}

Future<void> _verifyNumber(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const ValueKey('educator-phone')));
  await tester.enterText(
    find.byKey(const ValueKey('educator-phone')),
    '9876543210',
  );
  await tester.ensureVisible(find.text('Send code'));
  await tester.tap(find.text('Send code'));
  await _settle(tester);
  await tester.ensureVisible(find.byKey(const ValueKey('educator-code')));
  await tester.enterText(
    find.byKey(const ValueKey('educator-code')),
    '123456',
  );
  await tester.ensureVisible(find.text('Continue'));
  await tester.tap(find.text('Continue'));
  await _settle(tester);
}

Future<void> _fillDetails(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const ValueKey('educator-name')));
  await tester.enterText(
    find.byKey(const ValueKey('educator-name')),
    'Maya Shah',
  );
  await tester.ensureVisible(find.byKey(const ValueKey('educator-email')));
  await tester.enterText(
    find.byKey(const ValueKey('educator-email')),
    'maya@example.test',
  );
  await tester.ensureVisible(find.text('Next'));
  await tester.tap(find.text('Next'));
  await tester.pumpAndSettle();
}

class _Fixture {
  _Fixture({this.status = 'profile_required', this.failCompleteOnce = false}) {
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (r, handler) {
          requests.add(r);
          if (r.path.endsWith('/code')) {
            handler.resolve(
              Response(
                requestOptions: r,
                data: {
                  'data': {
                    'challenge_id': 'c1',
                    'revision': 1,
                    'retry_after_seconds': 1,
                  },
                },
              ),
            );
            return;
          }
          if (r.path.endsWith('/complete') && failCompleteOnce) {
            failCompleteOnce = false;
            handler.reject(
              DioException(
                requestOptions: r,
                response: Response(
                  requestOptions: r,
                  statusCode: 503,
                  data: {
                    'message': 'Setup is taking longer. Please try again.',
                  },
                ),
                type: DioExceptionType.badResponse,
              ),
            );
            return;
          }
          final authenticated =
              r.path.endsWith('/complete') || status == 'authenticated';
          handler.resolve(
            Response(
              requestOptions: r,
              data: {
                'data': authenticated
                    ? {
                        'status': 'authenticated',
                        'access_token': 'edveo-session-token',
                        'tenant_slug':
                            (r.data as Map?)?['workspace_slug'] ??
                            'maya-native',
                        'user': {'id': 9, 'role': 'owner'},
                      }
                    : {
                        'status': status,
                        'signup_token': 'opaque-signup-ticket',
                        'personas': _personas,
                        'workspaces': [
                          {'name': 'Maya Studio', 'slug': 'maya-studio'},
                          {'name': 'Maya School', 'slug': 'maya-school'},
                        ],
                      },
              },
            ),
          );
        },
      ),
    );
  }
  final String status;
  bool failCompleteOnce;
  final dio = Dio();
  final requests = <RequestOptions>[];
  final key = GlobalKey();
}

Future<void> _mount(
  WidgetTester tester,
  _Fixture f, {
  bool large = false,
}) async {
  tester.view.physicalSize = large
      ? const Size(320, 640)
      : const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.localeTestValue = const Locale('en', 'IN');
  addTearDown(tester.platformDispatcher.clearLocaleTestValue);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final router = GoRouter(
    initialLocation: '/educator',
    routes: [
      GoRoute(
        path: '/',
        builder: (_, __) => const Scaffold(body: Text('Choose role')),
      ),
      GoRoute(
        path: '/educator',
        builder: (_, __) => RepaintBoundary(
          key: f.key,
          child: const EducatorOnboardingScreen(),
        ),
      ),
      GoRoute(
        path: '/role-router',
        builder: (_, __) => const Scaffold(body: Text('Creator workspace')),
      ),
      GoRoute(
        path: '/academy',
        builder: (_, __) => const Scaffold(body: Text('Existing academy')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        educatorOnboardingRepositoryProvider.overrideWithValue(
          EducatorOnboardingRepository(f.dio),
        ),
      ],
      child: MaterialApp.router(
        theme: buildWorkspaceTheme(),
        routerConfig: router,
        builder: (context, child) => large
            ? MediaQuery(
                data: const MediaQueryData(
                  size: Size(320, 640),
                  textScaler: TextScaler.linear(2),
                  viewInsets: EdgeInsets.only(bottom: 260),
                ),
                child: child!,
              )
            : child!,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _preview(WidgetTester tester, GlobalKey key, String name) async {
  await tester.runAsync(() async {
    final image =
        await (key.currentContext!.findRenderObject() as RenderRepaintBoundary)
            .toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory('build/mobile-previews');
    await dir.create(recursive: true);
    await File(
      '${dir.path}/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}
