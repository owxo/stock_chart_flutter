import 'package:flutter_test/flutter_test.dart';
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';
import 'package:stock_chart_flutter/src/tencent_quote_history.dart';

TencentMinutePoint _point(int minute, double total, double? volume,
        {int day = 21,
        int hour = 8,
        double price = 91.78,
        bool revised = false}) =>
    TencentMinutePoint(
      time: DateTime(2026, 12, day, hour, minute),
      value: price,
      priceDecimals: 2,
      cumulativeVolume: total,
      volume: volume,
      volumeRevised: revised,
    );

void main() {
  // Lloyds, London 2026-12-21. The 08:28 counter moved between Tencent
  // responses at 08:27:59, 08:28:02 and 08:28:05. The total did not move.
  final base = _point(27, 5696932, 11833);
  final first = [base, _point(28, 5711882, 14950)];
  final split = [base, _point(28, 5697842, 910), _point(29, 5711882, 14040)];
  final restored = [...first, _point(29, 5711882, 0)];

  test('Barclays crosses the minute with a lower counter and new trades', () {
    final anchor = _point(22, 5906718, 431, hour: 13);
    final old = [anchor, _point(23, 5916078, 9360, hour: 13)];
    final next = [
      anchor,
      _point(23, 5915328, 8610, hour: 13),
      _point(24, 5917633, 2305, hour: 13),
    ];
    final edited = markMinuteRevisions(old, next, TencentMarket.uk)
        .cast<TencentMinutePoint>();
    expect(edited.map((p) => p.volumeCorrected), [false, true, true]);
    expect(edited.last.cumulativeVolume, 5917633);
    expect(edited.last.volume, 2305);
  });

  test('HSBC open minute falls and later resumes normal growth', () {
    final high = [_point(24, 2268733, 6956, hour: 13)];
    final low = [_point(24, 2264859, 3082, hour: 13)];
    final edited = markMinuteRevisions(high, low, TencentMarket.uk)
        .cast<TencentMinutePoint>();
    expect(edited.last.volumeCorrected, isTrue);
    expect(edited.last.volume, 3082);
    expect(edited.last.volumeRevised, isFalse);
    expect(markMinuteRevisions(edited, high, TencentMarket.uk), same(high));
  });

  test('Closed minute edited while Lloyds trades another 33 shares', () {
    final anchor = _point(15, 19876141, 5577, hour: 13);
    final old = [
      anchor,
      _point(16, 19884795, 8654, hour: 13),
      _point(17, 19894211, 9416, hour: 13),
    ];
    final next = [
      anchor,
      _point(16, 19894211, 18070, hour: 13),
      _point(17, 19894244, 33, hour: 13),
    ];
    final edited = markMinuteRevisions(old, next, TencentMarket.uk)
        .cast<TencentMinutePoint>();
    expect(edited.map((p) => p.volumeCorrected), [false, true, true]);
    expect(edited.last.volume, 33);
    final traded = markMinuteRevisions(
            edited,
            [anchor, next[1], _point(17, 19894275, 64, hour: 13)],
            TencentMarket.uk)
        .cast<TencentMinutePoint>();
    expect(traded.map((p) => p.volumeCorrected), [false, true, false]);
    expect(markMinuteRevisions(old.take(2).toList(), next, TencentMarket.uk),
        same(next));
  });

  test('Only the two edited minute increments are labelled, including zero',
      () {
    final moved = markMinuteRevisions(first, split, TencentMarket.uk)
        .cast<TencentMinutePoint>();
    expect(moved.map((p) => p.volumeCorrected), [false, true, true]);
    expect(moved.map((p) => p.volume), [11833, 910, 14040]);
    expect(moved.map((p) => p.cumulativeVolume), [5696932, 5697842, 5711882]);
    expect(split.any((p) => p.volumeCorrected), isFalse);

    final back = markMinuteRevisions(moved, restored, TencentMarket.uk)
        .cast<TencentMinutePoint>();
    expect(back.map((p) => p.volumeCorrected), [false, true, true]);
    expect(back.map((p) => p.volume), [11833, 14950, 0]);
    expect(back.last.volumeRevised, isFalse);
    expect(back.last.priceDecimals, 2);
    expect(back.last.value, 91.78);

    final stable = markMinuteRevisions(back, restored, TencentMarket.uk)
        .cast<TencentMinutePoint>();
    expect(stable.last.volumeCorrected, isTrue);
    final traded = markMinuteRevisions(
            stable, [...first, _point(29, 5712040, 158)], TencentMarket.uk)
        .cast<TencentMinutePoint>();
    expect(traded.last.volume, 158);
    expect(traded.map((p) => p.volumeCorrected), [false, true, false]);
  });

  test('A first load, an ordinary zero or a later session has no transfer', () {
    expect(markMinuteRevisions(const [], restored, TencentMarket.uk),
        same(restored));
    expect(
        markMinuteRevisions(first, restored, TencentMarket.uk), same(restored));
    final tomorrow = [_point(29, 5711882, 0, day: 22)];
    expect(
        markMinuteRevisions(split, tomorrow, TencentMarket.uk), same(tomorrow));
    final close = [_point(30, 5711882, 0, hour: 16)];
    final prior = [_point(30, 5711882, 14040, hour: 16)];
    expect(markMinuteRevisions(prior, close, TencentMarket.uk), same(close));
  });

  test('Missing or decreasing counters retain their original meaning', () {
    final gap = [_point(29, 5711882, null)];
    expect(markMinuteRevisions(split, gap, TencentMarket.uk), same(gap));
    final falling = [split.last, _point(30, 5711881, null, revised: true)];
    expect(markMinuteRevisions(restored, falling, TencentMarket.uk),
        same(falling));
    expect(falling.last.volumeRevised, isTrue);
    expect(falling.last.volumeCorrected, isFalse);
  });

  test('AMD reports a lower 09:58 counter within the same minute', () {
    final anchor = _point(57, 4105100, 111907, hour: 9, price: 496.74);
    final old = [anchor, _point(58, 4162429, 57329, hour: 9, price: 497.88)];
    final next = [anchor, _point(58, 4161384, 56284, hour: 9, price: 497.85)];
    final updated = markMinuteRevisions(old, next, TencentMarket.us)
        .cast<TencentMinutePoint>();
    expect(updated.first, same(anchor));
    expect(updated.last.volumeCorrected, isTrue);
    expect(updated.last.volumeRevised, isFalse);
    expect(updated.last.volume, 56284);
    expect(updated.last.value, 497.85);
    expect(next.last.volumeCorrected, isFalse);
    expect(markMinuteRevisions(updated, old, TencentMarket.us), same(old));
  });

  test('Micron adds 6669 shares while moving 35104 into the prior minute', () {
    final anchor = _point(57, 6730538, 172209, hour: 9, price: 791.19);
    final old = [
      anchor,
      _point(58, 6844198, 113660, hour: 9, price: 791.88),
      _point(59, 6893572, 49374, hour: 9, price: 791.00),
    ];
    final next = [
      anchor,
      _point(58, 6879302, 148764, hour: 9, price: 791.16),
      _point(59, 6900241, 20939, hour: 9, price: 791.19),
    ];
    final updated = markMinuteRevisions(old, next, TencentMarket.us)
        .cast<TencentMinutePoint>();
    expect(updated.map((p) => p.volumeCorrected), [false, true, true]);
    expect(updated.last.volume, 20939);
    expect(updated.last.cumulativeVolume, 6900241);
    final repeated = markMinuteRevisions(updated, next, TencentMarket.us)
        .cast<TencentMinutePoint>();
    expect(repeated.map((p) => p.volumeCorrected), [false, true, true]);
  });

  test('US corrections stop at gaps and cannot move into another session', () {
    final previous = [_point(58, 4162429, 57329, hour: 9)];
    final gap = [
      _point(58, 4161384, 56284, hour: 9),
      _point(0, 4162429, null, hour: 10),
    ];
    final updated = markMinuteRevisions(previous, gap, TencentMarket.us)
        .cast<TencentMinutePoint>();
    expect(updated.first.volumeCorrected, isTrue);
    expect(updated.last.volumeCorrected, isFalse);
    expect(updated.last.volume, isNull);
    final tomorrow = [_point(58, 4161384, 56284, hour: 9, day: 22)];
    expect(markMinuteRevisions(previous, tomorrow, TencentMarket.us),
        same(tomorrow));
  });

  test('Each continuous market compares only regular trading minutes', () {
    bool marked(int hour, int minute, TencentMarket market) {
      final old = [_point(minute, 120, 120, hour: hour)];
      final next = [_point(minute, 110, 110, hour: hour)];
      return (markMinuteRevisions(old, next, market).last as TencentMinutePoint)
          .volumeCorrected;
    }

    expect(marked(9, 29, TencentMarket.us), isFalse);
    expect(marked(9, 30, TencentMarket.us), isTrue);
    expect(marked(15, 59, TencentMarket.us), isTrue);
    expect(marked(16, 0, TencentMarket.us), isFalse);
    expect(marked(16, 0, TencentMarket.uk), isTrue);
    expect(marked(16, 30, TencentMarket.uk), isFalse);
    expect(marked(10, 0, TencentMarket.hongKong), isFalse);
  });
}
