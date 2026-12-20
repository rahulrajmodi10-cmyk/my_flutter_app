import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Shared 12-hour / 24-hour time preference plus a consistent formatter.
class TimeFormat {
  static const prefKey = 'time_format_24h';

  static Future<bool> is24Hours() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(prefKey) ?? false;
  }

  static Future<void> set24Hours(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(prefKey, value);
  }

  static String format(DateTime dt, {required bool use24}) =>
      DateFormat(use24 ? 'dd-MM-yyyy HH:mm' : 'dd-MM-yyyy hh:mm a')
          .format(dt.toLocal());

  static String time(DateTime dt, {required bool use24}) =>
      DateFormat(use24 ? 'HH:mm' : 'hh:mm a')
          .format(dt.toLocal());
}
