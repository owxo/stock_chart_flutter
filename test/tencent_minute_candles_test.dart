import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/src/tencent_minute_candles.dart';

void main() {
  const symbol = 'sz000001';
  const row = ['202612251500', '12.08', '12.09', '12.10', '12.07', '6638.00'];

  http.Response payload(List rows,
      {int minutes = 60,
      String code = '000001',
      String stamp = '20261225140509'}) {
    final fields = List.filled(31, '')
      ..[2] = code
      ..[30] = stamp;
    return http.Response(
        jsonEncode({
          'code': 0,
          'data': {
            symbol: {
              'm$minutes': rows,
              'qt': {symbol: fields},
            },
          },
        }),
        200);
  }

  test('Only Shanghai and Shenzhen request native minute bars', () async {
    expect(supportsTencentMinuteCandles('600519'), isTrue);
    expect(supportsTencentMinuteCandles('SZ000001'), isTrue);
    final unused = MockClient((request) async => fail('unexpected $request'));
    for (final symbol in [
      '920982',
      'bj920001',
      'hk00700',
      'usAAPL',
      'ukBARC',
      'jp7203',
      'kr005930',
      'bad'
    ]) {
      expect(supportsTencentMinuteCandles(symbol), isFalse);
      expect(
          await fetchTencentMinuteCandles(symbol, minutes: 5, client: unused),
          isEmpty);
    }
    await expectLater(
        fetchTencentMinuteCandles(symbol, minutes: 3, client: unused),
        throwsArgumentError);
    await expectLater(
        fetchTencentMinuteCandles(symbol, minutes: 5, count: 0, client: unused),
        throwsArgumentError);
  });

  test('Every period uses its native series, raw OHLC and separate live stamp',
      () async {
    for (final minutes in [1, 5, 15, 30, 60, 120]) {
      final client = MockClient((request) async {
        expect(request.url.host, 'proxy.finance.qq.com');
        expect(request.url.path, '/ifzqgtimg/appstock/app/kline/mkline');
        expect(request.url.queryParameters['param'], 'sz000001,m$minutes,,320');
        return payload([
          ['202612241500', '11.011', '11.00', '11.051', '10.984', '401.25'],
          row,
        ], minutes: minutes);
      });
      final bars = await fetchTencentMinuteCandles('000001',
          minutes: minutes, client: client);
      expect(bars, hasLength(2));
      expect(bars.first.quoteTime, isNull);
      expect(bars.first.priceDecimals, 3);
      expect(bars.first.closeDecimals, 2);
      expect(bars.first.volume, 401.25);
      final bar = bars.last;
      expect(bar.time, DateTime(2026, 12, 25, 15));
      expect(bar.quoteTime, DateTime(2026, 12, 25, 14, 5, 9));
      expect(bar.isAdjusted, isFalse);
      expect([bar.open, bar.close, bar.high, bar.low, bar.volume],
          [12.08, 12.09, 12.10, 12.07, 6638]);
    }
  });

  test('No synthetic OHLC, counters or timestamps across gaps', () async {
    final client = MockClient((request) async => payload([
          ['202612241030', '145.218', '143.989', '144.868', '143.840', '0.00'],
          ['202612241400', '10', '12', '13', '9', '-'],
          ['202612241500', '11', '11', '11', '11'],
        ]));
    final bars =
        await fetchTencentMinuteCandles(symbol, minutes: 60, client: client);
    expect(bars.map((b) => b.time.hour), [10, 14, 15]);
    expect(bars.first.open, 145.218);
    expect(bars.first.high, 144.868);
    expect(bars.map((b) => b.volume), [0, null, null]);
    expect(bars.last.quoteTime, isNull);
  });

  test('Empty responses differ from bad bars and failures can be retried',
      () async {
    final replies = [
      payload([]),
      payload([row], minutes: 1),
      payload([row], code: '000002'),
      payload([row, row]),
      payload([
        ['202602301500', '12', '12', '12', '12']
      ]),
      payload([
        ['202612251500', '12', '12', null, '12']
      ]),
      payload([
        ['202612251500', '12', 'NaN', '12', '12']
      ]),
      http.Response('{"code": -1, "data": []}', 200),
      http.Response('Unavailable', 503),
      payload([row]),
    ];
    final client = MockClient((_) async => replies.removeAt(0));
    Future<void> readEmpty() async => expect(
        await fetchTencentMinuteCandles(symbol, minutes: 60, client: client),
        isEmpty);
    await readEmpty();
    await readEmpty();
    for (var i = 0; i < 6; i++) {
      await expectLater(
          fetchTencentMinuteCandles(symbol, minutes: 60, client: client),
          throwsFormatException);
    }
    await expectLater(
        fetchTencentMinuteCandles(symbol, minutes: 60, client: client),
        throwsA(isA<http.ClientException>()));
    expect(await fetchTencentMinuteCandles(symbol, minutes: 60, client: client),
        hasLength(1));
  });
}
