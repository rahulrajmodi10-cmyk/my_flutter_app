import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'providers/auth_provider.dart';
import 'screens/audit_log_screen.dart';
import 'screens/booking_form_screen.dart';
import 'screens/bookings_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/day_book_screen.dart';
import 'screens/extras_admin_screen.dart';
import 'screens/expenses_screen.dart';
import 'screens/folio_screen.dart';
import 'screens/guest_detail_screen.dart';
import 'screens/guests_screen.dart';
import 'screens/login_screen.dart';
import 'screens/payments_screen.dart';
import 'screens/reports_screen.dart';
import 'screens/room_board_screen.dart';
import 'screens/rooms_admin_screen.dart';
import 'screens/scan_id_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/shift_report_screen.dart';
import 'screens/staff_admin_screen.dart';
import 'theme/app_theme.dart';
import 'widgets/auto_update_checker.dart';
import 'widgets/exit_guard.dart';

class GphmsApp extends ConsumerWidget {
  const GphmsApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: 'gphms',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      routerConfig: router,
    );
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  // ONE router for the app's lifetime. (Previously ref.watch(authState)
  // rebuilt a new GoRouter on every auth emission — including periodic
  // token refreshes — resetting navigation to /login -> /dashboard and
  // leaking the old router.) Redirects are re-evaluated via
  // refreshListenable whenever auth or the staff profile changes.
  final refresh = ValueNotifier<int>(0);
  ref.listen(authStateProvider, (_, _) => refresh.value++);
  ref.listen(staffProvider, (_, _) => refresh.value++);
  ref.onDispose(refresh.dispose);

  final router = GoRouter(
    refreshListenable: refresh,
    initialLocation: '/login',
    redirect: (context, state) {
      final staffAsync = ref.read(staffProvider);
      final goingToLogin = state.matchedLocation == '/login';
      // Still resolving session/profile: stay put (no bounce, no flicker).
      if (staffAsync.isLoading && !staffAsync.hasValue) return null;
      if (staffAsync.hasError) return null; // screens surface their own errors
      // Gate on an actual staff profile, not merely a Supabase session:
      // non-staff/revoked accounts belong on the login screen.
      final signedIn = staffAsync.asData?.value != null;
      if (!signedIn && !goingToLogin) return '/login';
      if (signedIn && goingToLogin) return '/dashboard';
      return null;
    },
    routes: [
      GoRoute(
        path: '/login',
        builder: (c, s) => const ExitGuard(child: LoginScreen()),
      ),
      GoRoute(
        path: '/dashboard',
        builder: (c, s) =>
            const ExitGuard(child: AutoUpdateChecker(child: DashboardScreen())),
        routes: [
          GoRoute(
            path: 'rooms',
            builder: (c, s) => const ExitGuard(child: RoomBoardScreen()),
          ),
          GoRoute(
            path: 'rooms-admin',
            builder: (c, s) => const ExitGuard(child: RoomsAdminScreen()),
          ),
          GoRoute(
            path: 'extras-admin',
            builder: (c, s) => const ExitGuard(child: ExtrasAdminScreen()),
          ),
          GoRoute(
            path: 'staff-admin',
            builder: (c, s) => const ExitGuard(child: StaffAdminScreen()),
          ),
          GoRoute(
            path: 'settings',
            builder: (c, s) => const ExitGuard(child: SettingsScreen()),
          ),
          GoRoute(
            path: 'guests',
            builder: (c, s) => const ExitGuard(child: GuestsScreen()),
          ),
          GoRoute(
            path: 'guests/:id',
            builder: (c, s) => ExitGuard(
              child: GuestDetailScreen(guestId: s.pathParameters['id']!),
            ),
          ),
          GoRoute(
            path: 'payments',
            builder: (c, s) => const ExitGuard(child: PaymentsScreen()),
          ),
          GoRoute(
            path: 'reports',
            builder: (c, s) => const ExitGuard(child: ReportsScreen()),
          ),
          GoRoute(
            path: 'day-book',
            builder: (c, s) => ExitGuard(
              child: DayBookScreen(
                initialDate: DateTime.tryParse(
                  s.uri.queryParameters['date'] ?? '',
                ),
              ),
            ),
          ),
          GoRoute(
            path: 'shift-report',
            builder: (c, s) => const ExitGuard(child: ShiftReportScreen()),
          ),
          GoRoute(
            path: 'audit-log',
            builder: (c, s) => const ExitGuard(child: AuditLogScreen()),
          ),
          GoRoute(
            path: 'expenses',
            builder: (c, s) => const ExitGuard(child: ExpensesScreen()),
          ),
          GoRoute(
            path: 'bookings',
            builder: (c, s) => const ExitGuard(child: BookingsScreen()),
            routes: [
              GoRoute(
                path: 'new',
                builder: (c, s) {
                  final roomId = s.uri.queryParameters['roomId'];
                  return ExitGuard(
                    child: BookingFormScreen(preselectedRoomId: roomId),
                  );
                },
              ),
            ],
          ),
          GoRoute(
            path: 'folio/:id',
            builder: (c, s) =>
                ExitGuard(child: FolioScreen(folioId: s.pathParameters['id']!)),
          ),
          GoRoute(
            path: 'scan-id',
            builder: (c, s) => const ExitGuard(child: ScanIdScreen()),
          ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
