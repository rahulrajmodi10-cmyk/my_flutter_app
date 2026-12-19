import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/auth_provider.dart';
import '../providers/rooms_provider.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final board = ref.watch(roomBoardProvider);
    final bookings = ref.watch(activeBookingsProvider);
    final staff = ref.watch(staffProvider);
    final guestCount = ref.watch(guestCountProvider);
    final inHouse = ref.watch(inHouseCountProvider);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final exit = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Exit gphms?'),
            content: const Text('Do you want to quit the app?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('No, stay')),
              ElevatedButton(onPressed: () => Navigator.pop(c, true), child: const Text('Yes, quit')),
            ],
          ),
        );
        if (exit == true) {
          if (kIsWeb) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Close the browser tab to exit gphms.')),
              );
            }
          } else {
            SystemNavigator.pop();
          }
        }
      },
      child: Scaffold(
      appBar: AppBar(
        title: const Text('gphms — Dashboard'),
        actions: [
          IconButton(onPressed: () => context.push('/settings'), icon: const Icon(Icons.settings)),
          IconButton(
            onPressed: () async {
              try {
                await ref.read(authControllerProvider).signOut();
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Sign-out failed: $e')),
                  );
                }
              }
            },
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: board.when(
        data: (rooms) {
          final occupied = rooms.where((r) => r.room.status == 'occupied').length;
          final today = DateTime.now();
          // Loading/error must not masquerade as "0 arrivals".
          final todaysIn = bookings.when(
            data: (list) =>
                '${list.where((b) => b.checkIn.year == today.year && b.checkIn.month == today.month && b.checkIn.day == today.day).length}',
            loading: () => '…',
            error: (_, _) => '!',
          );
          return GridView.count(
            crossAxisCount: 4,
            childAspectRatio: 0.78,
            padding: const EdgeInsets.all(16),
            children: [
              _StatCard('Rooms', '${rooms.length}', Icons.hotel, onTap: () => context.go('/rooms')),
              _StatCard('Occupied', '$occupied', Icons.bed, onTap: () => context.go('/rooms')),
              _StatCard('Occupancy', '${rooms.isEmpty ? 0 : (occupied / rooms.length * 100).toStringAsFixed(0)}%', Icons.pie_chart),
              _StatCard("Today's arrivals", '$todaysIn', Icons.flight_land),
              _StatCard('New booking', '+', Icons.add_box, onTap: () => context.push('/bookings/new')),
              _StatCard(
                'Guests',
                guestCount.asData?.value.toString() ?? '—',
                Icons.people,
                onTap: () => context.go('/guests'),
              ),
              _StatCard(
                'In house',
                inHouse.asData?.value.toString() ?? '—',
                Icons.hotel_class,
                onTap: () => context.go('/rooms'),
              ),
              _StatCard('Payments', '›', Icons.payments, onTap: () => context.go('/payments')),
              _StatCard('Reports', '📊', Icons.bar_chart, onTap: () => context.go('/reports')),
            ],
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
      ),
      bottomNavigationBar: staff.when(
        data: (s) => s == null ? null : Padding(
          padding: const EdgeInsets.all(8),
          child: Text('Signed in as ${s.name} (${s.role})', textAlign: TextAlign.center),
        ),
        loading: () => null,
        error: (_, _) => null,
      ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label, value;
  final IconData icon;
  final VoidCallback? onTap;
  const _StatCard(this.label, this.value, this.icon, {this.onTap});

  @override
  Widget build(BuildContext context) => Card(
        child: InkWell(
          onTap: onTap,
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 32),
                Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                Text(label),
              ]),
            ),
          ),
        ),
      );
}
