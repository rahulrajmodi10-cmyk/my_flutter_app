import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/auth_provider.dart';

class GuestsScreen extends ConsumerWidget {
  const GuestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(dbProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Guests')),
      body: FutureBuilder(
        future: db.client.from('guest').select().order('created_at', ascending: false).limit(100),
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(child: Text('Error loading guests: ${snap.error}'));
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final rows = (snap.data as List).cast<Map<String, dynamic>>();
          return ListView.builder(
            itemCount: rows.length,
            itemBuilder: (c, i) {
              final g = rows[i];
              return ListTile(
                leading: const CircleAvatar(child: Icon(Icons.person)),
                title: Text(g['name'] as String),
                subtitle: Text(
                    '${g['phone']}${g['id_type'] != null ? '  |  ${g['id_type']} ${g['id_number_masked'] ?? ''}' : ''}'),
              );
            },
          );
        },
      ),
      // No scan FAB here: scanned details are saved via the booking form
      // (Scan ID -> guest record). This screen is a read-only guest list.
    );
  }
}
