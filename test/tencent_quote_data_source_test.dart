import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/src/models/candle_data.dart';
import 'package:stock_chart_flutter/src/models/line_point.dart';
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';

void main() {
  test('normalizes exchange codes and preserves quote precision', () {
    for (final code in ['sh600519', 'sz001896', 'sz300750', 'sh688981']) {
      expect(normalizeTencentSymbol(code.substring(2)), code);
      expect(tencentPriceDecimals(code), 2);
    }
    for (final code in [
      'sh510300',
      'sh588000',
      'sz159915',
      'sh110103',
      'sh111001',
      'sh113052',
      'sh118020',
      'sz123071',
      'sz127045',
      'sz128001',
    ]) {
      expect(normalizeTencentSymbol(code.substring(2)), code);
      expect(tencentPriceDecimals(code), 3);
      expect(tencentPriceDecimals(code.substring(2)), 3);
    }
    expect(normalizeTencentSymbol(' SH 000001 '), 'sh000001');
    expect(normalizeTencentSymbol('000001'), 'sz000001');
    expect(normalizeTencentSymbol('sz510300'), 'sz510300');
    for (final input in ['', 'abc', 'sh123', 'sz1234567', 'xx510300']) {
      expect(normalizeTencentSymbol(input), isEmpty);
    }
  });

  test('distinguishes application failures from successful empty responses',
      () async {
    final bodies = [
      '{"code":-1,"data":null}',
      '{"code":"500","data":{}}',
      '{"code":12,"data":[]}',
      '{"code":"-1","data":{"data":[]}}',
      '{"code":"0","data":{"data":[]}}',
      '{"data":{}}',
    ];
    final source = TencentQuoteDataSource(client: MockClient((_) async {
      return http.Response(bodies.removeAt(0), 200);
    }));
    const symbol = 'sh600519';
    await expectLater(source.fetchMinuteQuote(symbol), throwsFormatException);
    await expectLater(source.fetchFiveDayQuote(symbol), throwsFormatException);
    await expectLater(source.fetchKline(symbol, period: 'day', count: 1),
        throwsFormatException);
    await expectLater(source.fetchTrades(symbol), throwsFormatException);
    expect((await source.fetchTrades(symbol)).trades, isEmpty);
    expect((await source.fetchTrades(symbol)).trades, isEmpty);
  });

  test('convertible bond counters use ten units per lot on both exchanges',
      () async {
    final source = TencentQuoteDataSource(client: MockClient((request) async {
      final symbol = request.url.queryParameters['code']!;
      final day = {
        'date': '20261218',
        'data': ['0930 110.800 10 11080', '0931 110.830 15 16621.50'],
      };
      return http.Response(
          jsonEncode({
            'code': 0,
            'data': {
              symbol: {
                'data':
                    request.url.path.endsWith('/minute/query') ? day : [day],
              },
            },
          }),
          200);
    }));
    for (final code in ['sh113052', 'sz127045']) {
      for (final points in [
        await source.fetchMinuteLine(code),
        await source.fetchFiveDayLine(code),
      ]) {
        final minutes = points.cast<TencentMinutePoint>();
        expect(minutes.map((point) => point.volume), [10, 5]);
        expect(minutes.first.averagePrice, closeTo(110.80, 0.0001));
        expect(minutes.last.averagePrice, closeTo(110.81, 0.0001));
      }
    }
  });

  test('fetchMinuteLine derives minute changes from Tencent JSONP counters',
      () async {
    final client = MockClient((request) async {
      expect(request.url.host, 'ifzq.gtimg.cn');
      expect(request.url.path, '/appstock/app/minute/query');
      expect(request.url.queryParameters['code'], 'sz000001');

      return http.Response(
        'min_data_sz000001=${jsonEncode({
              'data': {
                'sz000001': {
                  'data': {
                    'date': '20260620',
                    'data': [
                      '0931 10.25 30 30700',
                      '0930 10.20 10 10200',
                      '0932 10.25 30 30700',
                      '0933 10.26 NaN Infinity',
                      '0934 10.27 35 35835',
                      '0935 10.28 34 35335',
                      '0936 10.29 36 37393',
                      '0937 10.29 36 0',
                    ],
                  },
                },
              },
            })};',
        200,
      );
    });
    final source = TencentQuoteDataSource(client: client);

    final points = await source.fetchMinuteLine('sz000001');

    expect(points.first,
        LinePoint(time: DateTime(2026, 6, 20, 9, 30), value: 10.20));
    final minutes = points.cast<TencentMinutePoint>();
    expect(minutes.map((point) => point.volume),
        [10, 20, 0, null, null, null, 2, 0]);
    expect(minutes.first.averagePrice, closeTo(10.20, 0.0001));
    expect(minutes[1].averagePrice, closeTo(10.233333, 0.0001));
    expect(minutes[3].averagePrice, isNull);
    expect(minutes.last.averagePrice, isNull);
  });

  test('fetchFiveDayLine derives volume and average price for each trading day',
      () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/appstock/app/day/query');

      return http.Response(
        jsonEncode({
          'data': {
            'sz000001': {
              'data': [
                {
                  'date': '20260620',
                  'data': ['0930 10.20 4 4080'],
                },
                {
                  'date': '2026-06-19',
                  'data': ['0930 10.10 10 10100', '0931 10.15 12 12130'],
                },
              ],
            },
          },
        }),
        200,
      );
    });
    final source = TencentQuoteDataSource(client: client);

    final points = await source.fetchFiveDayLine('sz000001');

    expect(points.length, 3);
    expect(points.first,
        LinePoint(time: DateTime(2026, 6, 19, 9, 30), value: 10.10));
    expect(points.last,
        LinePoint(time: DateTime(2026, 6, 20, 9, 30), value: 10.20));
    final minutes = points.cast<TencentMinutePoint>();
    expect(minutes.map((point) => point.volume), [10, 2, 4]);
    expect(minutes[1].averagePrice, closeTo(12130 / 1200, 0.0001));
    expect(minutes.last.averagePrice, closeTo(10.20, 0.0001));
  });

  test('omits a rounded B-share average without changing quotes or volume',
      () async {
    const symbol = 'sh900921';
    const day = {
      'date': '20261218',
      'data': [
        '0930 0.163 0 0.000',
        '0931 0.166 1 17.00',
        '0932 0.166 1 17.00',
        '0954 0.165 131 2162.00',
      ],
    };
    final source = TencentQuoteDataSource(client: MockClient((request) async {
      return http.Response(
          jsonEncode({
            'data': {
              symbol: {
                'data':
                    request.url.path.endsWith('/minute/query') ? day : [day],
              },
            },
          }),
          200);
    }));
    for (final points in [
      await source.fetchMinuteLine(symbol),
      await source.fetchFiveDayLine(symbol),
    ]) {
      final minutes = points.cast<TencentMinutePoint>();
      expect(minutes.map((p) => p.value), [0.163, 0.166, 0.166, 0.165]);
      expect(minutes.map((p) => p.volume), [0, 1, 0, null]);
      expect(minutes.take(3).map((p) => p.averagePrice), everyElement(isNull));
      expect(minutes.map((p) => p.averagePriceWithheld),
          [false, true, true, false]);
      expect(minutes.last.averagePrice, closeTo(2162 / 13100, 1e-10));
    }
  });

  test('validates averages only against a covering same-day snapshot',
      () async {
    const symbol = 'sh900901';
    final fields = List<String>.filled(35, '')
      ..[30] = '20261218100000'
      ..[33] = '0.510'
      ..[34] = '0.500';
    final source = TencentQuoteDataSource(client: MockClient((_) async {
      return http.Response(
          jsonEncode({
            'data': {
              symbol: {
                'qt': {symbol: fields},
                'data': [
                  {
                    'date': '20261218',
                    'data': [
                      '0931 0.510 7 357.00',
                      '0932 0.505 20 1024.00',
                      '0933 0.505 30 1485.00',
                      '1030 0.515 400 20480.00',
                    ],
                  },
                  {
                    'date': '20261217',
                    'data': ['0931 0.522 20 1044.00'],
                  },
                ],
              },
            },
          }),
          200);
    }));
    final minutes =
        (await source.fetchFiveDayLine(symbol)).cast<TencentMinutePoint>();
    expect(
        minutes.map((p) => p.averagePrice), [0.522, 0.510, null, null, 0.512]);
    expect(minutes.map((p) => p.averagePriceWithheld),
        [false, false, true, true, false]);
  });

  test('normalizes share counters and handles missing or paused minutes',
      () async {
    final client = MockClient((_) async => http.Response(
          jsonEncode({
            'data': {
              'sh688981': {
                'data': {
                  'date': '20261204',
                  'data': [
                    '0930 100.00 123 12300',
                    '0932 100.00 200 20000',
                    '0933 100.00 251 25100',
                    '1130 100.00 300 30000',
                    '1300 100.00 300 30000',
                    '1500 100.00 400 40000',
                    '1506 100.00 401 40100',
                  ],
                },
              },
            },
          }),
          200,
        ));
    final source = TencentQuoteDataSource(client: client);

    final points = await source.fetchMinuteLine('sh688981');
    final minutes = points.cast<TencentMinutePoint>();
    expect(minutes.map((point) => point.volume),
        [1.23, null, 0.51, null, 0, null, 0.01]);
    expect(minutes.map((point) => point.averagePrice), everyElement(100));
  });

  test('fetchKline parses Tencent kline data', () async {
    final client = MockClient((request) async {
      expect(request.url.scheme, 'https');
      expect(request.url.host, 'proxy.finance.qq.com');
      expect(request.url.path, '/ifzqgtimg/appstock/app/newfqkline/get');
      expect(request.url.queryParameters['param'], 'sz000001,day,,,2,qfq');

      return http.Response(
        jsonEncode({
          'data': {
            'sz000001': {
              'qfqday': [
                ['2026-06-19', '10', '11', '12', '9', '1000'],
                ['2026-06-20', '11', '10', '12', '9.5', '1200'],
              ],
            },
          },
        }),
        200,
      );
    });
    final source = TencentQuoteDataSource(client: client);

    final candles = await source.fetchKline(
      'sz000001',
      period: 'day',
      count: 2,
    );

    expect(
      candles,
      equals([
        CandleData(
          time: DateTime(2026, 6, 19),
          open: 10,
          high: 12,
          low: 9,
          close: 11,
          volume: 1000,
        ),
        CandleData(
          time: DateTime(2026, 6, 20),
          open: 11,
          high: 12,
          low: 9.5,
          close: 10,
          volume: 1200,
        ),
      ]),
    );
  });

  test('Historical OHLC values must be finite, including adjusted prices',
      () async {
    const code = 'sz000001';
    final source = TencentQuoteDataSource(client: MockClient((request) async {
      final period = request.url.queryParameters['param']!.split(',')[1];
      return http.Response(
          jsonEncode({
            'data': {
              code: {
                'qfq$period': [
                  ['2026-06-10', '-1', '0', '0', '-2', '0'],
                  ['2026-06-11', 'NaN', '11', '12', '9', '1000'],
                  ['2026-06-12', '10', 'Infinity', '12', '9', '1000'],
                  ['2026-06-15', '10', '11', '1e999', '9', '1000'],
                  ['2026-06-16', '10', '11', '12', '-Infinity', '1000'],
                  ['2026-06-17', '10', '11', '12', '9', 'NaN'],
                  ['2026-06-18', '10', '11', '12', '9', 'Infinity'],
                  ['2026-06-19', '10', '11', '12', '9', '-1'],
                  ['2026-06-22', '10', '11', '12', '9', 1000],
                ]
              }
            }
          }),
          200);
    }));
    addTearDown(source.close);
    for (final period in ['day', 'week', 'month']) {
      final data = await source.fetchKline(code, period: period, count: 9);
      expect(data.map((c) => c.time.day), [10, 17, 18, 19, 22]);
      expect(data.first.open, -1);
      expect(data.first.close, 0);
      expect(data.map((c) => c.volume), [0, null, null, null, 1000]);
    }
  });

  test('throws for non-success HTTP status', () async {
    final client = MockClient((_) async => http.Response('not found', 404));
    final source = TencentQuoteDataSource(client: client);

    expect(
      () => source.fetchMinuteLine('sz000001'),
      throwsA(isA<Exception>()),
    );
  });
}
