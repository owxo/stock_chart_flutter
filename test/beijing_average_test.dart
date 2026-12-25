import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';

const _symbol = 'bj920982';
const _tencentRows = [
  '0930 113.79 4',
  '0931 113.92 31',
  '1001 114.32 2040',
  '1300 112.57 3798',
  '1459 111.90 6549',
  '1500 111.92 6586',
];
const _eastRows = [
  '2026-12-25 09:30,113.79,113.79,113.79,113.79,4,45516.00,113.790',
  '2026-12-25 09:31,113.78,113.92,113.99,113.20,27,311084.00,113.712',
  '2026-12-25 10:01,115.00,114.24,115.00,114.24,203,2333955.00,114.416',
  '2026-12-25 14:59,111.90,111.90,111.90,111.90,0,0.00,113.100',
  '2026-12-25 15:00,111.92,111.92,111.92,111.92,37,410074.00,113.093',
];

http.Response _tencent(
    {String symbol = _symbol,
    List<String> rows = _tencentRows,
    String day = '20261225',
    String? code,
    String? clock,
    String? previous = '113.91'}) {
  final fields = List.filled(65, '')
    ..[0] = '62'
    ..[1] = 'Jinbo'
    ..[2] = code ?? symbol.substring(2)
    ..[3] = '111.92'
    ..[4] = previous ?? ''
    ..[6] = '6586'
    ..[30] = clock ?? '${day}153232'
    ..[33] = '115.06'
    ..[34] = '111.33'
    ..[61] = 'GP';
  return http.Response(
      jsonEncode({
        'code': 0,
        'data': {
          symbol: {
            'qt': {symbol: fields},
            'data': {'date': day, 'data': rows}
          }
        }
      }),
      200);
}

http.Response _east([Map<String, dynamic> override = const {}]) =>
    http.Response(
        jsonEncode({
          'rc': 0,
          'data': {
            'code': '920982',
            'market': 0,
            'type': 81,
            'preClose': 113.91,
            'time': 1798183964,
            'trends': _eastRows,
            ...override,
          }
        }),
        200);

TencentQuoteDataSource _source(
    {http.Response Function(String)? tencent,
    required FutureOr<http.Response> Function() east,
    Duration? timeout}) {
  final source = TencentQuoteDataSource(
      timeout: timeout ?? const Duration(seconds: 8),
      client: MockClient((req) async {
        if (req.url.host == 'ifzq.gtimg.cn') {
          final symbol = req.url.queryParameters['code']!;
          return tencent?.call(symbol) ?? _tencent(symbol: symbol);
        }
        expect(req.url.host, 'push2his.eastmoney.com');
        expect(req.url.queryParameters['secid'], '0.920982');
        expect(req.url.queryParameters['ndays'], '1');
        return await east();
      }));
  addTearDown(source.close);
  return source;
}

Future<List<TencentMinutePoint>> _read(TencentQuoteDataSource source,
    {String symbol = _symbol, bool on = true}) async {
  final result =
      await source.fetchMinuteQuote(symbol, supplementBeijingAverage: on);
  expect(result.timeline, same(result.points));
  return result.points.cast<TencentMinutePoint>();
}

void main() {
  test(
      'Opt-in enriches f58 only for matching minutes without changing Tencent counters',
      () async {
    var calls = 0;
    final source = _source(east: () {
      calls++;
      return _east();
    });
    final original = await _read(source, on: false);
    expect(calls, 0);
    final points = await _read(source);
    expect(points.map((e) => e.averagePrice),
        [113.79, 113.712, null, null, 113.1, 113.093]);
    for (var i = 0; i < points.length; i++) {
      final p = points[i], o = original[i];
      expect((
        p.value,
        p.time,
        p.priceDecimals,
        p.volume,
        p.cumulativeVolume,
        p.cumulativeTurnover
      ), (
        o.value,
        o.time,
        o.priceDecimals,
        o.volume,
        o.cumulativeVolume,
        o.cumulativeTurnover
      ));
    }
    expect(points.last.volume, 37);
    expect((await _read(source, on: false)).last.averagePrice, isNull);
    expect((await _read(source)).last.averagePrice, 113.093);
    expect(calls, 1);
  });

  test(
      'No request for an index, another market, complete counters, or unconfirmed quote',
      () async {
    for (final build in <http.Response Function(String)>[
      (s) => _tencent(symbol: s, rows: ['0930 113.79 4 45516']),
      (s) => _tencent(symbol: s, clock: '20261224150000'),
      (s) => _tencent(symbol: s, code: '920981'),
      (s) => _tencent(symbol: s, previous: null),
      (s) => _tencent(symbol: s, rows: ['0930 113.79 0']),
    ]) {
      await _read(
          _source(tencent: build, east: () => fail('Unexpected enrichment')));
    }
    for (final code in ['sz000001', 'bj899050', 'bj832982']) {
      await _read(_source(east: () => fail('Unexpected enrichment')),
          symbol: code);
    }
  });

  test(
      'Mismatched venue, security, session, previous close and corrupt rows are ignored',
      () async {
    for (final patch in <Map<String, dynamic>>[
      {'code': '920981'},
      {'market': 1},
      {'type': 2},
      {'time': 1798097564},
      {'preClose': 113.90},
      {
        'trends': [_eastRows.last, _eastRows.last]
      },
      for (final broken in [
        _eastRows.last.replaceFirst('12-25', '12-24'),
        _eastRows.last.replaceFirst('15:00', '15:01'),
        _eastRows.last.replaceFirst(',111.92,111.92,', ',111.92,111.93,'),
        for (final field in ['', '-', 'Infinity', '0', '117.124'])
          _eastRows.last.replaceFirst('113.093', field),
      ])
        {
          'trends': [broken]
        },
    ]) {
      final points = await _read(_source(east: () => _east(patch)));
      expect(points.every((p) => p.averagePrice == null), isTrue,
          reason: patch.toString());
    }
  });

  test(
      'Simultaneous requests share a read and recheck corrected prices and next-day quotes',
      () async {
    var calls = 0, day = '20261225', price = '111.92';
    final source = _source(
        tencent: (_) => _tencent(day: day, rows: ['1500 $price 6586']),
        east: () async {
          calls++;
          await Future<void>.delayed(const Duration(milliseconds: 10));
          return _east();
        });
    final answers = await Future.wait([_read(source), _read(source)]);
    expect(calls, 1);
    expect(answers.every((e) => e.single.averagePrice == 113.093), isTrue);
    price = '111.91';
    expect((await _read(source)).single.averagePrice, isNull);
    expect(calls, 1);
    day = '20261228';
    price = '111.92';
    expect((await _read(source)).single.averagePrice, isNull);
    expect(calls, 2);
  });

  test(
      'Timeout, bad JSON and HTTP failures retain the Tencent result and throttle retries',
      () async {
    for (final reply in <FutureOr<http.Response> Function()>[
      () => Completer<http.Response>().future,
      () => http.Response('bad JSON', 200),
      () => http.Response('', 503),
    ]) {
      var calls = 0;
      final source = _source(
          timeout: const Duration(milliseconds: 30),
          east: () {
            calls++;
            return reply();
          });
      for (var i = 0; i < 2; i++) {
        final latest = (await _read(source)).last;
        expect(latest.value, 111.92);
        expect(latest.averagePrice, isNull);
      }
      expect(calls, 1);
    }
  });
}
