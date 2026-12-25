import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_chart_flutter/src/tencent_candle_quote_time.dart';
import 'package:stock_chart_flutter/src/tencent_live_quote.dart';
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';

void main() {
  // Both BARC feeds reported 08:30:16 on 2026-12-21, with 402 shares
  // between the two daily totals. The monthly volume is a separate counter.
  TencentSnapshot snapshot(double price, double volume,
          {String unit = 'GBX', int day = 21, int second = 16, int hour = 8}) =>
      TencentSnapshot(
          name: 'Barclays',
          code: 'BARC',
          last: price,
          time: DateTime(2026, 12, day, hour, 30, second),
          currency: unit,
          decimals: 2,
          delayed: false,
          volume: volume);

  final earlier = snapshot(402.75, 1127635);
  final later = snapshot(402.80, 1128037);
  TencentCandle month(TencentSnapshot mark, {bool adjusted = false}) =>
      TencentCandle(
          time: DateTime(2026, 12, 21),
          open: 414.65,
          high: 420.75,
          low: 293.4,
          close: mark.last!,
          volume: 542972782,
          closeDecimals: 2,
          isAdjusted: adjusted,
          dailySnapshot: mark);
  LiveQuoteComparison? compare(TencentSnapshot quote, TencentCandle bar,
          {String period = 'month', String symbol = 'ukBARC'}) =>
      compareLiveQuote(
          symbol: symbol,
          quote: quote,
          period: period,
          price: quote.last!.toStringAsFixed(2),
          bar: bar);

  // AMD's minute and five-day snapshots at 10:03:04 New York time.
  TencentSnapshot amd(
    double price,
    double? volume, {
    String code = 'AMD.OQ',
    String currency = 'USD',
    int hour = 10,
    int second = 4,
    String status = '',
  }) =>
      TencentSnapshot(
          name: 'AMD',
          code: code,
          currency: currency,
          last: price,
          volume: volume,
          delayed: false,
          decimals: 2,
          status: status,
          time: DateTime(2026, 12, 21, hour, 3, second));
  final larger = amd(496.43, 4565529);
  final smaller = amd(496.20, 4564066);

  test(
      'Same-second stock snapshots keep the larger regular-session trade count',
      () {
    expect(isSameSecondRollback('usAMD', larger, smaller), isTrue);
    expect(isSameSecondRollback('usAMD.OQ', larger, smaller), isTrue);
    expect(isSameSecondRollback('usAMD', smaller, larger), isFalse);
    expect(isSameSecondRollback('usAMD', larger, larger), isFalse);
    expect(isSameSecondRollback('usAMD', larger, amd(496.43, 4564066)), isTrue);
    expect(isSameSecondRollback('ukBARC', later, earlier), isTrue);
    for (final symbol in ['usAMD.N', 'usMU', 'usIXIC', 'hk00700']) {
      expect(isSameSecondRollback(symbol, larger, smaller), isFalse,
          reason: symbol);
    }
    for (final quote in [
      amd(496.20, 4564066, second: 5),
      amd(496.20, null),
      amd(496.20, 4564066, status: 'S'),
      amd(496.20, 4564066, currency: 'GBP'),
      amd(496.20, 4564066, code: 'AMD.N')
    ]) {
      expect(isSameSecondRollback('usAMD', larger, quote), isFalse);
    }
    for (final hour in [9, 16]) {
      expect(
          isSameSecondRollback('usAMD', amd(496.43, 4565529, hour: hour),
              amd(496.20, 4564066, hour: hour)),
          isFalse);
    }
  });

  test('US shortcut and full listing compare raw bars using daily share totals',
      () {
    for (final period in ['day', 'week', 'month']) {
      final bar = TencentCandle(
          time: DateTime(2026, 12, 21),
          open: 506.34,
          high: 514.30,
          low: 496.12,
          close: 496.20,
          closeDecimals: 2,
          dailySnapshot: smaller,
          volume: period == 'month' ? 380875645 : 4564066);
      for (final symbol in ['usAMD', 'usAMD.OQ']) {
        final result = compare(larger, bar, symbol: symbol, period: period)!;
        expect(result.label, contains('快照 10:03:04 496.43'));
        expect(result.label, contains('末根 10:03:04 496.20'));
        expect(result.label, contains('同秒量不同'));
        expect(result.details, contains('4564066 股'));
        expect(result.details, isNot(contains('380875645')));
        expect(result.recheck, isFalse);
      }
      expect(compare(larger, bar, symbol: 'usAMD.N'), isNull);
      expect(compare(larger, bar, symbol: 'usMU'), isNull);
      expect(compare(larger, bar, symbol: 'usIXIC'), isNull);
    }
    expect(matchesUsStock('usBRK.B', 'BRK.B.N'), isTrue);
    expect(matchesUsStock('usBRK', 'BRK.B.N'), isFalse);
  });

  testWidgets('US minute precision can change without moving the plot or tape',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const chart = Key('plot and tape');
    const warning = '分时价格精度有限，已隐藏涨跌幅刻度';
    Rect? initial;
    for (final notice in [null, warning, null]) {
      final result = compareLiveQuote(
          symbol: 'usAMD',
          quote: larger,
          period: 'minute',
          price: '496.43',
          precisionNotice: notice,
          minute: TencentMinutePoint(
              time: DateTime(2026, 12, 21, 10, 4),
              value: 496.43,
              priceDecimals: 2,
              cumulativeVolume: 4565529))!;
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: Column(children: [
        TencentCandleQuoteTime(
            time: larger.time,
            label: result.label,
            details: result.details,
            highlight: result.different),
        const Expanded(child: SizedBox.expand(key: chart)),
      ]))));
      final rect = tester.getRect(find.byKey(chart));
      initial ??= rect;
      expect(rect, initial);
      expect(rect.top, 24);
      expect(find.textContaining(warning),
          notice == null ? findsNothing : findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  test('UK comparison orders same-second trades by the daily counter', () {
    final actual = compare(earlier, month(later))!;
    expect(actual.label, contains('快照 08:30:16 402.75'));
    expect(actual.label, contains('月K末根 08:30:16 402.80'));
    expect(actual.label, contains('同秒量不同'));
    expect(actual.details, contains('1128037 股'));
    expect(actual.details, isNot(contains('542972782')));
    expect(actual.recheck, isFalse);
    expect(compare(later, month(earlier))!.recheck, isTrue);
    expect(compare(later, month(later))!.different, isFalse);
    expect(
        compare(later, month(snapshot(402.75, 1127635, second: 17)))!.recheck,
        isFalse);
    expect(compare(later, month(snapshot(402.75, 1128037)))!.recheck, isFalse);
  });

  test('Incomparable dates, units, listings and adjusted prices stay separate',
      () {
    final bar = month(later);
    expect(compare(snapshot(402.75, 1127635, unit: 'GBP'), bar), isNull);
    expect(compare(snapshot(402.75, 1127635, day: 18), bar), isNull);
    expect(compare(snapshot(402.75, 1127635, hour: 16), bar), isNull);
    expect(compare(earlier, bar, symbol: 'ukLLOY'), isNull);
    expect(compare(earlier, bar, period: 'day'), isNull);
    expect(compare(earlier, month(later, adjusted: true)), isNull);
  });

  test('The minute bucket has no seconds and never triggers a K-line fetch',
      () {
    final comparison = compareLiveQuote(
        symbol: 'ukBARC',
        quote: later,
        period: 'minute',
        price: '402.80',
        minute: TencentMinutePoint(
            time: DateTime(2026, 12, 21, 8, 31),
            value: 402.75,
            priceDecimals: 2,
            cumulativeVolume: 1127635))!;
    expect(comparison.label, contains('分时 08:31 402.75'));
    expect(comparison.different, isTrue);
    expect(comparison.recheck, isFalse);
  });

  testWidgets('UK comparison fits a narrow screen and opens both daily totals',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final diff = compare(later, month(earlier))!;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Column(children: [
      TencentCandleQuoteTime(
          time: later.time,
          label: diff.label,
          details: diff.details,
          highlight: true),
    ]))));
    final row = find.byType(TencentCandleQuoteTime);
    expect(tester.getSize(row).height, 24);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text(diff.details, findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
