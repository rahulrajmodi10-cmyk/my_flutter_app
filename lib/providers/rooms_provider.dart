import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/booking.dart';
import '../models/room.dart';
import 'auth_provider.dart';

/// Live room board — updates in realtime on every device.
final roomsProvider = StreamProvider<List<Room>>((ref) {
  return ref.watch(dbProvider).roomsStream();
});

final categoriesProvider = FutureProvider<List<RoomCategory>>((ref) {
  return ref.watch(dbProvider).roomCategories();
});

final extrasProvider = FutureProvider<List<ExtraItem>>((ref) {
  return ref.watch(dbProvider).extraItems();
});

final activeBookingsProvider = StreamProvider<List<Booking>>((ref) {
  return ref.watch(dbProvider).activeBookingsStream();
});

/// Total guests on record — shown on the dashboard.
final guestCountProvider = FutureProvider<int>((ref) {
  return ref.watch(dbProvider).guestCount();
});

/// Guests currently checked in — shown on the dashboard.
final inHouseCountProvider = FutureProvider<int>((ref) {
  return ref.watch(dbProvider).inHouseGuestCount();
});

const _fallbackCategory = RoomCategory(
  id: '',
  name: '—',
  basePrice: 0,
  sacCode: '996331',
  gstRate: 12,
);

/// Rooms joined with their category for display; re-emits on every realtime change.
final roomBoardProvider = StreamProvider<List<RoomWithCategory>>((ref) async* {
  final cats = await ref.watch(categoriesProvider.future);
  await for (final rooms in ref.watch(dbProvider).roomsStream()) {
    yield rooms
        .map((r) => RoomWithCategory(
              room: r,
              category: cats.isEmpty
                  ? _fallbackCategory
                  : cats.firstWhere((c) => c.id == r.categoryId,
                      orElse: () => cats.first),
            ))
        .toList();
  }
});

class RoomWithCategory {
  final Room room;
  final RoomCategory category;
  const RoomWithCategory({required this.room, required this.category});

  double get price => room.priceOverride ?? category.basePrice;
}
