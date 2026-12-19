import 'package:material_ui/material_ui.dart';

import '../providers/rooms_provider.dart';

Color statusColor(String status) => switch (status) {
      'available' => Colors.green,
      'occupied' => Colors.red,
      'cleaning' => Colors.orange,
      'maintenance' => Colors.grey,
      'blocked' => Colors.black54,
      _ => Colors.blueGrey,
    };

String statusLabel(String status) => switch (status) {
      'available' => 'Available',
      'occupied' => 'Occupied',
      'cleaning' => 'Cleaning',
      'maintenance' => 'Maintenance',
      'blocked' => 'Blocked',
      _ => status,
    };

class RoomCard extends StatelessWidget {
  final RoomWithCategory item;
  final VoidCallback onTap;

  const RoomCard({super.key, required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = statusColor(item.room.status);
    return Card(
      clipBehavior: Clip.antiAlias,
      elevation: item.room.status == 'occupied' ? 4 : 1,
      child: InkWell(
        onTap: onTap,
        child: Column(
          children: [
            Container(height: 6, color: color),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(item.room.number,
                          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 2),
                      Text(item.category.name,
                          style: const TextStyle(fontSize: 11, color: Colors.black54)),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(statusLabel(item.room.status).toUpperCase(),
                            style: TextStyle(
                                color: color, fontSize: 10, fontWeight: FontWeight.bold)),
                      ),
                      const SizedBox(height: 4),
                      Text('₹${item.price % 1 == 0 ? item.price.toStringAsFixed(0) : item.price.toStringAsFixed(2)}/night',
                          style: const TextStyle(fontSize: 10, color: Colors.black54)),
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
