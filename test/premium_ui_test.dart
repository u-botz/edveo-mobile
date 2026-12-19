import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:edveo/core/theme/workspace_theme.dart';
import 'package:edveo/core/models/tenant_branding.dart';
import 'package:edveo/core/api/api_client.dart';
import 'package:edveo/features/auth/data/branding_repository.dart';
import 'package:edveo/features/auth/presentation/login_screen.dart';
import 'package:edveo/features/courses/data/models/student_course_model.dart';
import 'package:edveo/features/courses/data/providers/student_courses_providers.dart';
import 'package:edveo/features/onboarding/presentation/role_selection_screen.dart';
import 'package:edveo/features/student/courses/presentation/student_courses_screen.dart';
import 'package:edveo/features/student/courses/presentation/widgets/course_list_card.dart';
import 'package:edveo/features/student/presentation/student_shell.dart';
import 'package:edveo/features/student_home/data/models/continue_learning_item_model.dart';
import 'package:edveo/features/student_home/presentation/widgets/continue_learning_section.dart';
import 'package:edveo/features/workspace/presentation/creator_home_screen.dart';
import 'package:edveo/features/workspace/data/workspace_repository.dart';
import 'package:edveo/features/auth/data/models/me_model.dart';
import 'package:edveo/features/auth/presentation/me_providers.dart';

const _course = StudentCourseModel(
  courseId: 42,
  title: 'The art of visual storytelling',
  teacherName: 'Maya Shah',
  categoryTitle: 'Photography',
  progressPercent: 35,
  lessonsCompleted: 7,
  lessonsTotal: 20,
  isCompleted: false,
);
const _continue = ContinueLearningItemModel(
  courseId: 42,
  title: 'The art of visual storytelling',
  progressPercent: 35,
  lessonsCompleted: 7,
  lessonsTotal: 20,
);

void main() {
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

  testWidgets('welcome and learner library render review previews', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var key = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildWorkspaceTheme(),
          home: RepaintBoundary(key: key, child: const RoleSelectionScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.runAsync(
      () => precacheImage(
        const AssetImage('assets/images/edveo-logo.png'),
        tester.element(find.byType(RoleSelectionScreen)),
      ),
    );
    await tester.pumpAndSettle();
    await _preview(tester, key, 'welcome');
    key = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('library-preview'),
        overrides: [
          studentAllCoursesProvider.overrideWith((ref) async => [_course]),
        ],
        child: MaterialApp(
          theme: buildWorkspaceTheme(),
          home: RepaintBoundary(key: key, child: const StudentCoursesScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await _preview(tester, key, 'learner-library');
  });

  testWidgets('sign in remains usable with keyboard and large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const storage = MethodChannel(
      'plugins.it_nomads.com/flutter_secure_storage',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(storage, (_) async => null);
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(storage, null),
    );
    final repository = _PreviewBranding();
    final key = GlobalKey();
    var scale = 1.0;
    Widget app() => ProviderScope(
      overrides: [brandingRepositoryProvider.overrideWithValue(repository)],
      child: MaterialApp(
        theme: buildWorkspaceTheme(),
        home: MediaQuery(
          data: MediaQueryData(
            size: scale == 1 ? const Size(390, 844) : const Size(320, 640),
            textScaler: TextScaler.linear(scale),
            viewInsets: EdgeInsets.only(bottom: scale == 1 ? 0 : 260),
          ),
          child: RepaintBoundary(
            key: key,
            child: const LoginScreen(tenantSlug: 'maya'),
          ),
        ),
      ),
    );
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('Maya’s Creative Academy'), findsOneWidget);
    await _preview(tester, key, 'sign-in');
    scale = 2;
    tester.view.physicalSize = const Size(320, 640);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Send code'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('course action opens its real detail destination', (
    tester,
  ) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, __) => const Scaffold(
            body: SingleChildScrollView(child: CourseListCard(course: _course)),
          ),
        ),
        GoRoute(
          path: '/student/courses/:id',
          builder: (_, state) =>
              Scaffold(body: Text('Course ${state.pathParameters['id']}')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(theme: buildWorkspaceTheme(), routerConfig: router),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Continue learning'));
    await tester.tap(find.text('Continue learning'));
    await tester.pumpAndSettle();
    expect(find.text('Course 42'), findsOneWidget);
  });

  testWidgets('creator product preview preserves course identity and title', (
    tester,
  ) async {
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, __) => const CreatorHomeScreen()),
        GoRoute(
          path: '/standalone/courses/:id/manage',
          builder: (_, state) => Scaffold(
            body: Text(
              'Manage ${state.pathParameters['id']}: ${(state.extra as Map)['title']}',
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentMeProvider.overrideWith(
            (ref) => const MeModel(
              id: '1',
              firstName: 'Maya',
              lastName: 'Shah',
              email: 'maya@example.test',
              role: 'content_editor',
              tenant: MeTenantModel(
                id: 1,
                name: 'Maya Academy',
                slug: 'maya',
                tenantCategory: 'edtech',
              ),
              capabilities: ['course.view', 'course.edit'],
              entitledModules: ['module.courses'],
            ),
          ),
          creatorCoursesProvider.overrideWith(
            (ref) async => [
              {'id': 42, 'title': 'Visual storytelling', 'status': 'draft'},
            ],
          ),
        ],
        child: MaterialApp.router(
          theme: buildWorkspaceTheme(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Visual storytelling'));
    await tester.pumpAndSettle();
    expect(find.text('Manage 42: Visual storytelling'), findsOneWidget);
  });

  testWidgets(
    'continue carousel fits large text and View all opens My learning',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildWorkspaceTheme(),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 640),
                textScaler: TextScaler.linear(2),
              ),
              child: const Scaffold(
                body: SingleChildScrollView(
                  child: ContinueLearningSection(items: [_continue]),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('View all'));
      await tester.pump();
      expect(container.read(studentShellTabProvider), 1);
    },
  );

  testWidgets(
    'course card remains readable with large text on a narrow phone',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildWorkspaceTheme(),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 640),
              textScaler: TextScaler.linear(2),
            ),
            child: const Scaffold(
              body: SingleChildScrollView(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: CourseListCard(course: _course),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Continue learning'));
      expect(tester.takeException(), isNull);
    },
  );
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

class _PreviewBranding extends BrandingRepository {
  _PreviewBranding() : super(apiClient: ApiClient());
  @override
  Future<TenantBranding> fetchBranding(String tenantSlug) async =>
      const TenantBranding(
        name: 'Maya’s Creative Academy',
        city: '',
        primaryColor: '#6154D9',
      );
}
