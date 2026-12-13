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

/// Rooms joined with their category for display.
final roomBoardProvider = StreamProvider<List<RoomWithCategory>>((ref) {
  final rooms = ref.watch(roomsProvider);
  final cats = ref.watch(categoriesProvider);
  return rooms.asyncExpand((roomList) async* {
    final catList = cats.asData?.value ?? await ref.read(categoriesProvider.future);
    yield roomList
        .map((r) => RoomWithCategory(
              room: r,
              category: catList.firstWhere(
                (c) => c.id == r.categoryId,
                orElse: () => catList.first,
              ),
            ))
        .toList();
  });
});

class RoomWithCategory {
  final Room room;
  final RoomCategory category;
  const RoomWithCategory({required this.room, required this.category});

  double get price => room.priceOverride ?? category.basePrice;
}
