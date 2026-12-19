import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/storage/token_storage.dart';
import '../features/onboarding/presentation/institution_search_screen.dart';
import '../features/onboarding/presentation/welcome_screen.dart';
import '../features/onboarding/presentation/role_selection_screen.dart';
import '../features/onboarding/presentation/educator_onboarding_screen.dart';
import '../features/onboarding/data/entry_role.dart';
import '../features/onboarding/data/creator_link.dart';
import '../features/workspace/presentation/downloads_screen.dart';
import '../features/auth/presentation/login_screen.dart';
import '../features/auth/presentation/role_router_screen.dart';
import '../features/student/presentation/student_shell.dart';
import '../features/student/courses/presentation/course_detail_screen.dart';
import '../features/student/courses/presentation/lesson_screen.dart';
import '../features/student/exams/presentation/exam_attempt_screen.dart';
import '../features/student/exams/presentation/exam_result_screen.dart';
import '../features/student/exams/presentation/exam_start_screen.dart';
import '../features/teacher_standalone/presentation/standalone_shell.dart';
import '../features/teacher_standalone/courses/presentation/course_manage_screen.dart';

final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/',
    redirect: (BuildContext context, GoRouterState state) async {
      final hasSession = await TokenStorage.hasSession();
      if (state.matchedLocation.startsWith('/join/')) {
        final slug = creatorSlugFromInput(state.pathParameters['slug'] ?? '');
        return slug == null
            ? '/'
            : hasSession
            ? '/role-router'
            : Uri(path: '/', queryParameters: {'tenant': slug}).toString();
      }
      final onAuthRoute =
          state.matchedLocation == '/' ||
          state.matchedLocation == '/educator' ||
          state.matchedLocation == '/academy' ||
          state.matchedLocation == '/login' ||
          state.matchedLocation == '/find';

      // Has session but on a public route → send to role router
      if (hasSession && onAuthRoute) return '/role-router';

      // No session but trying to access a protected route → send to search
      if (!hasSession && !onAuthRoute) return '/';

      // Direct academy links keep their destination while asking for the entry preference.
      // This choice never grants account access or changes server-authenticated roles.
      if (!hasSession &&
          (state.matchedLocation == '/login' ||
              state.matchedLocation == '/academy') &&
          EntryRole.fromQuery(state.uri.queryParameters['entry']) == null) {
        final slug = creatorSlugFromInput(
          state.uri.queryParameters['tenant'] ??
              (state.extra is String ? state.extra as String : ''),
        );
        return Uri(
          path: '/',
          queryParameters: {if (slug != null) 'tenant': slug},
        ).toString();
      }
      return null; // No redirect needed
    },
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => RoleSelectionScreen(
          academySlug: creatorSlugFromInput(
            state.uri.queryParameters['tenant'] ?? '',
          ),
        ),
      ),
      GoRoute(
        path: '/educator',
        builder: (_, __) => const EducatorOnboardingScreen(),
      ),
      GoRoute(
        path: '/academy',
        builder: (context, state) => WelcomeScreen(
          entryRole: EntryRole.fromQuery(state.uri.queryParameters['entry'])!,
        ),
      ),
      GoRoute(
        path: '/find',
        builder: (context, state) => InstitutionSearchScreen(
          entryRole: EntryRole.fromQuery(state.uri.queryParameters['entry']),
        ),
      ),
      GoRoute(
        path: '/join/:slug',
        redirect: (_, state) {
          final slug = creatorSlugFromInput(state.pathParameters['slug'] ?? '');
          return slug == null
              ? '/'
              : Uri(path: '/', queryParameters: {'tenant': slug}).toString();
        },
      ),
      GoRoute(
        path: '/login',
        builder: (context, state) {
          // Slug passed as extra from institution search
          final slug = creatorSlugFromInput(
            state.uri.queryParameters['tenant'] ??
                (state.extra is String ? state.extra as String : ''),
          );
          return slug == null
              ? const RoleSelectionScreen()
              : LoginScreen(
                  tenantSlug: slug,
                  entryRole: EntryRole.fromQuery(
                    state.uri.queryParameters['entry'],
                  )!,
                );
        },
      ),
      GoRoute(
        path: '/role-router',
        builder: (context, state) => const RoleRouterScreen(),
      ),
      GoRoute(
        path: '/student/home',
        builder: (context, state) => const StudentShell(),
      ),
      GoRoute(
        path: '/student/offline',
        builder: (context, state) => const DownloadsScreen(offline: true),
      ),
      GoRoute(
        path: '/student/courses/:courseId',
        builder: (context, state) => CourseDetailScreen(
          courseId: int.parse(state.pathParameters['courseId']!),
        ),
      ),
      GoRoute(
        path: '/student/courses/:courseId/lessons/:lessonId',
        builder: (context, state) => LessonScreen(
          courseId: int.parse(state.pathParameters['courseId']!),
          lessonId: int.parse(state.pathParameters['lessonId']!),
        ),
      ),
      GoRoute(
        path: '/student/exams/:quizId',
        builder: (context, state) =>
            ExamStartScreen(quizId: int.parse(state.pathParameters['quizId']!)),
      ),
      GoRoute(
        path: '/student/exams/:quizId/attempt/:resultId',
        builder: (context, state) => ExamAttemptScreen(
          quizId: int.parse(state.pathParameters['quizId']!),
          resultId: int.parse(state.pathParameters['resultId']!),
        ),
      ),
      GoRoute(
        path: '/student/exams/:quizId/result/:resultId',
        builder: (context, state) => ExamResultScreen(
          quizId: int.parse(state.pathParameters['quizId']!),
          resultId: int.parse(state.pathParameters['resultId']!),
        ),
      ),
      GoRoute(
        path: '/standalone/home',
        builder: (context, state) => const StandaloneTeacherShell(),
      ),
      GoRoute(
        path: '/standalone/courses/:courseId/manage',
        builder: (context, state) {
          final courseId = int.parse(state.pathParameters['courseId']!);
          final extra = state.extra is Map
              ? state.extra as Map
              : const <String, dynamic>{};
          return CourseManageScreen(
            courseId: courseId,
            courseTitle: extra['title'] as String? ?? 'Your product',
          );
        },
      ),
    ],
  );
});

/// Called by AuthInterceptor on 401 after failed refresh.
/// Router must be initialised before this is callable.
void redirectToLogin(GoRouter router) {
  router.go('/');
}
