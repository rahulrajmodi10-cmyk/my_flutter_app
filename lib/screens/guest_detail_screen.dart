import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/guest.dart';
import '../providers/auth_provider.dart';
import '../providers/time_format_provider.dart';
import '../utils/time_format.dart';
import '../theme/app_theme.dart';
import '../widgets/private_image.dart';
import '../widgets/ui_kit.dart';

/// Guest profile: contact details, GSTIN, ID verification and the private
/// photo / ID-document images (fetched with short-lived signed URLs).
class GuestDetailScreen extends ConsumerWidget {
  final String guestId;
  const GuestDetailScreen({super.key, required this.guestId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(dbProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Guest profile')),
      body: FutureBuilder<Guest>(
        future: db.client
            .from('guest')
            .select()
            .eq('id', guestId)
            .single()
            .then((row) => Guest.fromJson(row)),
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const AppLoading(label: 'Loading guest…');
          }
          if (snap.hasError) {
            return AppErrorState(message: 'Could not load guest:\n${snap.error}');
          }
          final g = snap.data!;
          final use24 = ref.watch(timeFormatProvider).asData?.value ?? false;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              // Profile header
              Container(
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
                      color: AppColors.navy.withValues(alpha: 0.22),
                      blurRadius: 18,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    PrivateImage(
                      bucket: 'guest-photos',
                      path: g.photoUrl,
                      fallback: CircleAvatar(
                        radius: 34,
                        backgroundColor: AppColors.gold,
                        child: Text(
                          g.name.isNotEmpty ? g.name[0].toUpperCase() : '?',
                          style: const TextStyle(
                            color: AppColors.navy,
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      size: 72,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            g.name,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              height: 1.15,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Row(
                            children: [
                              const Icon(Icons.phone_outlined,
                                  size: 14, color: Colors.white70),
                              const SizedBox(width: 5),
                              Text(
                                g.phone,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              if (g.idType != null)
                                StatusPill(
                                  label: 'ID verified',
                                  color: const Color(0xFF81C784),
                                  icon: Icons.verified_rounded,
                                ),
                              if (g.gstin != null)
                                const StatusPill(
                                  label: 'GST guest',
                                  color: AppColors.gold,
                                  icon: Icons.business_outlined,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _ProfileCard(
                title: 'Contact',
                icon: Icons.contact_mail_outlined,
                rows: [
                  _DetailRow(
                    icon: Icons.mail_outline_rounded,
                    label: 'Email',
                    value: g.email ?? '—',
                  ),
                  _DetailRow(
                    icon: Icons.location_on_outlined,
                    label: 'Address',
                    value: g.address ?? '—',
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _ProfileCard(
                title: 'Tax details',
                icon: Icons.receipt_long_outlined,
                rows: [
                  _DetailRow(
                    icon: Icons.map_outlined,
                    label: 'GST state',
                    value: g.stateCode ?? '—',
                  ),
                  _DetailRow(
                    icon: Icons.business_outlined,
                    label: 'Guest GSTIN',
                    value: g.gstin ?? '—',
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _ProfileCard(
                title: 'Identity & consent',
                icon: Icons.verified_user_outlined,
                rows: [
                  _DetailRow(
                    icon: Icons.credit_card_outlined,
                    label: 'ID type',
                    value: g.idType == null
                        ? '—'
                        : g.idType![0].toUpperCase() +
                            g.idType!.substring(1),
                  ),
                  _DetailRow(
                    icon: Icons.pin_outlined,
                    label: 'ID number (masked)',
                    value: g.idNumberMasked ?? '—',
                  ),
                  _DetailRow(
                    icon: Icons.event_available_outlined,
                    label: 'Consent recorded',
                    value: g.consentAt == null
                        ? '—'
                        : TimeFormat.format(g.consentAt!, use24: use24),
                  ),
                ],
              ),
              if (g.idImageUrl != null) ...[
                const SizedBox(height: 14),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.image_outlined,
                                size: 18, color: AppColors.navy),
                            SizedBox(width: 8),
                            Text(
                              'ID document',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: AppColors.navy,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: PrivateImage(
                            bucket: 'id-docs',
                            path: g.idImageUrl,
                            fallback: const Padding(
                              padding: EdgeInsets.all(24),
                              child: Center(child: Text('ID image unavailable')),
                            ),
                            fit: BoxFit.contain,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _ProfileCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<Widget> rows;

  const _ProfileCard({
    required this.title,
    required this.icon,
    required this.rows,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: AppColors.goldSoft,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(icon, size: 16, color: AppColors.navy),
                ),
                const SizedBox(width: 9),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.navy,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...rows,
          ],
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: AppColors.textMuted),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.navy,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
