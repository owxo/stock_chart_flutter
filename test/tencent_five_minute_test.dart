import 'package:flutter_test/flutter_test.dart';
import 'package:stock_chart_flutter/src/tencent_five_minute.dart';
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';

TencentMinutePoint _point(
  int hhmm, {
  int day = 25,
  double price = 12.08,
  double? volume = 1,
  bool corrected = false,
  bool revised = false,
  bool withheld = false,
}) =>
    TencentMinutePoint(
      time: DateTime(2026, 12, day, hhmm ~/ 100, hhmm % 100),
      value: price,
      volume: volume,
      volumeCorrected: corrected,
      volumeRevised: revised,
      cumulativeVolume: hhmm.toDouble(),
      cumulativeTurnover: 2 * hhmm.toDouble(),
      averagePrice: withheld ? null : hhmm / 100,
      averagePriceWithheld: withheld,
      priceDecimals: 2,
      sessionPreviousClose: 11.70,
    );

void main() {
  test('Regular sessions retain opening, endpoint data and partial final bar',
      () {
    final source = [
      _point(925),
      _point(930, volume: 1700),
      for (int i = 931; i <= 935; i++) _point(i, volume: 2, price: i / 100),
      _point(936, volume: 0),
      _point(937, volume: 3),
    ];
    final bars = fiveMinuteSeries(source).cast<TencentMinutePoint>();
    expect(bars.map((p) => p.time.minute), [30, 35, 37]);
    expect(bars.map((p) => p.volume), [1700, 10, 3]);
    expect(bars[1].value, 9.35);
    expect(bars[1].averagePrice, 9.35);
    expect(bars[1].priceDecimals, 2);
    expect(bars[1].cumulativeVolume, 935);
    expect(bars[1].cumulativeTurnover, 1870);
    expect(bars[1].sessionPreviousClose, 11.70);
    expect(connectsFiveMinute(bars[0], bars[1]), isTrue);
    expect(connectsFiveMinute(bars[1], bars[2]), isTrue);
    expect(source[2].volume, 2);
  });

  test('Lunch crossing includes 13:00 and skips extended prints', () {
    final bars = fiveMinuteSeries([
      for (int i = 1126; i <= 1130; i++) _point(i),
      _point(1230),
      _point(1300, volume: 12),
      for (int i = 1301; i <= 1305; i++) _point(i),
      for (int i = 1456; i <= 1459; i++) _point(i),
      _point(1500),
      _point(1506),
      _point(1530),
    ]).cast<TencentMinutePoint>();
    expect(bars.map((p) => p.volume), [5, 17, 5]);
    expect(bars.map((p) => p.time),
        [_point(1130).time, _point(1305).time, _point(1500).time]);
    expect(connectsFiveMinute(bars[0], bars[1]), isTrue);
    expect(connectsFiveMinute(bars[1], bars[2]), isFalse);
  });

  test('Missing minutes and prices break the segment, never join dates', () {
    final bars = fiveMinuteSeries([
      _point(930, day: 24),
      _point(930),
      for (int i = 931; i <= 935; i++)
        if (i != 933) _point(i),
      for (int i = 936; i <= 940; i++) _point(i, price: i == 938 ? 0 : 12),
      for (int i = 941; i <= 945; i++) _point(i),
      _point(946, price: 0),
    ]).cast<TencentMinutePoint>();
    expect(bars.length, 6);
    expect(bars[2].volume, isNull);
    expect(bars[3].volume, 5);
    expect(bars.last.hasPrice, isFalse);
    expect(bars.last.averagePrice, isNull);
    expect([
      for (var i = 1; i < bars.length; i++)
        connectsFiveMinute(bars[i - 1], bars[i])
    ], [
      false,
      false,
      false,
      true,
      false
    ]);
  });

  test('Missing end minute and missing lunch reopen leave a gap', () {
    final bars = fiveMinuteSeries([
      _point(930),
      for (int i = 931; i <= 934; i++) _point(i),
      for (int i = 936; i <= 940; i++) _point(i),
      _point(1130),
      for (int i = 1301; i <= 1305; i++) _point(i),
    ]).cast<TencentMinutePoint>();
    expect(bars[1].time, _point(934).time);
    expect(bars[1].volume, isNull);
    expect(connectsFiveMinute(bars[1], bars[2]), isFalse);
    expect(bars.last.volume, isNull);
    expect(connectsFiveMinute(bars[3], bars[4]), isFalse);
  });

  test('Counters retain correction flags, zero and unavailable values', () {
    final bars = fiveMinuteSeries([
      _point(930, volume: 0),
      for (int i = 931; i <= 935; i++)
        _point(i, volume: 0, corrected: i == 933),
      for (int i = 936; i <= 940; i++)
        _point(i, revised: i == 937, withheld: i == 940),
      _point(941, volume: null),
      _point(942),
    ]).cast<TencentMinutePoint>();
    expect(bars.map((p) => p.volume), [0, 0, null, null]);
    expect(bars[1].volumeCorrected, isTrue);
    expect(bars[2].volumeRevised, isTrue);
    expect(bars[2].averagePriceWithheld, isTrue);
    expect(bars[2].averagePrice, isNull);
    expect(connectsFiveMinute(bars[1], bars[2]), isTrue);
  });
}
