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

class RoomCard extends StatelessWidget {
  final RoomWithCategory item;
  final VoidCallback onTap;

  const RoomCard({super.key, required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = statusColor(item.room.status);
    return Card(
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(item.room.number,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            Text(item.category.name,
                style: const TextStyle(fontSize: 11),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(item.room.status.toUpperCase(),
                  style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.bold)),
            ),
            Text('₹${item.price % 1 == 0 ? item.price.toStringAsFixed(0) : item.price.toStringAsFixed(2)}/night',
                style: const TextStyle(fontSize: 10, color: Colors.black54)),
          ],
        ),
      ),
    );
  }
}
