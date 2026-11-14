import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'core/auth_controller.dart';
import 'features/auth/auth_screen.dart';
import 'features/bands/band_management_screen.dart';
import 'features/dashboard/dashboard_screen.dart';
import 'features/projects/new_project_screen.dart';
import 'features/projects/project_detail_screen.dart';

class MusicVideoApp extends StatefulWidget {
  const MusicVideoApp({super.key});

  @override
  State<MusicVideoApp> createState() => _MusicVideoAppState();
}

class _MusicVideoAppState extends State<MusicVideoApp> {
  late final GoRouter _router = GoRouter(
    initialLocation: '/loading',
    refreshListenable: authController,
    redirect: (context, state) {
      final location = state.matchedLocation;
      final isAuthPage = location == '/login' || location == '/register';

      if (authController.status == AuthStatus.initializing) {
        return location == '/loading' ? null : '/loading';
      }
      if (authController.isAuthenticated) {
        return isAuthPage || location == '/loading' ? '/' : null;
      }
      if (isAuthPage) return null;
      return '/login';
    },
    routes: [
      GoRoute(
        path: '/loading',
        builder: (_, __) => const Scaffold(
          body: Center(child: CircularProgressIndicator()),
        ),
      ),
      GoRoute(
        path: '/login',
        builder: (_, __) => const AuthScreen(isRegister: false),
      ),
      GoRoute(
        path: '/register',
        builder: (_, __) => const AuthScreen(isRegister: true),
      ),
      GoRoute(
        path: '/',
        builder: (_, __) => const DashboardScreen(),
      ),
      GoRoute(
        path: '/projects/new',
        builder: (_, __) => const NewProjectScreen(),
      ),
      GoRoute(
        path: '/projects/:projectId',
        builder: (_, state) => ProjectDetailScreen(
          projectId: state.pathParameters['projectId']!,
        ),
      ),
      GoRoute(
        path: '/bands',
        builder: (_, __) => const BandManagementScreen(),
      ),
    ],
  );

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'AI Music Video Studio',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF8B5CF6),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF101014),
        useMaterial3: true,
        cardTheme: CardThemeData(
          color: const Color(0xFF1B1B23),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
        inputDecorationTheme: const InputDecorationTheme(
          filled: true,
          fillColor: Color(0xFF1B1B23),
        ),
      ),
      routerConfig: _router,
    );
  }
}
