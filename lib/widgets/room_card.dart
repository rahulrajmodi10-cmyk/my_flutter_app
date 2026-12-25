import 'package:material_ui/material_ui.dart';

import '../providers/rooms_provider.dart';
import '../theme/app_theme.dart';

Color statusColor(String status) => switch (status) {
  'available' => AppColors.success,
  'reserved' => const Color(0xFFB45309),
  'occupied' => AppColors.danger,
  'cleaning' => AppColors.cleaning,
  'maintenance' => const Color(0xFF6B7280),
  'blocked' => const Color(0xFF374151),
  _ => const Color(0xFF64748B),
};

String statusLabel(String status) => switch (status) {
  'available' => 'Available',
  'reserved' => 'Reserved',
  'occupied' => 'Occupied',
  'cleaning' => 'Cleaning',
  'maintenance' => 'Maintenance',
  'blocked' => 'Blocked',
  _ => status,
};

IconData statusIcon(String status) => switch (status) {
  'available' => Icons.check_circle_rounded,
  'reserved' => Icons.event_available_rounded,
  'occupied' => Icons.person_rounded,
  'cleaning' => Icons.cleaning_services_rounded,
  'maintenance' => Icons.build_rounded,
  'blocked' => Icons.block_rounded,
  _ => Icons.meeting_room_rounded,
};

class RoomCard extends StatelessWidget {
  final RoomWithCategory item;
  final VoidCallback onTap;

  /// True when the room has an upcoming ('booked') reservation even though
  /// its housekeeping status is still 'available'.
  final bool reserved;

  const RoomCard({
    super.key,
    required this.item,
    required this.onTap,
    this.reserved = false,
  });

  @override
  Widget build(BuildContext context) {
    final roomStatus = item.room.status;
    final effectiveStatus = roomStatus == 'available' && reserved
        ? 'reserved'
        : roomStatus;
    final color = statusColor(effectiveStatus);
    final price = item.price % 1 == 0
        ? item.price.toStringAsFixed(0)
        : item.price.toStringAsFixed(2);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          children: [
            Container(height: 5, color: color),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          statusIcon(effectiveStatus),
                          color: color,
                          size: 18,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        item.room.number,
                        style: const TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                          color: AppColors.navy,
                          height: 1.05,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.category.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          statusLabel(effectiveStatus).toUpperCase(),
                          style: TextStyle(
                            color: color,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '₹$price/night',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navyLight,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
