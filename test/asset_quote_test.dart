import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart'
    show HongKongDepth, HongKongDepthLevel, TencentStockChartPage;

// Relevant fields and adjacent minutes from the 2026-12-25 Tencent captures.
// Do not combine the estimate and premium from different snapshots.
List<String> _fields(String symbol, String kind, String last, String time) =>
    List.filled(79, '')
      ..[2] = symbol.substring(2)
      ..[3] = last
      ..[30] = '20261225$time'
      ..[61] = kind;

Future<TencentMinuteQuote> _quote(String symbol, List<String> fields,
    [List<String> lines = const []]) async {
  final source = TencentQuoteDataSource(client: MockClient((req) async {
    expect(req.url.queryParameters['code'], symbol);
    return http.Response(
        jsonEncode({
          'code': 0,
          'data': {
            symbol: {
              'qt': {symbol: fields},
              'data': {'date': '20261225', 'data': lines}
            }
          }
        }),
        200);
  }));
  try {
    return await source.fetchMinuteQuote(symbol);
  } finally {
    source.close();
  }
}

void main() {
  test('ETF indicative value and premium preserve the matching snapshot',
      () async {
    for (final (code, last, time, premium, iopv) in [
      ('sh510300', '3.978', '150439', '-0.11', '3.9823'),
      ('sh518880', '7.407', '150431', '-0.02', '7.4082'),
      ('sh518880', '7.407', '150101', '-0.00', '7.4072'),
    ]) {
      final fields = _fields(code, 'ETF', last, time)
        ..[77] = premium
        ..[78] = iopv;
      final snapshot = (await _quote(code, fields)).snapshot!;
      expect(snapshot.fundValue,
          (iopv: double.parse(iopv), premium: double.parse(premium)));
      expect(
          snapshot.time,
          DateTime(2026, 12, 25, 15, int.parse(time.substring(2, 4)),
              int.parse(time.substring(4))));
      expect(isTencentBond(code), isFalse);
    }
  });

  test('Unpaired, nonfinite, mismatched and stale ETF fields are not estimated',
      () async {
    const symbol = 'sh510300';
    final valid = _fields(symbol, 'ETF', '3.978', '150439')
      ..[77] = '-0.11'
      ..[78] = '3.9823';
    for (final fields in [
      valid.take(77).toList(),
      valid.take(78).toList(),
      for (final bad in ['', 'NaN', 'Infinity', '-', '-0.02'])
        [...valid]..[77] = bad,
      for (final bad in ['', '0', '-1', 'NaN', 'Infinity', '7.4082'])
        [...valid]..[78] = bad,
      [...valid]..[61] = 'GP-A',
      [...valid]
        ..[77] = '3.9823'
        ..[78] = '-0.11',
    ]) {
      final snapshot = (await _quote(symbol, fields)).snapshot!;
      expect(snapshot.last, 3.978);
      expect(snapshot.fundValue, isNull, reason: fields.skip(61).toString());
    }
    final badClock = [...valid]..[30] = '';
    expect((await _quote(symbol, badClock)).snapshot, isNull);
    final wrongFund = [...valid]..[2] = '518880';
    final quote = await _quote(symbol, wrongFund);
    expect(quote.snapshot, isNull);
    expect(quote.orderBook, isNull);
  });

  test('Treasury keeps its post-15:00 minutes and ten-unit counter', () async {
    const symbol = 'sh019746';
    final quote =
        await _quote(symbol, _fields(symbol, 'ZQ-GZ', '114.266', '150448'), [
      '0930 114.363 0 0.000',
      '1504 114.266 169300 193309612.00',
      '1505 114.266 169300 193309612',
    ]);
    final minutes = quote.points.cast<TencentMinutePoint>();
    expect(isTencentBond(symbol), isTrue);
    expect(minutes.map((p) => p.lateBondClose), everyElement(isTrue));
    expect(minutes.last.time, DateTime(2026, 12, 25, 15, 5));
    expect(minutes.last.volume, 0);
    expect(minutes.last.averagePrice, closeTo(193309612 / 169300 / 10, 1e-8));
    expect(minutes[1].volume, isNull);
  });

  test('Convertible bond turnover uses 10 units per lot and normal close',
      () async {
    const symbol = 'sh113052';
    final quote =
        await _quote(symbol, _fields(symbol, 'ZQ-KZZ', '110.702', '150430'), [
      '0930 110.545 681 752811.00',
      '0931 110.604 4001 4424577.00',
      '1459 110.701 975024 1080275360.00',
      '1500 110.702 976678 1082106369.00',
    ]);
    final minutes = quote.points.cast<TencentMinutePoint>();
    expect(isTencentBond(symbol), isTrue);
    expect(isTencentBond('sz127045'), isTrue);
    expect(isTencentBond('sh204001'), isFalse);
    expect(minutes.map((p) => p.lateBondClose), everyElement(isFalse));
    expect(minutes.map((p) => p.volume), [681, 3320, null, 1654]);
    expect(minutes.last.averagePrice, closeTo(1082106369 / 976678 / 10, 1e-8));
    expect(minutes.last.priceDecimals, 3);
  });

  test('Mainland index turnover never produces an average constituent price',
      () async {
    for (final (code, last, first, second) in [
      (
        'sh000001',
        '3557.74',
        '0930 3577.83 3299615 3566335329.90',
        '0931 3583.36 15832579 19999457980.60'
      ),
      (
        'sh000300',
        '3902.84',
        '0930 3918.15 545292 1389050937.50',
        '0931 3922.52 3743782 8395068144.90'
      ),
    ]) {
      final quote = await _quote(
          code, _fields(code, 'ZS', last, '150400'), [first, second]);
      final minutes = quote.points.cast<TencentMinutePoint>();
      expect(minutes, hasLength(2));
      expect(minutes.last.cumulativeTurnover, greaterThan(0));
      expect(minutes.map((p) => p.averagePrice), everyElement(isNull));
      expect(quote.snapshot!.fundValue, isNull);
    }
  });

  test(
      'Longbridge books require all ten ordered price levels and retain receipt time',
      () {
    final instant = DateTime.utc(2026, 12, 25, 7);
    HongKongDepth? parse(Object? payload) =>
        HongKongDepth.tryLongbridge(payload, receivedAt: instant);
    List<Map<String, Object>> rows(bool buy) => [
          for (int i = 1; i <= 10; i++)
            {
              'position': i,
              'price': (buy ? 200 - i : 200 + i).toString(),
              'volume': '${500 * i}',
              'order_num': i
            }
        ];
    final data = {'symbol': '700.HK', 'bid': rows(true), 'ask': rows(false)};
    final depth = parse(data)!;
    expect(depth.symbol, 'hk00700');
    expect(depth.bids.last.shares, 5000);
    expect(depth.asks.first.orders, 1);
    expect(depth.receivedAt, instant);
    expect(depth.quoteTime, isNull);
    expect(depth.isSample, isFalse);
    for (final bad in [
      {...data, 'symbol': 'AAPL.US'},
      {...data, 'bid': rows(true).take(1).toList()},
      {...data, 'ask': rows(false)..[1]['position'] = 1},
      {...data, 'ask': rows(false)..[2]['price'] = '199'},
      {...data, 'bid': rows(true)..[2]['volume'] = '0'},
      {...data, 'bid': rows(true)..[0]['price'] = 'NaN'},
    ]) {
      expect(parse(bad), isNull);
    }
  });

  testWidgets(
      'Supplied depth does not overwrite a newer quote or cross listings',
      (tester) async {
    const code = 'hk00700';
    final time = DateTime.utc(2026, 12, 24, 3, 45);
    final bids = List.generate(10, (i) => HongKongDepthLevel(200.0 - i, 100));
    final asks = List.generate(10, (i) => HongKongDepthLevel(201.0 + i, 100));
    HongKongDepth depth(int seconds, {int? quote}) => HongKongDepth(
        symbol: code,
        source: '测试行情',
        receivedAt: time.add(Duration(seconds: seconds)),
        quoteTime: quote == null ? null : time.add(Duration(seconds: quote)),
        bids: bids,
        asks: asks);
    Future<void> show(String symbol, HongKongDepth? book) async {
      await tester.pumpWidget(MaterialApp(
          home: Center(
              child: SizedBox(
                  width: 390,
                  child: TencentStockChartPage.embedded(
                      symbol: symbol, hongKongDepth: book)))));
      await tester.pumpAndSettle();
    }

    await http.runWithClient(() async {
      await show(code, depth(9));
      expect(find.text('测试行情 · 接收时间'), findsOneWidget);
      expect(find.text('2026-12-24 11:45:09'), findsOneWidget);
      expect(find.text('卖10'), findsOneWidget);
      await show(code, depth(8));
      expect(find.text('2026-12-24 11:45:09'), findsOneWidget);
      await show(code, depth(12, quote: 10));
      expect(find.text('测试行情 · 报价时间'), findsOneWidget);
      expect(find.text('2026-12-24 11:45:10'), findsOneWidget);
      await show(code, depth(15, quote: 9));
      expect(find.text('2026-12-24 11:45:10'), findsOneWidget);
      await show(code, null);
      expect(find.text('卖10'), findsNothing);
      expect(find.text('分时明细'), findsOneWidget);
      await show('hk01211', depth(20));
      expect(find.text('卖10'), findsNothing);
      expect(find.text('分时明细'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
        () => MockClient((req) async {
              final symbol = req.url.queryParameters['code'];
              return http.Response(
                  jsonEncode({
                    'code': 0,
                    'data': {
                      if (symbol != null &&
                          req.url.path.endsWith('/minute/query'))
                        symbol: {
                          'data': {
                            'date': '20261224',
                            'data': ['0930 195.0 10 1950']
                          }
                        }
                    }
                  }),
                  200);
            }));
  });
}
