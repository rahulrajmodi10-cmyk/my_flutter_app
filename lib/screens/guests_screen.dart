import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/guest.dart';
import '../providers/auth_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/private_image.dart';
import '../widgets/ui_kit.dart';

class GuestsScreen extends ConsumerStatefulWidget {
  const GuestsScreen({super.key});

  @override
  ConsumerState<GuestsScreen> createState() => _GuestsScreenState();
}

class _GuestsScreenState extends ConsumerState<GuestsScreen> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(dbProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Guests')),
      body: FutureBuilder(
        future: db.client
            .from('guest')
            .select()
            .order('created_at', ascending: false)
            .limit(100),
        builder: (context, snap) {
          if (snap.hasError) {
            return AppErrorState(message: '${snap.error}');
          }
          if (!snap.hasData) {
            return const AppLoading(label: 'Loading guests…');
          }
          final rows = (snap.data as List).cast<Map<String, dynamic>>();
          final q = _query.trim().toLowerCase();
          final filtered = q.isEmpty
              ? rows
              : rows.where((g) {
                  final name = (g['name'] ?? '').toString().toLowerCase();
                  final phone = (g['phone'] ?? '').toString().toLowerCase();
                  return name.contains(q) || phone.contains(q);
                }).toList();
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: TextField(
                  controller: _search,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: 'Search by name or phone',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            onPressed: () {
                              _search.clear();
                              setState(() => _query = '');
                            },
                            icon: const Icon(Icons.close_rounded, size: 18),
                          ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                child: Row(
                  children: [
                    Text(
                      '${filtered.length} guest${filtered.length == 1 ? '' : 's'}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: filtered.isEmpty
                    ? AppEmptyState(
                        icon: Icons.people_outline_rounded,
                        title: rows.isEmpty ? 'No guests yet' : 'No matches',
                        message: rows.isEmpty
                            ? 'Guests are added automatically when you create a booking.'
                            : 'Try a different name or phone number.',
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (c, i) {
                          final g = filtered[i];
                          final name = (g['name'] ?? 'Guest').toString();
                          return Card(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(18),
                              onTap: () => context.push('/dashboard/guests/${g['id']}'),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Row(
                                  children: [
                                    PrivateImage(
                                      bucket: 'guest-photos',
                                      path: g['photo_url'] as String?,
                                      size: 46,
                                      fallback: CircleAvatar(
                                        radius: 23,
                                        backgroundColor: AppColors.goldSoft,
                                        child: Text(
                                          name.isNotEmpty
                                              ? name[0].toUpperCase()
                                              : '?',
                                          style: const TextStyle(
                                            color: AppColors.navy,
                                            fontWeight: FontWeight.w800,
                                            fontSize: 17,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            name,
                                            style: const TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.navy,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          const SizedBox(height: 3),
                                          Row(
                                            children: [
                                              const Icon(
                                                Icons.phone_outlined,
                                                size: 13,
                                                color: AppColors.textMuted,
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                '${g['phone'] ?? '—'}',
                                                style: const TextStyle(
                                                  fontSize: 12.5,
                                                  color: AppColors.textMuted,
                                                ),
                                              ),
                                            ],
                                          ),
                                          if (g['id_type'] != null) ...[
                                            const SizedBox(height: 7),
                                            StatusPill(
                                              // Mask at display too: this list
                                              // reads raw rows, and legacy rows
                                              // may hold a full ID number.
                                              label:
                                                  '${(g['id_type'] as String).toUpperCase()}${g['id_number_masked'] != null ? ' ${Guest.maskIdNumber(g['id_number_masked'] as String)}' : ''}',
                                              color: AppColors.info,
                                              icon: Icons.badge_outlined,
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const Icon(
                                      Icons.chevron_right_rounded,
                                      color: AppColors.textMuted,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
      // No scan FAB here: scanned details are saved via the booking form
      // (Scan ID -> guest record). This screen is a read-only guest list.
    );
  }
}
