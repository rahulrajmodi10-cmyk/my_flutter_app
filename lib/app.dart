import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'providers/auth_provider.dart';
import 'screens/audit_log_screen.dart';
import 'screens/booking_form_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/extras_admin_screen.dart';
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
import 'screens/staff_admin_screen.dart';

class GphmsApp extends ConsumerWidget {
  const GphmsApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: 'gphms',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
        useMaterial3: true,
      ),
      routerConfig: router,
    );
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final authState = ref.watch(authStateProvider);

  return GoRouter(
    initialLocation: '/login',
    redirect: (context, state) {
      final loggedIn = authState.valueOrNull?.session != null;
      final goingToLogin = state.matchedLocation == '/login';
      if (!loggedIn && !goingToLogin) return '/login';
      if (loggedIn && goingToLogin) return '/dashboard';
      return null;
    },
    routes: [
      GoRoute(path: '/login', builder: (c, s) => const LoginScreen()),
      GoRoute(path: '/dashboard', builder: (c, s) => const DashboardScreen()),
      GoRoute(path: '/rooms', builder: (c, s) => const RoomBoardScreen()),
      GoRoute(path: '/rooms-admin', builder: (c, s) => const RoomsAdminScreen()),
      GoRoute(path: '/extras-admin', builder: (c, s) => const ExtrasAdminScreen()),
      GoRoute(path: '/staff-admin', builder: (c, s) => const StaffAdminScreen()),
      GoRoute(
        path: '/bookings/new',
        builder: (c, s) {
          final roomId = s.uri.queryParameters['roomId'];
          return BookingFormScreen(preselectedRoomId: roomId);
        },
      ),
      GoRoute(
        path: '/folio/:id',
        builder: (c, s) => FolioScreen(folioId: s.pathParameters['id']!),
      ),
      GoRoute(path: '/scan-id', builder: (c, s) => const ScanIdScreen()),
      GoRoute(path: '/guests', builder: (c, s) => const GuestsScreen()),
      GoRoute(
        path: '/guests/:id',
        builder: (c, s) => GuestDetailScreen(guestId: s.pathParameters['id']!),
      ),
      GoRoute(path: '/payments', builder: (c, s) => const PaymentsScreen()),
      GoRoute(path: '/reports', builder: (c, s) => const ReportsScreen()),
      GoRoute(path: '/audit-log', builder: (c, s) => const AuditLogScreen()),
      GoRoute(path: '/settings', builder: (c, s) => const SettingsScreen()),
    ],
  );
});
