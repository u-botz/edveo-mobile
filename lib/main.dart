import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app/app_lifecycle_observer.dart';
import 'app/router.dart';
import 'core/api/auth_interceptor.dart';
import 'core/push.dart';
import 'features/auth/data/auth_repository.dart';
import 'features/student/exams/presentation/student_exams_screen.dart';
import 'features/teacher_standalone/more/quizzes/marking/marking_screen.dart';
import 'features/workspace/presentation/notifications_screen.dart';
import 'core/theme/workspace_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Push.start();
  runApp(const ProviderScope(child: EdveoApp()));
}

class EdveoApp extends ConsumerStatefulWidget {
  const EdveoApp({super.key});

  @override
  ConsumerState<EdveoApp> createState() => _EdveoAppState();
}

class _EdveoAppState extends ConsumerState<EdveoApp>
    with WidgetsBindingObserver {
  late final AppLifecycleObserver _lifecycleObserver;

  @override
  void initState() {
    super.initState();
    _lifecycleObserver = AppLifecycleObserver(ref);
    WidgetsBinding.instance.addObserver(_lifecycleObserver);
    Push.onTap = _openPushed;
  }

  /// A tapped push: marked read, then the Notifications list opens (where its link, if any, is).
  Future<void> _openPushed(RemoteMessage message) async {
    final id = int.tryParse('${message.data['notification_id'] ?? ''}');
    if (id != null) {
      try {
        await ref.read(apiClientProvider).dio.post<Object?>('/api/mobile/notifications/$id/read');
      } on Object {
        // Stays unread in the list; nothing to tell the user.
      }
    }
    final nav = ref.read(routerProvider).routerDelegate.navigatorKey.currentState;
    // The quiz alerts (backend AppPushTypes) open their own screen; anything else, the list.
    final Widget screen = switch (message.data['type']) {
      'app_push.quiz_published' => const StudentExamsScreen(),
      'app_push.papers_to_mark' => const MarkingSummaryScreen(),
      _ => const NotificationsScreen(),
    };
    nav?.push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(_lifecycleObserver);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);

    // Wire the 401-after-failed-refresh redirect. Called after every build so
    // the router reference stays current; the assignment is effectively free.
    AuthInterceptor.setRedirectCallback(() => router.go('/'));

    return MaterialApp.router(
      title: 'Edveo',
      debugShowCheckedModeBanner: false,
      theme: buildWorkspaceTheme(),
      routerConfig: router,
    );
  }
}
