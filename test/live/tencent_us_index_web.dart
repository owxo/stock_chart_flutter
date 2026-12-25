// Opt in with flutter test --platform chrome test/live/tencent_us_index_web.dart.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:stock_chart_flutter/src/stock_candlestick_chart.dart';
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';
import 'package:stock_chart_flutter/src/tencent_stock_chart_page.dart';

class _Requests extends http.BaseClient {
  final browser = http.Client();
  final urls = <Uri>[];
  final klines = <String, Map>{};
  int completed = 0;

  @override
  Future<http.Response> get(Uri url, {Map<String, String>? headers}) async {
    final response = await super.get(url, headers: headers);
    final param = url.queryParameters['param'];
    if (param != null) {
      klines[param] = jsonDecode(response.body)['data'][param.split(',').first];
    }
    completed++;
    return response;
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    urls.add(request.url);
    return browser.send(request);
  }

  @override
  void close() => browser.close();
}

void main() {
  for (final code in ['DJI', 'INX', 'IXIC', 'NDX', 'NBI']) {
    test('Live US index $code accepts both aliases across all periods',
        () async {
      final symbol = 'us$code';
      expect(normalizeTencentSymbol('US .${code.toLowerCase()}'), symbol);
      expect(normalizeTencentSymbol(symbol), symbol);
      expect(hasTencentVolume(symbol), code != 'NBI');
      expect(hasTencentVolume('us.$code'), code != 'NBI');
      final requests = _Requests();
      addTearDown(requests.close);
      final source = TencentQuoteDataSource(client: requests);
      addTearDown(source.close);
      const periods = ['day', 'week', 'month'];
      const count = 10;
      final (minute, five, candles) = await (
        source.fetchMinuteQuote(symbol),
        source.fetchFiveDayQuote('us.$code'),
        Future.wait([
          for (final period in periods)
            source.fetchKline(symbol, period: period, count: count),
        ]),
      ).wait;
      for (final quote in [minute, five]) {
        expect(quote.issue, isNull);
        if (code == 'NBI') {
          expect(quote.snapshot?.volume, 0);
          expect(
              quote.timeline.cast<TencentMinutePoint>().last.cumulativeVolume,
              0);
        }
        expect(quote.snapshot?.code, '.$code');
        expect(quote.orderBook?.previousClose, greaterThan(0));
        expect(quote.orderBook?.buys, isEmpty);
        expect(quote.orderBook?.sells, isEmpty);
        final points = quote.points.cast<TencentMinutePoint>();
        expect(points, isNotEmpty);
        expect(points.every((p) => p.averagePrice == null && !p.isReference),
            isTrue);
      }
      expect(five.points.first.time.isBefore(five.points.last.time), isTrue);
      for (final (index, bars) in candles.indexed) {
        final period = periods[index];
        final feed = requests.klines['$symbol,$period,,,$count,qfq']!;
        final rows = (feed['qfq$period'] ?? feed[period]) as List;
        // Tencent can append a forming candle to the requested history.
        // Compare with this exact response, including the new period.
        expect(rows.length, inInclusiveRange(count, count + 1));
        expect(bars, hasLength(rows.length));
        DateTime? previous;
        for (final (i, bar) in bars.indexed) {
          final row = rows[i] as List;
          final date = DateTime.parse(row[0]);
          expect(bar.time, date);
          expect([bar.open, bar.close, bar.high, bar.low, bar.volume],
              [for (final value in row.getRange(1, 6)) double.parse(value)]);
          final start = switch (period) {
            'week' =>
              DateTime(date.year, date.month, date.day - date.weekday + 1),
            'month' => DateTime(date.year, date.month),
            _ => date,
          };
          if (previous != null) expect(start.isAfter(previous), isTrue);
          previous = start;
        }
        expect(bars.last.close, greaterThan(0));
        if (code == 'NBI') expect(bars.last.volume, 0);
        expect(
            bars.cast<TencentCandle>().every((c) => c.split == null), isTrue);
      }
    });
  }

  test('A stock venue suffix cannot select the corresponding index', () async {
    expect(normalizeTencentSymbol('us.AAPL'), isEmpty);
    final source = TencentQuoteDataSource();
    addTearDown(source.close);
    final quote = await source.fetchMinuteQuote('usDJI.N');
    expect(quote.issue, isNotNull);
    expect(quote.snapshot, isNull);
    expect(
        await source.fetchKline('usDJI.N', period: 'day', count: 10), isEmpty);
  });

  for (final (code, showVolume) in [('DJI', true), ('NBI', false)]) {
    testWidgets('$code charts and overview respect index feed capabilities',
        (tester) async {
      final requests = _Requests();
      await http.runWithClient(() async {
        try {
          final source = TencentQuoteDataSource(client: requests);
          expect((await source.fetchTrades('us.$code')).trades, isEmpty);
          expect(requests.urls, isEmpty);
          await tester.pumpWidget(MaterialApp(
              home: TencentStockChartPage(
                  symbol: 'us.$code', autoRefreshSeconds: 60)));
          for (var i = 0; i < 100 && requests.completed < 5; i++) {
            await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 100)));
            await tester.pump();
          }
          await tester.pump();
          expect(find.text('美股指数'), findsOneWidget);
          expect(find.textContaining(' 点'), findsOneWidget);
          expect(find.text('盘口'), findsNothing);
          expect(find.text('明细'), findsNothing);
          final visible = showVolume ? findsOneWidget : findsNothing;
          final noTrades = find.textContaining(RegExp('零成交|成交量为零|参考报价'));
          void checkLine() {
            Finder pane(String name) => find.byWidgetPredicate((w) =>
                w is CustomPaint && w.painter.runtimeType.toString() == name);
            expect(pane('_IntradayPricePainter'), findsOneWidget);
            expect(pane('_IntradayVolumePainter'), visible);
            expect(noTrades, findsNothing);
          }

          checkLine();
          await tester.tap(find.text('美股指数'));
          await tester.pump();
          expect(find.text('点'), findsOneWidget);
          expect(find.text('成交量（股）'), visible);
          expect(noTrades, findsNothing);
          await tester.tap(find.text('美股指数'));
          await tester.pump();
          await tester.tap(find.text('五日'));
          await tester.pumpAndSettle();
          checkLine();
          for (final (tab, period) in [
            ('日K', 'day'),
            ('周K', 'week'),
            ('月K', 'month')
          ]) {
            await tester.tap(find.text(tab));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 450));
            final chart = tester.widget<CandlestickChartWithPanes>(
                find.byKey(ValueKey((period, 'us$code'))));
            expect(chart.data, isNotEmpty);
            expect(chart.showVolume, showVolume);
            expect(noTrades, findsNothing);
          }
          expect(
              requests.urls.where((u) => u.path.contains('Mingxi')), isEmpty);
          final params = requests.urls
              .map((u) => u.queryParameters['param'])
              .whereType<String>();
          expect(params, hasLength(3));
          expect(
              params
                  .every((p) => p.contains(',,,') && p.startsWith('us$code,')),
              isTrue);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 8));
          requests.close();
        }
      }, () => requests);
    });
  }
}
