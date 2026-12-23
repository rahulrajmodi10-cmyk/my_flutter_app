import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/booking.dart';
import '../models/room.dart';
import 'auth_provider.dart';

/// Live room board — updates in realtime on every device.
final roomsProvider = StreamProvider<List<Room>>((ref) {
  return ref.watch(dbProvider).roomsStream();
});

// Realtime streams (not one-shot futures) so categories/extras added on
// another device appear live instead of only after an app restart.
final categoriesProvider = StreamProvider<List<RoomCategory>>((ref) {
  return ref.watch(dbProvider).roomCategoriesStream();
});

final extrasProvider = StreamProvider<List<ExtraItem>>((ref) {
  return ref.watch(dbProvider).extraItemsStream();
});

final activeBookingsProvider = StreamProvider<List<Booking>>((ref) {
  return ref.watch(dbProvider).activeBookingsStream();
});

/// Active bookings with room + guest details for the Bookings screen.
/// Re-fetches whenever the lightweight active-bookings stream emits.
final activeBookingDetailsProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
      ref.watch(activeBookingsProvider);
      return ref.watch(dbProvider).activeBookingsDetailed();
    });

/// Recently checked-out stays (newest first) — lets staff undo an accidental
/// check-out and reopen the folio for editing.
final recentCheckoutsProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
      ref.watch(activeBookingsProvider);
      return ref.watch(dbProvider).recentCheckouts();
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

/// Rooms joined with their category for display. Derived from the latest
/// rooms + categories streams, so it re-emits whenever either changes
/// (previously it snapshot categories once and opened a second rooms
/// subscription). Unknown categories fall back to the placeholder — never
/// to some other room's category (`cats.first` showed wrong names/prices).
final roomBoardProvider = Provider<AsyncValue<List<RoomWithCategory>>>((ref) {
  final rooms = ref.watch(roomsProvider);
  final cats = ref.watch(categoriesProvider);
  return rooms.when(
    data: (roomList) {
      final catList = cats.asData?.value ?? const <RoomCategory>[];
      return AsyncData<List<RoomWithCategory>>(
        roomList
            .map(
              (r) => RoomWithCategory(
                room: r,
                category: catList.firstWhere(
                  (c) => c.id == r.categoryId,
                  orElse: () => _fallbackCategory,
                ),
              ),
            )
            .toList(),
      );
    },
    error: (e, st) => AsyncError<List<RoomWithCategory>>(e, st),
    loading: () => const AsyncLoading<List<RoomWithCategory>>(),
  );
});

class RoomWithCategory {
  final Room room;
  final RoomCategory category;
  const RoomWithCategory({required this.room, required this.category});

  double get price => room.priceOverride ?? category.basePrice;
}
