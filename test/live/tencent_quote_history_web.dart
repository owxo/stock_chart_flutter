import 'package:flutter_test/flutter_test.dart';
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';
import 'package:stock_chart_flutter/src/tencent_quote_history.dart';

void main() {
  test(
      'US bare and qualified symbols retain the matching daily quote on the terminal raw candle',
      () async {
    final source = TencentQuoteDataSource();
    addTearDown(source.close);
    for (final period in ['day', 'week', 'month']) {
      final bars = await source.fetchKline(
          period == 'week' ? 'usAMD.OQ' : 'usAMD',
          period: period,
          count: 10);
      final end = bars.last as TencentCandle;
      expect(
          bars
              .take(bars.length - 1)
              .cast<TencentCandle>()
              .map((bar) => bar.dailySnapshot),
          everyElement(isNull));
      if (end.isAdjusted) {
        expect(end.dailySnapshot, isNull);
        continue;
      }
      final quote = end.dailySnapshot!;
      expect(quote.code, 'AMD.OQ');
      expect(quote.currency, 'USD');
      expect(quote.volume, isNotNull);
    }
  });

  test('UK day, week and month keep the attached daily quote on the last bar',
      () async {
    final source = TencentQuoteDataSource();
    addTearDown(source.close);
    for (final period in ['day', 'week', 'month']) {
      final bars = await source.fetchKline('ukBARC', period: period, count: 10);
      final end = bars.last as TencentCandle;
      final snapshot = end.dailySnapshot!;
      expect(snapshot.code, 'BARC');
      expect(snapshot.currency, 'GBX');
      expect(snapshot.volume, isNotNull);
      expect(
          bars
              .take(bars.length - 1)
              .cast<TencentCandle>()
              .map((c) => c.dailySnapshot),
          everyElement(isNull));
      if (end.time ==
          DateTime(
              snapshot.time.year, snapshot.time.month, snapshot.time.day)) {
        if (period == 'day') {
          expect(end.volume, snapshot.volume);
        } else {
          expect(end.volume, greaterThanOrEqualTo(snapshot.volume!));
        }
      }
    }
  });

  test('Live bar timestamps belong only to the matching terminal candle',
      () async {
    final source = TencentQuoteDataSource();
    addTearDown(source.close);
    for (final code in ['sh601899', 'bj920368', 'hk03690']) {
      for (final period in ['day', 'week', 'month']) {
        final bars = await source.fetchKline(code, period: period, count: 10);
        final end = bars.last as TencentCandle;
        expect(end.quoteTime, isNotNull, reason: '$code $period');
        final stamp = end.quoteTime!;
        expect(DateTime(stamp.year, stamp.month, stamp.day), end.time);
        expect(
            bars
                .take(bars.length - 1)
                .cast<TencentCandle>()
                .map((c) => c.quoteTime),
            everyElement(isNull));
      }
    }
  });

  test('Switching listings retains complete, ordered live responses', () async {
    const code = 'sz300502';
    final history = TencentQuoteHistory();
    final source = TencentQuoteDataSource();
    addTearDown(source.close);
    final first = await source.fetchKline(code, period: 'day', count: 10);
    final minute = await source.fetchMinuteQuote(code);
    final other = await source.fetchKline('sh601899', period: 'day', count: 10);
    final week = await source.fetchKline(code, period: 'week', count: 10);
    await Future<void>.delayed(const Duration(seconds: 4));
    final second = await source.fetchKline(code, period: 'day', count: 10);
    final nextMinute = await source.fetchMinuteQuote(code);
    final earlier = (first.last as TencentCandle).quoteTime!;
    final later = (second.last as TencentCandle).quoteTime!;
    final ordered = earlier.isAfter(later) ? [second, first] : [first, second];
    final older = ordered.first;
    final newer = ordered.last;
    expect(history.chooseCandles(code, 'day', newer), same(newer));
    expect(history.chooseCandles('sh601899', 'day', other), same(other));
    expect(history.chooseCandles(code, 'week', week), same(week));
    final returned = history.chooseCandles(code, 'day', older);
    if (older.last.time == newer.last.time && earlier != later) {
      expect(returned, same(newer));
    } else if (older.last.time == newer.last.time) {
      expect(returned.last.volume, greaterThanOrEqualTo(newer.last.volume!));
    }
    final quotes = [minute, nextMinute]
      ..sort((a, b) => a.snapshot!.time.compareTo(b.snapshot!.time));
    final previous = quotes.first;
    final latest = quotes.last;
    expect(history.chooseQuote(code, latest, fiveDay: false), same(latest));
    if (previous.sessionDate == latest.sessionDate &&
        previous.snapshot!.time.isBefore(latest.snapshot!.time)) {
      expect(history.chooseQuote(code, previous, fiveDay: false), same(latest));
    }
    expect(
        TencentQuoteHistory().chooseCandles(code, 'day', older), same(older));
  });
}
