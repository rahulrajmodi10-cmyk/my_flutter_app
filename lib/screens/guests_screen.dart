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
  int _version = 0;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _refresh() => setState(() => _version++);

  Future<List<Map<String, dynamic>>> _load() async {
    final db = ref.read(dbProvider);
    var builder = db.client.from('guest').select();
    final q = _query.trim();
    if (q.isNotEmpty) {
      builder = builder.or('name.ilike.*$q*,phone.ilike.*$q*');
    }
    final rows = await builder
        .order('created_at', ascending: false)
        .limit(500);
    return (rows as List).cast<Map<String, dynamic>>();
  }

  @override
  Widget build(BuildContext context) {
    final future = _load();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Guests'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        key: ValueKey<int>(_version),
        future: future,
        builder: (context, snap) {
          if (snap.hasError) {
            return AppErrorState(
              message: '${snap.error}',
              onRetry: _refresh,
            );
          }
          if (!snap.hasData) {
            return const AppLoading(label: 'Loading guests…');
          }
          final list = snap.data!;
          return RefreshIndicator(
            onRefresh: () async => _refresh(),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                  child: AppSearchField(
                    controller: _search,
                    hint: 'Search by name or phone',
                    onChanged: (v) {
                      setState(() {
                        _query = v;
                        _version++;
                      });
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                  child: Row(
                    children: [
                      Text(
                        '${list.length} guest${list.length == 1 ? '' : 's'}',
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
                  child: list.isEmpty
                      ? AppEmptyState(
                          icon: Icons.people_outline_rounded,
                          title: _query.trim().isEmpty ? 'No guests yet' : 'No matches',
                          message: _query.trim().isEmpty
                              ? 'Guests are added automatically when you create a booking.'
                              : 'Try a different name or phone number.',
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
                          itemCount: list.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (c, i) {
                            final g = list[i];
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
            ),
          );
        },
      ),
    );
  }
}
