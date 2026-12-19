import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../models/guest.dart';
import '../providers/auth_provider.dart';
import '../widgets/private_image.dart';

/// Guest profile: contact details, GSTIN, ID verification and the private
/// photo / ID-document images (fetched with short-lived signed URLs).
class GuestDetailScreen extends ConsumerWidget {
  final String guestId;
  const GuestDetailScreen({super.key, required this.guestId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(dbProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Guest')),
      body: FutureBuilder<Guest>(
        future: db.client
            .from('guest')
            .select()
            .eq('id', guestId)
            .single()
            .then((row) => Guest.fromJson(row)),
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('Could not load guest:\n${snap.error}'),
              ),
            );
          }
          final g = snap.data!;
          final fmt = DateFormat('dd-MM-yyyy HH:mm');
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Center(
                child: PrivateImage(
                  bucket: 'guest-photos',
                  path: g.photoUrl,
                  fallback: const CircleAvatar(
                    radius: 40,
                    child: Icon(Icons.person, size: 40),
                  ),
                  size: 96,
                ),
              ),
              const SizedBox(height: 16),
              Text(g.name,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 4),
              Text(g.phone,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium),
              const SizedBox(height: 20),
              _row('Email', g.email ?? '—'),
              _row('Address', g.address ?? '—'),
              _row('GST state', g.stateCode ?? '—'),
              _row('Guest GSTIN', g.gstin ?? '—'),
              const Divider(height: 28),
              _row('ID type', g.idType ?? '—'),
              _row('ID number (masked)', g.idNumberMasked ?? '—'),
              _row(
                'Consent recorded',
                g.consentAt == null ? '—' : fmt.format(g.consentAt!.toLocal()),
              ),
              if (g.idImageUrl != null) ...[
                const Divider(height: 28),
                Text('ID document',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                PrivateImage(
                  bucket: 'id-docs',
                  path: g.idImageUrl,
                  fallback: const Text('ID image unavailable'),
                  fit: BoxFit.contain,
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 150,
              child: Text(label,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            Expanded(child: Text(value)),
          ],
        ),
      );
}
