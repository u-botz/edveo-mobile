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
import 'package:edveo/core/theme/workspace_theme.dart';
import 'package:edveo/features/auth/data/auth_repository.dart';
import 'package:edveo/features/auth/data/models/me_model.dart';
import 'package:edveo/features/auth/presentation/me_providers.dart';
import 'package:edveo/features/onboarding/presentation/welcome_screen.dart';
import 'package:edveo/features/teacher_standalone/home/data/models/home_data_model.dart';
import 'package:edveo/features/teacher_standalone/home/presentation/providers/home_providers.dart';
import 'package:edveo/features/workspace/data/workspace_repository.dart';
import 'package:edveo/features/workspace/presentation/creator_home_screen.dart';
import 'package:edveo/features/workspace/presentation/product_editor_screen.dart';
import 'package:edveo/features/workspace/presentation/records_screen.dart';

const _creator = MeModel(
  id: '9',
  firstName: 'Maya',
  lastName: 'Shah',
  email: 'maya@example.test',
  role: 'owner',
  tenant: MeTenantModel(
    id: 7,
    name: 'Maya’s Creative Academy',
    slug: 'maya',
    tenantCategory: 'edtech',
  ),
  capabilities: [
    'course.view',
    'course.create',
    'course.edit',
    'course.publish',
    'fee.view',
    'live_session.manage',
  ],
  entitledModules: ['module.courses', 'module.live_sessions', 'module.forum'],
);

void main() {
  testWidgets('content editors do not request the financial summary', (
    tester,
  ) async {
    final editor = MeModel(
      id: '10',
      firstName: 'Editor',
      lastName: '',
      email: 'editor@example.test',
      role: 'content_editor',
      tenant: _creator.tenant,
      capabilities: ['course.view', 'course.edit'],
      entitledModules: ['module.courses'],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentMeProvider.overrideWith((ref) => editor),
          creatorCoursesProvider.overrideWith((ref) async => []),
          homeProvider.overrideWith(_ForbiddenSummary.new),
        ],
        child: const MaterialApp(home: CreatorHomeScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('This month'), findsNothing);
    expect(find.text('Reload business summary'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'academy link takes the learner directly to the correct sign-in',
    (tester) async {
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, __) => const WelcomeScreen()),
          GoRoute(
            path: '/login',
            builder: (_, state) => Scaffold(
              body: Text('Sign in to ${state.uri.queryParameters['tenant']}'),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(child: MaterialApp.router(routerConfig: router)),
      );
      await tester.enterText(
        find.byType(TextFormField),
        'https://camera-school.edveo.co/courses/basics',
      );
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Continue'));
      await tester.tap(find.widgetWithText(FilledButton, 'Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Sign in to camera-school'), findsOneWidget);
    },
  );

  testWidgets(
    'creator saves a draft with an exact price and opens its curriculum',
    (tester) async {
      Map<String, dynamic>? submitted;
      String? requestKey;
      final client = ApiClient();
      client.dio.interceptors.clear();
      client.dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            if (request.path == '/api/tenant/courses' &&
                request.method == 'POST') {
              submitted = Map<String, dynamic>.from(request.data as Map);
              requestKey = request.headers['Idempotency-Key'] as String?;
              handler.resolve(
                Response(
                  requestOptions: request,
                  statusCode: 201,
                  data: {
                    'data': {'id': 42, 'slug': 'learn-photography'},
                  },
                ),
              );
            } else {
              handler.reject(DioException(requestOptions: request));
            }
          },
        ),
      );
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, _) => Scaffold(
              body: FilledButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const ProductEditorScreen(),
                  ),
                ),
                child: const Text('New product'),
              ),
            ),
          ),
          GoRoute(
            path: '/standalone/courses/:id/manage',
            builder: (_, state) => Scaffold(
              body: Text('Curriculum ${state.pathParameters['id']}'),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiClientProvider.overrideWithValue(client),
            currentMeProvider.overrideWith((ref) => _creator),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.tap(find.text('New product'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).at(0),
        'Learn photography',
      );
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('product-price')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(
        find.byKey(const ValueKey('product-price')),
        '199.95',
      );
      final save = find.text('Create draft & add lessons');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(submitted?['price_amount'], 19995);
      expect(submitted?['pricing_mode'], 'standalone');
      expect(
        submitted?.containsKey('status'),
        isFalse,
        reason: 'Creating a draft must not publish it.',
      );
      expect(requestKey, isNotEmpty);
      expect(find.text('Curriculum 42'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'activity pagination loads the next page without losing existing rows',
    (tester) async {
      final dio = Dio();
      final pages = <int>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            final page = request.queryParameters['page'] as int;
            pages.add(page);
            handler.resolve(
              Response(
                requestOptions: request,
                data: {
                  'data': [
                    {'id': page, 'title': 'Order $page'},
                  ],
                  'meta': {'current_page': page, 'last_page': 2, 'total': 2},
                },
              ),
            );
          },
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workspaceRepositoryProvider.overrideWithValue(
              WorkspaceRepository(dio),
            ),
          ],
          child: MaterialApp(
            home: RecordsScreen(
              title: 'Sales',
              path: '/orders',
              itemBuilder: (_, row) => Text(row['title'] as String),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Order 1'), findsOneWidget);
      await tester.tap(find.text('Load more'));
      await tester.pumpAndSettle();
      expect(pages, [1, 2]);
      expect(find.text('Order 1'), findsOneWidget);
      expect(find.text('Order 2'), findsOneWidget);
      expect(find.text('Load more'), findsNothing);
    },
  );

  testWidgets('welcome fits a small phone with large text and keyboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 640),
              textScaler: TextScaler.linear(1.5),
              viewInsets: EdgeInsets.only(bottom: 260),
            ),
            child: const WelcomeScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Continue'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('creator home layout and review preview', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final font = FontLoader('EdveoSans');
    for (final name in ['Regular', 'Medium', 'Bold', 'Black']) {
      font.addFont(rootBundle.load('assets/fonts/Roboto-$name.ttf'));
    }
    await font.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    final key = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentMeProvider.overrideWith((ref) => _creator),
          creatorCoursesProvider.overrideWith(
            (ref) async => [
              {'id': 42, 'title': 'Learn photography', 'status': 'draft'},
            ],
          ),
          homeProvider.overrideWith(_PreviewHome.new),
        ],
        child: MaterialApp(
          theme: buildWorkspaceTheme(),
          home: RepaintBoundary(key: key, child: const CreatorHomeScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Create a course'), findsOneWidget);
    expect(find.text('128'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.runAsync(() async {
      final image =
          await (key.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = Directory('build/mobile-previews');
      await dir.create(recursive: true);
      await File(
        '${dir.path}/creator-home.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  });
}

class _PreviewHome extends HomeNotifier {
  @override
  Future<HomeDataModel> build() async => const HomeDataModel(
    stats: HomeStatsModel(
      todayEarningsCents: 19900,
      monthEarningsCents: 1285000,
      activeStudentsCount: 128,
    ),
    schedule: [],
    activity: [],
    charts: HomeChartsModel(revenue: [], enrollments: []),
  );
}

class _ForbiddenSummary extends HomeNotifier {
  @override
  Future<HomeDataModel> build() =>
      throw StateError('A content editor must never request financial data.');
}
