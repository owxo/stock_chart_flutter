import 'package:flutter_test/flutter_test.dart';
import 'package:stock_chart_flutter/src/asian_exchange_dates.dart';

void main() {
  for (final market in ['mainland', 'beijing', 'hongKong', 'japan', 'korea']) {
    test('$market skips weekends and New Year across calendar years', () {
      expect(asianExchangeClose(market, DateTime.utc(2026, 12, 26)), isNull);
      expect(asianExchangeClose(market, DateTime.utc(2027, 1, 1)), isNull);
      expect(asianExchangeClose(market, DateTime.utc(2027, 1, 3)), isNull);
      expect(asianExchangeClose(market, DateTime.utc(2027, 1, 4)), isNotNull);
    });
  }

  test('Mainland and Beijing follow exchange holidays, not office workdays',
      () {
    for (final market in ['mainland', 'beijing']) {
      expect(asianExchangeClose(market, DateTime(2025, 2, 4)), isNull);
      expect(asianExchangeClose(market, DateTime(2025, 2, 5)), 900);
      expect(asianExchangeClose(market, DateTime(2026, 2, 14)), isNull);
      expect(asianExchangeClose(market, DateTime(2026, 2, 23)), isNull);
      expect(asianExchangeClose(market, DateTime(2026, 2, 24)), 900);
      expect(asianExchangeClose(market, DateTime(2026, 12, 25)), 900);
      expect(asianExchangeClose(market, DateTime(2027, 10, 7)), isNull);
      expect(asianExchangeClose(market, DateTime(2027, 10, 8)), 900);
    }
  });

  test('SEHK closes at noon on the three eves and skips observed holidays', () {
    for (final (year, month, day) in [
      (2024, 2, 9),
      (2025, 1, 28),
      (2026, 2, 16),
      (2027, 2, 5),
    ]) {
      expect(
          asianExchangeClose('hongKong', DateTime.utc(year, month, day)), 720);
      expect(asianExchangeClose('hongKong', DateTime(year, 12, 24)), 720);
      expect(asianExchangeClose('hongKong', DateTime(year, 12, 31)), 720);
    }
    expect(asianExchangeClose('hongKong', DateTime(2024, 9, 6)), isNull);
    expect(asianExchangeClose('hongKong', DateTime(2026, 4, 7)), isNull);
    expect(asianExchangeClose('hongKong', DateTime(2026, 4, 8)), 960);
    expect(asianExchangeClose('hongKong', DateTime(2026, 12, 25)), isNull);
    expect(asianExchangeClose('hongKong', DateTime(2026, 12, 28)), 960);
    expect(asianExchangeClose('hongKong', DateTime(2027, 12, 27)), isNull);
  });

  test('Tokyo follows the extended session and bridge holidays', () {
    expect(asianExchangeClose('japan', DateTime(2024, 11, 1)), 900);
    expect(asianExchangeClose('japan', DateTime(2024, 11, 4)), isNull);
    expect(asianExchangeClose('japan', DateTime(2024, 11, 5)), 930);
    expect(asianExchangeClose('japan', DateTime(2026, 9, 22)), isNull);
    expect(asianExchangeClose('japan', DateTime(2026, 12, 25)), 930);
    expect(asianExchangeClose('japan', DateTime(2027, 3, 22)), isNull);
    expect(asianExchangeClose('japan', DateTime(2027, 5, 6)), 930);
    expect(asianExchangeClose('japan', DateTime(2026, 5, 6)), isNull);
    expect(asianExchangeClose('japan', DateTime(2028, 7, 17)), isNull);
  });

  test('KRX recognises exceptional closures, substitute days and exam hours',
      () {
    expect(asianExchangeClose('korea', DateTime(2025, 7, 17)), 930);
    expect(asianExchangeClose('korea', DateTime(2026, 6, 3)), isNull);
    expect(asianExchangeClose('korea', DateTime(2026, 7, 17)), isNull);
    expect(asianExchangeClose('korea', DateTime(2026, 11, 19)), 990);
    expect(asianExchangeClose('korea', DateTime(2026, 11, 20)), 930);
    expect(asianExchangeClose('korea', DateTime(2027, 7, 19)), isNull);
    expect(asianExchangeClose('korea', DateTime(2028, 12, 29)), isNull);
  });
}
