import 'package:flutter_test/flutter_test.dart';
import 'package:stock_chart_flutter/src/exchange_calendar.dart';
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';
import 'package:stock_chart_flutter/src/tencent_regular_session.dart';

TencentMinutePoint _point(int day, int minute,
        {double price = 1.2,
        double? shares = 150103184,
        double? turnover,
        double? volume = 0}) =>
    TencentMinutePoint(
      time: DateTime.utc(2026, 12, day, minute ~/ 60, minute % 60),
      value: price,
      priceDecimals: 3,
      cumulativeVolume: shares,
      cumulativeTurnover: turnover,
      volume: volume,
    );

TencentSnapshot _snapshot(
        {int day = 24,
        int minute = 0,
        double price = 1.2,
        double shares = 150103184}) =>
    TencentSnapshot(
      name: 'Cellectar Biosciences',
      code: 'CLRB.OQ',
      time: DateTime.utc(2026, 12, day, 13, minute, 1),
      last: price,
      volume: shares,
      currency: 'USD',
      decimals: 3,
      delayed: true,
    );

void main() {
  final clrb = [
    _point(24, 779, price: 1.172, shares: 143694866),
    _point(24, 780, price: 1.185, shares: 143964716, volume: 269850),
    _point(24, 781, volume: 6138468),
    for (int i = 782; i <= 960; i++) _point(24, i),
  ];

  test('CLRB folds a verified closing cross without changing provider data',
      () {
    final visible = regularEquityMinutes(clrb, TencentMarket.us, _snapshot());
    expect(visible, hasLength(2));
    final close = visible.last as TencentMinutePoint;
    expect(close.time, DateTime.utc(2026, 12, 24, 13));
    expect(close.value, 1.2);
    expect(close.priceDecimals, 3);
    expect(close.volume, 6408318);
    expect(close.cumulativeVolume, 150103184);
    expect(clrb, hasLength(182));
    expect(clrb.last.time.hour, 16);
    expect(clrb[1].value, 1.185);
    expect(clrb[2].volume, 6138468);
  });

  test('A missing or conflicting snapshot cannot move the 13:01 print', () {
    for (final snapshot in [
      null,
      _snapshot(day: 23),
      _snapshot(minute: 1),
      _snapshot(price: 1.21),
      _snapshot(shares: 150103183),
    ]) {
      final visible = regularEquityMinutes(clrb, TencentMarket.us, snapshot);
      expect(visible, hasLength(3));
      expect(visible.last, same(clrb[2]));
    }
  });

  test('Five days keep quiet full sessions on both sides of Christmas Eve', () {
    final normal = [
      for (final day in [21, 22, 23, 28])
        for (int i = 780; i <= 960; i++) _point(day, i),
    ];
    expect(regularEquityMinutes(normal, TencentMarket.us, null), same(normal));
    final before = normal.take(3 * 181), after = normal.skip(3 * 181);
    final days = [...before, ...clrb, ...after];
    final visible = regularEquityMinutes(days, TencentMarket.us, _snapshot());
    expect(visible, [...before, clrb.first, _point(24, 780), ...after]);
  });

  for (final (market, close) in [
    (TencentMarket.hongKong, 720),
    (TencentMarket.uk, 750),
  ]) {
    test('${market.name} preserves auction prints and changed turnover', () {
      final raw = [
        _point(24, close, price: 1.18, shares: 100, turnover: 118),
        _point(24, close + 1, price: 1.18, shares: 100, turnover: 118),
        _point(24, close + 8, shares: 110, turnover: 130, volume: 10),
        _point(24, close + 9, shares: 110, turnover: 131),
        _point(24, close + 10, shares: 110, turnover: 131),
      ];
      final visible = regularEquityMinutes(raw, market, null);
      expect(visible, raw.take(4));
      expect(visible[2], same(raw[2]));
      expect(visible.last, same(raw[3]));
      final unknown = [
        _point(24, close, shares: null),
        _point(24, close + 1, shares: null)
      ];
      expect(regularEquityMinutes(unknown, market, null), same(unknown));
    });
  }

  test('Session dates follow the exchange clock across holidays and DST', () {
    final winter = DateTime.parse('2026-12-25T02:00:00+08:00');
    expect(
        lastCompletedSession('us', winter.subtract(const Duration(seconds: 1))),
        DateTime.utc(2026, 12, 23));
    expect(lastCompletedSession('us', winter), DateTime.utc(2026, 12, 24));
    final monday = DateTime.utc(2026, 12, 28, 12);
    expect(lastCompletedSession('us', monday), DateTime.utc(2026, 12, 24));
    expect(lastCompletedSession('uk', monday), DateTime.utc(2026, 12, 24));
    expect(
        lastCompletedSession('hongKong', monday), DateTime.utc(2026, 12, 28));
    expect(lastCompletedSession('mainland', DateTime.utc(2026, 2, 23, 15)),
        DateTime.utc(2026, 2, 13));
    expect(lastCompletedSession('us', DateTime.utc(2026, 7, 6, 20)),
        DateTime.utc(2026, 7, 6));
  });
}
