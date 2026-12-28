import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/auth_provider.dart';
import '../providers/property_provider.dart';
import '../providers/rooms_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/ui_kit.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final board = ref.watch(roomBoardProvider);
    final bookings = ref.watch(activeBookingsProvider);
    final staff = ref.watch(staffProvider);
    final guestCount = ref.watch(guestCountProvider);
    final inHouse = ref.watch(inHouseCountProvider);

    final propertyName = ref.watch(propertyNameProvider).asData?.value;
    final staffData = staff.asData?.value;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              propertyName ?? 'Golden Palace',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: Colors.white,
                letterSpacing: 0.1,
              ),
            ),
            Text(
              'Hotel Management',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: Colors.white70,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Settings',
            onPressed: () => context.push('/dashboard/settings'),
            icon: const Icon(Icons.settings_outlined),
          ),
          IconButton(
            tooltip: 'Sign out',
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
            icon: const Icon(Icons.logout_rounded),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(roomBoardProvider);
          ref.invalidate(activeBookingsProvider);
          ref.invalidate(guestCountProvider);
          ref.invalidate(inHouseCountProvider);
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            _WelcomeCard(
              name: staffData?.name ?? 'Team',
              role: staffData?.role ?? '',
            ),
            const SizedBox(height: 22),
            const SectionHeader(
              title: 'Overview',
              subtitle: 'Live snapshot of your property',
            ),
            const SizedBox(height: 12),
            board.when(
              data: (rooms) {
                final occupied = rooms
                    .where((r) => r.room.status == 'occupied')
                    .length;
                final available = rooms
                    .where((r) => r.room.status == 'available')
                    .length;
                final cleaning = rooms
                    .where((r) => r.room.status == 'cleaning')
                    .length;
                final today = DateTime.now();
                final todaysIn = bookings.when(
                  data: (list) => list
                      .where(
                        (b) =>
                            b.checkIn.year == today.year &&
                            b.checkIn.month == today.month &&
                            b.checkIn.day == today.day,
                      )
                      .length
                      .toString(),
                  loading: () => '…',
                  error: (_, _) => '!',
                );

                return LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth;
                    final columns = width >= 900 ? 4 : (width >= 620 ? 3 : 2);
                    return GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: 8,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                        mainAxisExtent: 120,
                      ),
                      itemBuilder: (context, i) {
                        final cards = [
                          _DashboardStat(
                            label: 'Total rooms',
                            value: '${rooms.length}',
                            icon: Icons.meeting_room_outlined,
                            accent: AppColors.navy,
                            onTap: () => context.push('/dashboard/rooms'),
                          ),
                          _DashboardStat(
                            label: 'Occupied',
                            value: '$occupied',
                            icon: Icons.bed_outlined,
                            accent: AppColors.danger,
                            onTap: () => context.push('/dashboard/rooms'),
                          ),
                          _DashboardStat(
                            label: 'Available',
                            value: '$available',
                            icon: Icons.check_circle_outline,
                            accent: AppColors.success,
                            onTap: () => context.push('/dashboard/rooms'),
                          ),
                          _DashboardStat(
                            label: 'Occupancy',
                            value: rooms.isEmpty
                                ? '0%'
                                : '${(occupied / rooms.length * 100).toStringAsFixed(0)}%',
                            icon: Icons.pie_chart_outline,
                            accent: AppColors.info,
                          ),
                          _DashboardStat(
                            label: 'Cleaning',
                            value: '$cleaning',
                            icon: Icons.cleaning_services_outlined,
                            accent: AppColors.cleaning,
                            onTap: () => context.push('/dashboard/rooms'),
                          ),
                          _DashboardStat(
                            label: "Today's arrivals",
                            value: todaysIn,
                            icon: Icons.flight_land_rounded,
                            accent: AppColors.goldInk,
                            onTap: () => context.push('/dashboard/bookings'),
                          ),
                          _DashboardStat(
                            label: 'Guests',
                            value: guestCount.asData?.value.toString() ?? '—',
                            icon: Icons.people_outline,
                            accent: AppColors.navyLight,
                            onTap: () => context.push('/dashboard/guests'),
                          ),
                          _DashboardStat(
                            label: 'In house',
                            value: inHouse.asData?.value.toString() ?? '—',
                            icon: Icons.hotel_class_outlined,
                            accent: AppColors.success,
                            onTap: () => context.push('/dashboard/rooms'),
                          ),
                        ];
                        return cards[i];
                      },
                    );
                  },
                );
              },
              loading: () => const SizedBox(
                height: 220,
                child: AppLoading(label: 'Loading room board…'),
              ),
              error: (e, _) => AppErrorState(
                message: '$e',
                onRetry: () => ref.invalidate(roomBoardProvider),
              ),
            ),
            const SizedBox(height: 24),
            const SectionHeader(
              title: 'Quick actions',
              subtitle: 'Jump straight to the task you need',
            ),
            const SizedBox(height: 12),
            _QuickActions(
              isAdmin: staffData?.isAdmin ?? false,
              onNewBooking: () => context.push('/dashboard/bookings/new'),
              onBookings: () => context.push('/dashboard/bookings'),
              onRooms: () => context.push('/dashboard/rooms'),
              onGuests: () => context.push('/dashboard/guests'),
              onPayments: () => context.push('/dashboard/payments'),
              onExpenses: () => context.push('/dashboard/expenses'),
              onDayBook: () => context.push('/dashboard/day-book'),
              onShiftReport: () => context.push('/dashboard/shift-report'),
              onReports: () => context.push('/dashboard/reports'),
              onSettings: () => context.push('/dashboard/settings'),
            ),
          ],
        ),
      ),
    );
  }
}

class _WelcomeCard extends StatelessWidget {
  final String name;
  final String role;

  const _WelcomeCard({required this.name, required this.role});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final dateLabel = DateFormat('EEEE, d MMMM yyyy').format(now);
    final roleLabel = role.isEmpty
        ? ''
        : role[0].toUpperCase() + role.substring(1).toLowerCase();

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.navy, AppColors.navyLight],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: AppColors.navy.withValues(alpha: 0.25),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Welcome back',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 23,
                    fontWeight: FontWeight.w800,
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (roleLabel.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.gold.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: AppColors.gold.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Text(
                          roleLabel,
                          style: const TextStyle(
                            color: AppColors.gold,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                    Text(
                      dateLabel,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: AppColors.gold,
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(Icons.hotel, color: AppColors.navy, size: 30),
          ),
        ],
      ),
    );
  }
}

class _DashboardStat extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color accent;
  final VoidCallback? onTap;

  const _DashboardStat({
    required this.label,
    required this.value,
    required this.icon,
    required this.accent,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: accent, size: 20),
              ),
              const Spacer(),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  color: AppColors.navy,
                  height: 1.05,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textMuted,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickActions extends StatelessWidget {
  final bool isAdmin;
  final VoidCallback onNewBooking;
  final VoidCallback onBookings;
  final VoidCallback onRooms;
  final VoidCallback onGuests;
  final VoidCallback onPayments;
  final VoidCallback onExpenses;
  final VoidCallback onDayBook;
  final VoidCallback onShiftReport;
  final VoidCallback onReports;
  final VoidCallback onSettings;

  const _QuickActions({
    required this.isAdmin,
    required this.onNewBooking,
    required this.onBookings,
    required this.onRooms,
    required this.onGuests,
    required this.onPayments,
    required this.onExpenses,
    required this.onDayBook,
    required this.onShiftReport,
    required this.onReports,
    required this.onSettings,
  });

  @override
  Widget build(BuildContext context) {
    final actions = [
      _QuickAction(
        label: 'New booking',
        icon: Icons.add_box_outlined,
        color: AppColors.goldInk,
        onTap: onNewBooking,
      ),
      _QuickAction(
        label: 'Bookings',
        icon: Icons.event_note_rounded,
        color: AppColors.warning,
        onTap: onBookings,
      ),
      _QuickAction(
        label: 'Room board',
        icon: Icons.grid_view_rounded,
        color: AppColors.info,
        onTap: onRooms,
      ),
      _QuickAction(
        label: 'Guests',
        icon: Icons.people_outline,
        color: AppColors.success,
        onTap: onGuests,
      ),
      _QuickAction(
        label: 'Payments',
        icon: Icons.payments_outlined,
        color: AppColors.cleaning,
        onTap: onPayments,
      ),
      _QuickAction(
        label: 'Expenses',
        icon: Icons.receipt_long_outlined,
        color: AppColors.navyLight,
        onTap: onExpenses,
      ),
      _QuickAction(
        label: 'Day book',
        icon: Icons.menu_book_rounded,
        color: AppColors.goldInk,
        onTap: onDayBook,
      ),
      _QuickAction(
        label: '12-hour report',
        icon: Icons.timelapse_rounded,
        color: AppColors.info,
        onTap: onShiftReport,
      ),
      _QuickAction(
        label: 'Reports',
        icon: Icons.bar_chart_rounded,
        color: AppColors.navyLight,
        onTap: onReports,
      ),
      if (isAdmin)
        _QuickAction(
          label: 'Settings',
          icon: Icons.settings_outlined,
          color: AppColors.navy,
          onTap: onSettings,
        ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = width >= 940 ? 3 : (width >= 620 ? 2 : 1);
        final itemWidth = (width - (columns - 1) * 12) / columns;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final action in actions)
              SizedBox(
                width: itemWidth,
                child: Card(
                  child: InkWell(
                    onTap: action.onTap,
                    borderRadius: BorderRadius.circular(18),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: action.color.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(13),
                            ),
                            child: Icon(
                              action.icon,
                              color: action.color,
                              size: 22,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              action.label,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                              ),
                            ),
                          ),
                          const Icon(
                            Icons.chevron_right_rounded,
                            color: AppColors.textMuted,
                            size: 20,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _QuickAction {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _QuickAction({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });
}
