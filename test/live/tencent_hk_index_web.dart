// Opt in with flutter test --platform chrome test/live/tencent_hk_index_web.dart.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:stock_chart_flutter/src/stock_candlestick_chart.dart';
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';
import 'package:stock_chart_flutter/src/tencent_stock_chart_page.dart';

// Capture the same live response that supplied each parsed series.
class _ObservedIndex extends http.BaseClient {
  final _browser = http.Client();
  final feeds = <String, Map>{};

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _browser.send(request);

  @override
  Future<http.Response> get(Uri url, {Map<String, String>? headers}) async {
    final response = await super.get(url, headers: headers);
    final params = url.queryParameters['param']?.split(',');
    final symbol = params?.first ?? url.queryParameters['code'];
    final label =
        params?[1] ?? (url.path.endsWith('/minute/query') ? 'minute' : 'five');
    feeds[label] = jsonDecode(response.body)['data'][symbol] as Map;
    return response;
  }

  @override
  void close() => _browser.close();
}

void main() {
  test('Only verified HK indices and numeric securities are accepted', () {
    expect(normalizeTencentSymbol('HK 700'), 'hk00700');
    for (final invalid in ['HSI', 'hkHSIX', 'hkHSI.N', 'hkHS', 'hk00700X']) {
      expect(normalizeTencentSymbol(invalid), isEmpty, reason: invalid);
    }
  });

  for (final code in [
    'HSI',
    'HSTECH',
    'HSCEI',
    'HSCCI',
    'HSF',
    'HSU',
    'HSP',
    'HSC',
    'VHSI',
  ]) {
    test('HK index $code retains points and raw counters on all feeds',
        () async {
      final symbol = 'hk$code';
      expect(normalizeTencentSymbol('HK ${code.toLowerCase()}'), symbol);
      expect(hasTencentVolume(symbol), code != 'VHSI');
      final client = _ObservedIndex();
      addTearDown(client.close);
      final source = TencentQuoteDataSource(client: client);
      expect((await source.fetchTrades(symbol)).trades, isEmpty);
      expect(client.feeds, isEmpty);
      const periods = ['day', 'week', 'month'];
      final (minute, five, candles) = await (
        source.fetchMinuteQuote(symbol),
        source.fetchFiveDayQuote(symbol),
        Future.wait([
          for (final period in periods)
            source.fetchKline(symbol, period: period, count: 10),
        ]),
      ).wait;
      for (final (key, quote) in [('minute', minute), ('five', five)]) {
        final feed = client.feeds[key]!;
        final snapshot = feed['qt'][symbol];
        expect(quote.snapshot?.code, code);
        expect(quote.snapshot?.last, double.parse(snapshot[3]));
        expect(quote.snapshot?.volume, double.parse(snapshot[6]));
        expect(quote.orderBook?.buys, isEmpty);
        expect(quote.orderBook?.sells, isEmpty);
        expect(quote.orderBook?.previousClose, greaterThan(0));
        final points = quote.timeline.cast<TencentMinutePoint>();
        expect(points, isNotEmpty);
        expect(points.every((p) => p.averagePrice == null && !p.isReference),
            isTrue);
        final data = feed['data'];
        final raw = <DateTime, ({double price, double amount})>{};
        for (final day in data is List ? data : [data]) {
          for (final line in (day['data'] as List).cast<String>()) {
            final row = line.split(' ');
            if (row.length < 4) continue;
            raw[DateTime.parse('${day['date']}T${row[0]}')] = (
              price: double.parse(row[1]),
              amount: double.parse(row[3]),
            );
          }
        }
        TencentMinutePoint? prior;
        for (final p in points) {
          expect(p.value, raw[p.time]?.price);
          final amount = raw[p.time]?.amount;
          expect(p.cumulativeVolume, amount);
          if (prior != null &&
              p.time.difference(prior.time).inMinutes == 1 &&
              amount != null &&
              raw[prior.time] != null) {
            final delta = amount - raw[prior.time]!.amount;
            expect(p.volume, delta < 0 ? isNull : closeTo(delta, 0.0005));
          }
          prior = p;
        }
      }
      for (final (index, bars) in candles.indexed) {
        final period = periods[index];
        final feed = client.feeds[period]!;
        final rows = feed['qfq$period'] ?? feed[period];
        expect(bars, isNotEmpty);
        expect(bars.last.volume, double.parse(rows.last[5]));
        expect(bars.last.close, double.parse(rows.last[2]));
        expect(
            bars.cast<TencentCandle>().every((c) => c.split == null), isTrue);
      }
    });
  }

  for (final (symbol, showVolume) in [
    ('hkHSI', true),
    ('hkVHSI', false),
  ]) {
    testWidgets(
        'Narrow $symbol charts and overview respect turnover capability',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final client = _ObservedIndex();
      await http.runWithClient(() async {
        try {
          await tester.pumpWidget(MaterialApp(
              home: TencentStockChartPage(
                  symbol: symbol, autoRefreshSeconds: 60)));
          for (var i = 0; i < 100 && client.feeds.length < 5; i++) {
            await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 100)));
            await tester.pump();
          }
          await tester.pump();
          expect(find.text('港股指数'), findsOneWidget);
          expect(find.textContaining(' 点'), findsOneWidget);
          expect(find.text('明细'), findsNothing);
          final hasPane = showVolume ? findsOneWidget : findsNothing;
          final volumePane = find.byWidgetPredicate((w) =>
              w is CustomPaint &&
              w.painter.runtimeType.toString() == '_IntradayVolumePainter');
          expect(volumePane, hasPane);
          await tester.tap(find.text('港股指数'));
          await tester.pump();
          expect(find.text('成交额（万港元）'), hasPane);
          expect(find.text('计价单位'), findsOneWidget);
          expect(find.text('成交量（股）'), findsNothing);
          await tester.tap(find.text('港股指数'));
          await tester.pump();
          await tester.tap(find.text('五日'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 450));
          expect(volumePane, hasPane);
          await tester.tap(find.text('日K'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 450));
          final daily = tester.widget<CandlestickChartWithPanes>(
              find.byKey(ValueKey(('day', symbol))));
          expect(daily.data, isNotEmpty);
          expect(daily.showVolume, showVolume);
          expect(find.textContaining(RegExp('成交额 .*港元')), hasPane);
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 8));
          client.close();
        }
      }, () => client);
    });
  }
}
