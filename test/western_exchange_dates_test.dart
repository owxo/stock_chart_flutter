import 'package:flutter_test/flutter_test.dart';
import 'package:stock_chart_flutter/src/western_exchange_dates.dart';

void main() {
  // Explicit weekday exceptions in MMDD form. Check every other day too,
  // including the normal sessions before observed Independence Day holidays.
  void check(String market, int year, Set<int> closed, Set<int> early) {
    test('$market regular session calendar for $year', () {
      final normalClose = market == 'us' ? 960 : 990;
      final earlyClose = market == 'us' ? 780 : 750;
      for (var date = DateTime.utc(year, 1, 1, 18);
          date.year == year;
          date = date.add(const Duration(days: 1))) {
        final key = date.month * 100 + date.day;
        final expected = date.weekday > 5 || closed.contains(key)
            ? null
            : early.contains(key)
                ? earlyClose
                : normalClose;
        expect(westernExchangeClose(market, date), expected, reason: '$date');
      }
    });
  }

  check('us', 2024, {101, 115, 219, 329, 527, 619, 704, 902, 1128, 1225},
      {703, 1129, 1224});
  check('us', 2025, {101, 109, 120, 217, 418, 526, 619, 704, 901, 1127, 1225},
      {703, 1128, 1224});
  check('us', 2026, {101, 119, 216, 403, 525, 619, 703, 907, 1126, 1225},
      {1127, 1224});
  check(
      'us', 2027, {101, 118, 215, 326, 531, 618, 705, 906, 1125, 1224}, {1126});
  check(
      'us', 2028, {117, 221, 414, 529, 619, 704, 904, 1123, 1225}, {703, 1124});

  check('uk', 2024, {101, 329, 401, 506, 527, 826, 1225, 1226}, {1224, 1231});
  check('uk', 2025, {101, 418, 421, 505, 526, 825, 1225, 1226}, {1224, 1231});
  check('uk', 2026, {101, 403, 406, 504, 525, 831, 1225, 1228}, {1224, 1231});
  check('uk', 2027, {101, 326, 329, 503, 531, 830, 1227, 1228}, {1224, 1231});
  check('uk', 2028, {103, 414, 417, 501, 529, 828, 1225, 1226}, {1222, 1229});

  test('Exchange holidays and moved holidays differ across markets', () {
    expect(westernExchangeClose('uk', DateTime(2022, 5, 30)), 990);
    expect(westernExchangeClose('uk', DateTime(2022, 6, 2)), isNull);
    expect(westernExchangeClose('uk', DateTime(2023, 5, 8)), isNull);
    expect(westernExchangeClose('us', DateTime(2023, 5, 8)), 960);
    expect(westernExchangeClose('us', DateTime(2021, 12, 31)), 960);
    expect(westernExchangeClose('us', DateTime(2023, 1, 2)), isNull);
  });

  test('The two exchange clocks cross daylight boundaries independently', () {
    for (final (market, boundary, before, after) in [
      ('us', DateTime.utc(2026, 3, 8, 7), -5, -4),
      ('us', DateTime.utc(2026, 11, 1, 6), -4, -5),
      ('uk', DateTime.utc(2026, 3, 29, 1), 0, 1),
      ('uk', DateTime.utc(2026, 10, 25, 1), 1, 0),
    ]) {
      final previous = boundary.subtract(const Duration(seconds: 1));
      expect(westernExchangeTime(market, previous.toLocal()),
          previous.add(Duration(hours: before)));
      expect(westernExchangeTime(market, boundary),
          boundary.add(Duration(hours: after)));
    }
    final instant = DateTime.parse('2026-12-25T02:00:01+08:00');
    expect(westernExchangeTime('us', instant),
        DateTime.utc(2026, 12, 24, 13, 0, 1));
  });
}
