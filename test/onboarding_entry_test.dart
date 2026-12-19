import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edveo/app/router.dart';
import 'package:edveo/core/api/api_client.dart';
import 'package:edveo/core/models/tenant_branding.dart';
import 'package:edveo/core/storage/token_storage.dart';
import 'package:edveo/core/theme/workspace_theme.dart';
import 'package:edveo/features/auth/data/branding_repository.dart';
import 'package:edveo/features/auth/presentation/login_screen.dart';
import 'package:edveo/features/auth/presentation/me_providers.dart';
import 'package:edveo/features/onboarding/data/entry_role.dart';
import 'package:edveo/features/onboarding/data/models/institution.dart';
import 'package:edveo/features/onboarding/presentation/institution_search_screen.dart';
import 'package:edveo/features/onboarding/presentation/providers/institution_search_providers.dart';
import 'package:edveo/features/onboarding/presentation/role_selection_screen.dart';
import 'package:edveo/features/onboarding/presentation/welcome_screen.dart';
import 'package:edveo/features/onboarding/presentation/educator_onboarding_screen.dart';

void main() {
  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => null);
    await TokenStorage.clearSession();
  });
  tearDown(() async {
    await TokenStorage.clearSession();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  for (final role in EntryRole.values) {
    testWidgets('${role.name} entry carries the choice to academy sign-in', (
      tester,
    ) async {
      final container = ProviderContainer(
        overrides: [brandingRepositoryProvider.overrideWithValue(_Branding())],
      );
      final router = container.read(routerProvider);
      addTearDown(router.dispose);
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: buildWorkspaceTheme(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(RoleSelectionScreen), findsOneWidget);
      expect(find.byType(TextFormField), findsNothing);
      await tester.tap(
        find.text(
          role == EntryRole.educator ? 'I’m an educator' : 'I’m a student',
        ),
      );
      await tester.pumpAndSettle();
      if (role == EntryRole.educator) {
        expect(find.byType(EducatorOnboardingScreen), findsOneWidget);
        await tester.ensureVisible(find.text('Sign in to an existing academy'));
        await tester.tap(find.text('Sign in to an existing academy'));
        await tester.pumpAndSettle();
      }
      expect(
        tester.widget<WelcomeScreen>(find.byType(WelcomeScreen)).entryRole,
        role,
      );
      expect(
        find.text('Create educator account'),
        role == EntryRole.educator ? findsOneWidget : findsNothing,
      );
      await tester.enterText(
        find.byType(TextFormField),
        'https://camera-school.edveo.co/courses/basics',
      );
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Continue'));
      await tester.tap(find.widgetWithText(FilledButton, 'Continue'));
      await tester.pumpAndSettle();
      final login = tester.widget<LoginScreen>(find.byType(LoginScreen));
      expect(login.tenantSlug, 'camera-school');
      expect(login.entryRole, role);
      expect(find.text(role.signInTitle), findsOneWidget);
      expect(
        container.read(currentMeProvider),
        isNull,
        reason: 'The pre-login choice must not create an authenticated role.',
      );
      await tester.ensureVisible(find.text('Choose another academy'));
      await tester.tap(find.text('Choose another academy'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<WelcomeScreen>(find.byType(WelcomeScreen)).entryRole,
        role,
      );
      await tester.tap(find.byTooltip('Change role'));
      await tester.pumpAndSettle();
      expect(find.byType(RoleSelectionScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('academy search keeps the educator entry choice', (tester) async {
    final container = ProviderContainer(
      overrides: [
        brandingRepositoryProvider.overrideWithValue(_Branding()),
        institutionSearchProvider.overrideWith(
          (ref) async => [
            const Institution(slug: 'camera-school', name: 'Camera School'),
          ],
        ),
      ],
    );
    final router = container.read(routerProvider);
    addTearDown(router.dispose);
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: buildWorkspaceTheme(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('I’m an educator'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Sign in to an existing academy'));
    await tester.tap(find.text('Sign in to an existing academy'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Find my academy'));
    await tester.tap(find.text('Find my academy'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<InstitutionSearchScreen>(find.byType(InstitutionSearchScreen))
          .entryRole,
      EntryRole.educator,
    );
    await tester.enterText(find.byType(TextField), 'Camera');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Camera School'));
    await tester.pumpAndSettle();
    final login = tester.widget<LoginScreen>(find.byType(LoginScreen));
    expect(login.tenantSlug, 'camera-school');
    expect(login.entryRole, EntryRole.educator);
    expect(tester.takeException(), isNull);
  });

  for (final path in [
    '/join/camera-school',
    '/login?tenant=camera-school',
    '/academy?entry=unknown&tenant=camera-school',
  ]) {
    testWidgets('direct link $path asks for a role and keeps the academy', (
      tester,
    ) async {
      final container = ProviderContainer(
        overrides: [brandingRepositoryProvider.overrideWithValue(_Branding())],
      );
      final router = container.read(routerProvider);
      addTearDown(router.dispose);
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: buildWorkspaceTheme(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      router.go(path);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<RoleSelectionScreen>(find.byType(RoleSelectionScreen))
            .academySlug,
        'camera-school',
      );
      await tester.tap(find.text('I’m a student'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<LoginScreen>(find.byType(LoginScreen)).tenantSlug,
        'camera-school',
      );
      await tester.tap(find.byTooltip('Change role'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<RoleSelectionScreen>(find.byType(RoleSelectionScreen))
            .academySlug,
        'camera-school',
      );
      await tester.tap(find.text('I’m an educator'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<LoginScreen>(find.byType(LoginScreen)).entryRole,
        EntryRole.educator,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('role choice fits a narrow phone at double text size', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildWorkspaceTheme(),
        home: const MediaQuery(
          data: MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(2),
          ),
          child: RoleSelectionScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('I’m a student'));
    expect(tester.takeException(), isNull);
  });
}

class _Branding extends BrandingRepository {
  _Branding() : super(apiClient: ApiClient());
  @override
  Future<TenantBranding> fetchBranding(String tenantSlug) async =>
      const TenantBranding(
        name: 'Camera School',
        city: '',
        primaryColor: '#6154D9',
      );
}
