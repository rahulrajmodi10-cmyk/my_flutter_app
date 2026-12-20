import 'package:flutter_test/flutter_test.dart';
import 'package:gphms/utils/time_format.dart';

void main() {
  final dt = DateTime(2026, 12, 20, 17, 30);

  test('24h format uses 24-hour time and AM/PM-free rendering', () {
    final out = TimeFormat.format(dt, use24: true);
    expect(out, contains('17:30'));
    expect(out, isNot(contains('PM')));
  });

  test('12h format adds AM/PM and keeps the hour in 1..12', () {
    final out = TimeFormat.format(dt, use24: false);
    expect(out, contains('05:30'));
    expect(out, contains('PM'));
  });
}
