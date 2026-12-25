// Explicit online check. Run with flutter test --platform chrome test/live/tencent_markets_web.dart.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';

// Tencent may append the current session to the requested historical rows.
// Compare dates with the exact response consumed by the data source.
class _DailyClient extends http.BaseClient {
  final _browser = http.Client();
  late List<DateTime> dates;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _browser.send(request);

  @override
  Future<http.Response> get(Uri url, {Map<String, String>? headers}) async {
    final response = await super.get(url, headers: headers);
    final param = url.queryParameters['param']?.split(',');
    if (param != null && param[1] == 'day') {
      final data = jsonDecode(response.body)['data'][param.first];
      final rows = (data['qfqday'] ?? data['day']) as List;
      dates = rows.map((row) => DateTime.parse(row[0])).toList();
    }
    return response;
  }

  @override
  void close() => _browser.close();
}

void main() {
  test('Pre-open and inactive placeholders are not price paths', () async {
    final source = TencentQuoteDataSource();
    addTearDown(source.close);
    for (final code in ['sz000018', 'sz300216', 'hk00059', 'usXLNX']) {
      final (minute, five) = await (
        source.fetchMinuteQuote(code),
        source.fetchFiveDayQuote(code),
      ).wait;
      expect(minute.points, isEmpty, reason: code);
      expect(minute.sessionDate ?? minute.orderBook?.quoteTime, isNotNull);
      for (final p in five.points) {
        expect(p.value, greaterThan(0), reason: code);
      }
      if (code == 'sz300216') {
        // The old listing can still have genuine historical trades.
        for (final p in five.points) {
          expect(p.time.isBefore(minute.sessionDate!), isTrue);
        }
      } else if (code == 'hk00059' || code == 'usXLNX') {
        expect(five.points, isEmpty, reason: code);
      }
    }
  });

  test('Five-day prices retain the precision of each minute', () async {
    final source = TencentQuoteDataSource();
    addTearDown(source.close);
    for (final code in ['usHOLO', 'usPLUG']) {
      final points = await source.fetchFiveDayLine(code);
      expect(points, isNotEmpty);
      for (final point in points.cast<TencentMinutePoint>()) {
        expect(double.parse(point.value.toStringAsFixed(point.priceDecimals)),
            point.value);
      }
    }
  });

  test('Repo rates and volume survive without a price from principal',
      () async {
    final source = TencentQuoteDataSource();
    addTearDown(source.close);
    for (final code in ['sh204001', 'sz131810']) {
      expect(normalizeTencentSymbol(code.substring(2)), code);
      expect(tencentPriceDecimals(code), 3);
      final (minute, five) = await (
        source.fetchMinuteQuote(code),
        source.fetchFiveDayQuote(code),
      ).wait;
      final points = five.points.cast<TencentMinutePoint>();
      expect(points.map((p) => p.time.day).toSet().length, greaterThan(1));
      expect(points.any((p) => (p.volume ?? 0) > 0), isTrue);
      for (final quote in [minute, five]) {
        final rates = quote.points.cast<TencentMinutePoint>();
        expect(rates.map((p) => p.value), everyElement(greaterThan(0)));
        expect(rates.map((p) => p.averagePrice), everyElement(isNull));
        expect(rates.map((p) => p.averagePriceWithheld), everyElement(isFalse));
      }
    }
  });

  test('US prints with unavailable prices keep their time and size', () async {
    final source = TencentQuoteDataSource();
    addTearDown(source.close);
    const code = 'usAITX';
    final (minute, batch) = await (
      source.fetchMinuteQuote(code),
      source.fetchTrades(code, limit: 100),
    ).wait;
    final quote = minute.snapshot!;
    expect(quote.name, isNotEmpty);
    expect(quote.volume, greaterThan(0));
    expect(quote.isInactive, isFalse);
    expect(batch.trades, isNotEmpty);
    final unpriced = batch.trades.where((t) => !t.hasPrice);
    expect(unpriced, isNotEmpty,
        reason: 'Choose an active US listing below feed precision');
    for (final trade in unpriced) {
      expect(trade.priceText, '—');
      expect(trade.volume, greaterThan(0));
      expect(trade.time, isNotEmpty);
    }
    if (batch.nextSequence case final cursor?) {
      final page =
          await source.fetchTrades(code, limit: 100, throughSequence: cursor);
      final merged = batch.appendOlder(page);
      expect(merged.trades.length, greaterThan(batch.trades.length));
      expect(merged.trades.map((t) => t.sequence).toSet(),
          hasLength(merged.trades.length));
    }
  });

  for (final (symbol, code) in const [
    ('bj920982', '920982'),
    ('hk00700', '00700'),
    ('usAAPL', 'AAPL.OQ'),
    ('usBRK.B', 'BRK.B.N'),
    ('ukHSBA', 'HSBA'),
    ('jp7203', '7203.T'),
    ('jp285A', '285A.T'),
    ('jp186A', '186A.T'),
    ('kr005930', '005930.KS'),
  ]) {
    test('Tencent online quote and available feeds for $symbol', () async {
      final client = _DailyClient();
      addTearDown(client.close);
      final source = TencentQuoteDataSource(client: client);
      final market = TencentMarket.of(symbol);
      final request = market == TencentMarket.uk || !market.hasHistory
          ? source.fetchSnapshot(symbol)
          : source.fetchMinuteQuote(symbol);
      // History and snapshot start together to exercise US ticker resolution.
      final history = market.hasHistory
          ? source.fetchKline(symbol, period: 'day', count: 10)
          : null;
      final data = await request;
      expect(data.snapshot?.code, code);
      expect(data.snapshot?.last, greaterThan(0));
      expect(data.orderBook?.quoteTime, isNotNull);
      if (history == null) {
        expect(data.points, isEmpty);
        return;
      }
      final candles = await history;
      expect(candles.map((c) => c.time), client.dates);
      expect(candles.length, inInclusiveRange(10, 11));
      if (candles.length == 11) {
        final time = data.snapshot!.time;
        expect(candles.last.time, DateTime(time.year, time.month, time.day));
      }
      for (var i = 1; i < candles.length; ++i) {
        expect(candles[i].time.isAfter(candles[i - 1].time), isTrue);
      }
      final line = market == TencentMarket.uk
          ? await source.fetchMinuteLine(symbol)
          : data.points;
      expect(line, isNotEmpty);
      for (var i = 1; i < line.length; ++i) {
        expect(line[i].time.isAfter(line[i - 1].time), isTrue);
      }
      for (final p in line.whereType<TencentMinutePoint>()) {
        if (p.volume != null) expect(p.volume, greaterThanOrEqualTo(0));
      }
      if (market.hasFiveDay) {
        final five = await source.fetchFiveDayLine(symbol);
        expect(
            five
                .map((p) => p.time.toIso8601String().substring(0, 10))
                .toSet()
                .length,
            greaterThan(1));
      }
    });
  }

  for (final (code, issue) in const [
    ('usAAPL.N', TencentSymbolIssue.wrongVenue),
    ('usKO.OQ', TencentSymbolIssue.wrongVenue),
    ('usBRK.B.OQ', TencentSymbolIssue.wrongVenue),
    ('usABCZZZZ', TencentSymbolIssue.notFound),
    ('usZYXABC.OQ', TencentSymbolIssue.notFound),
  ]) {
    test('Reject $code across simultaneous feeds', () async {
      final source = TencentQuoteDataSource();
      addTearDown(source.close);
      final (quote, five, day, trades) = await (
        source.fetchMinuteQuote(code),
        source.fetchFiveDayQuote(code),
        source.fetchKline(code, period: 'day', count: 10),
        source.fetchTrades(code),
      ).wait;
      expect(quote.issue, issue);
      expect(quote.snapshot, isNull);
      expect(quote.orderBook, isNull);
      expect(quote.points, isEmpty);
      expect(five.issue, issue);
      expect(five.points, isEmpty);
      expect(day, isEmpty);
      expect(trades.trades, isEmpty);
    });
  }

  test('An inactive US ticker resolves even without a positive last price',
      () async {
    final source = TencentQuoteDataSource();
    addTearDown(source.close);
    final (short, full) = await (
      source.fetchKline('usTWTR', period: 'day', count: 10),
      source.fetchKline('usTWTR.N', period: 'day', count: 10),
    ).wait;
    expect(short, isNotEmpty);
    expect(short.map((c) => (c.time, c.close, c.volume)),
        full.map((c) => (c.time, c.close, c.volume)));
  });

  test('Tokyo quote precision preserves every reported price', () async {
    final source = TencentQuoteDataSource();
    addTearDown(source.close);
    for (final symbol in ['jp8601', 'jp9433', 'jp6752']) {
      final result = await source.fetchSnapshot(symbol);
      final quote = result.snapshot!;
      for (final price in [
        quote.last,
        quote.open,
        quote.low,
        quote.high,
        result.orderBook?.previousClose,
        quote.change,
      ].whereType<double>()) {
        expect(double.parse(price.toStringAsFixed(quote.decimals)), price);
      }
    }
  });

  test('Historical US OHLC keeps the original price precision', () async {
    final source = TencentQuoteDataSource();
    addTearDown(source.close);
    final candles =
        await source.fetchKline('usPLUG', period: 'day', count: 320);
    expect(candles, isNotEmpty);
    for (final bar in candles.cast<TencentCandle>()) {
      for (final price in [bar.open, bar.high, bar.low, bar.close]) {
        expect(double.parse(price.toStringAsFixed(bar.priceDecimals)), price);
      }
    }
  });

  test('Overlapping times alone cannot confirm a trade page', () async {
    final source = TencentQuoteDataSource();
    addTearDown(source.close);
    final live = await source.fetchTrades('bj920982', limit: 100);
    final rows = live.trades;
    expect(rows, hasLength(100));
    // Compare slices of a single real tape, omitting the fifth overlapping
    // print in one slice. No prices, quantities or timestamps are invented.
    final current = TencentTradeBatch(
      date: live.date,
      trades: rows.take(60).toList(),
      nextSequence: rows[39].sequence,
    );
    TencentTradeBatch page(List<TencentTrade> trades) => TencentTradeBatch(
          date: live.date,
          trades: trades,
          nextSequence: live.nextSequence,
        );
    final incomplete = page([...rows.getRange(55, 59), ...rows.skip(60)]);
    expect(incomplete.trades.first.time, current.trades[55].time);
    expect(() => current.appendOlder(incomplete), throwsFormatException);
    expect(current.widerOverlapCursor(incomplete), rows[39].sequence + 20);
    final complete = page(rows.sublist(55));
    expect(current.widerOverlapCursor(complete), isNull);
    expect(current.appendOlder(complete).trades, rows);
  });

  for (final symbol in ['bj920982', 'usAAPL.OQ']) {
    test(
        'Verify trade paging across replicas and same-second prints on $symbol',
        () async {
      final source = TencentQuoteDataSource();
      addTearDown(source.close);
      final first = await source.fetchTrades(symbol, limit: 100);
      var batch = first;
      expect(batch.trades, isNotEmpty);
      for (var i = 0; i < 2 && batch.nextSequence != null; i++) {
        var page = await source.fetchTrades(symbol,
            limit: 100, throughSequence: batch.nextSequence);
        if (batch.widerOverlapCursor(page) case final cursor?) {
          final current = batch;
          final shortPage = page;
          expect(() => current.appendOlder(shortPage), throwsFormatException);
          expect(cursor, greaterThan(batch.nextSequence!));
          page = await source.fetchTrades(symbol,
              limit: 100, throughSequence: cursor);
        }
        // Even if these replicas agree, skipping a real page must never
        // splice two unrelated slices of this session together.
        if (symbol == 'bj920982' &&
            i == 1 &&
            first.trades.length == 100 &&
            page.trades.first.time.compareTo(first.trades.last.time) < 0) {
          expect(first.widerOverlapCursor(page), first.nextSequence! + 20);
          expect(() => first.appendOlder(page), throwsFormatException);
        }
        final merged = batch.appendOlder(page);
        expect(merged.trades.length, greaterThan(batch.trades.length));
        for (var j = 1; j < merged.trades.length; j++) {
          expect(merged.trades[j].time.compareTo(merged.trades[j - 1].time),
              lessThanOrEqualTo(0));
        }
        if (symbol == 'usAAPL.OQ') {
          expect(merged.trades.map((t) => t.sequence).toSet().length,
              merged.trades.length);
        }
        batch = merged;
      }
    });
  }
}
