import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../utils/time_format.dart';

/// Whether the app should show times in 24-hour (true) or 12-hour (false).
final timeFormatProvider = FutureProvider<bool>((ref) => TimeFormat.is24Hours());

class TimeFormatController {
  final Ref _ref;

  TimeFormatController(this._ref);

  Future<void> set24Hours(bool use24) async {
    await TimeFormat.set24Hours(use24);
    _ref.invalidate(timeFormatProvider);
  }
}

final timeFormatControllerProvider =
    Provider<TimeFormatController>((ref) => TimeFormatController(ref));
