import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';

const _apple = {
  'tag': 'after',
  'time': '2026-12-24 17:01:00',
  'season': 'EST',
  'last': '345.53',
  'netchange': '-0.14',
  'pct': '-0.04',
  'volume': '12929927',
};

Future<TencentMinuteQuote> _load({
  String symbol = 'usAAPL.OQ',
  String code = 'AAPL.OQ',
  String close = '345.67',
  String currency = 'USD',
  String status = '',
  String stamp = '2026-12-24 13:00:01',
  String day = '20261224',
  Object? extended = _apple,
  bool fiveDay = false,
}) async {
  final quote = List.filled(41, '')
    ..[0] = 'delay'
    ..[2] = code
    ..[3] = close
    ..[4] = '342.43'
    ..[6] = '12929927'
    ..[30] = stamp
    ..[35] = currency
    ..[40] = status;
  final session = {
    'date': day,
    'data': ['0930 343.25 115090', '1600 $close 12929927'],
  };
  final client = MockClient((request) async {
    expect(request.url.queryParameters['code'], symbol);
    return http.Response(
        jsonEncode({
          'data': {
            symbol: {
              'data': fiveDay
                  ? [
                      session,
                      {
                        'date': '20261218',
                        'data': ['1600 337.76 1000']
                      }
                    ]
                  : session,
              'qt': {symbol: quote},
              'pandata': extended,
            },
          },
        }),
        200);
  });
  final source = TencentQuoteDataSource(client: client);
  addTearDown(client.close);
  addTearDown(source.close);
  return fiveDay
      ? source.fetchFiveDayQuote(symbol)
      : source.fetchMinuteQuote(symbol);
}

void main() {
  for (final fiveDay in [false, true]) {
    test(
        '${fiveDay ? "dayus" : "UsMinute"} keeps one after-hours quote outside the session',
        () async {
      final quote = await _load(fiveDay: fiveDay);
      final after = quote.extendedQuote!;
      expect(after.code, 'AAPL.OQ');
      expect(after.time, DateTime(2026, 12, 24, 17, 1));
      expect(after.timeZone, 'EST');
      expect(after.last, 345.53);
      expect(after.regularClose, 345.67);
      expect(after.change, -.14);
      expect(after.changePercent, -.04);
      expect(after.decimals, 2);
      expect(after.percentDecimals, 2);
      expect(quote.snapshot!.delayed, isTrue);
      expect(quote.snapshot!.last, 345.67);
      expect(quote.snapshot!.volume, 12929927);
      expect(quote.timeline.length, fiveDay ? 3 : 2);
      expect(quote.points.last.time, DateTime(2026, 12, 24, 16));
      expect(quote.points.last.value, 345.67);
    });
  }

  test(
      'Short tickers bind to the identified listing and keep sub-cent precision',
      () async {
    final quote = await _load(
        symbol: 'usAAPL',
        stamp: '2026-06-25 16:00:01',
        day: '20260625',
        close: '1.000',
        extended: {
          'tag': 'after',
          'season': 'EDT',
          'time': '2026-06-25 19:59:59',
          'last': '1.00123',
          'netchange': '0.00123',
          'pct': '0.123',
        });
    final after = quote.extendedQuote!;
    expect(after.code, 'AAPL.OQ');
    expect(after.timeZone, 'EDT');
    expect(after.decimals, 5);
    expect(after.percentDecimals, 3);
    expect(after.change, .00123);
    expect(after.changePercent, .123);
  });

  test('A 14:00 after-hours quote is valid only on an early close', () async {
    final short =
        await _load(extended: {..._apple, 'time': '2026-12-24 14:00:00'});
    expect(short.extendedQuote?.time, DateTime(2026, 12, 24, 14));
    final normal = await _load(
        day: '20261223',
        stamp: '2026-12-23 13:00:01',
        extended: {..._apple, 'time': '2026-12-23 14:00:00'});
    expect(normal.extendedQuote, isNull);
  });

  test('Missing or malformed after-hours fields leave regular prices intact',
      () async {
    for (final invalid in <Object?>[
      null,
      [],
      'after',
      {},
      for (final patch in [
        {'code': 'TSLA.OQ'},
        {'tag': 'pre'},
        {'tag': 'night'},
        {'time': '2026-12-23 17:00:00'},
        {'time': '2026-12-25 17:00:00'},
        {'time': '2026-12-24 12:59:59'},
        {'time': '2026-12-24 20:00:01'},
        {'time': '2026-12-24 17:60:00'},
        {'time': ''},
        {'season': 'UTC'},
        {'last': '0'},
        {'last': 'NaN'},
        {'last': '345.5300001'},
        {'netchange': 'Infinity'},
        {'netchange': '+0.14'},
        {'pct': '-0.14'},
        {'pct': ''},
      ])
        {..._apple, ...patch},
    ]) {
      final quote = await _load(extended: invalid);
      expect(quote.extendedQuote, isNull, reason: '$invalid');
      expect(quote.snapshot!.last, 345.67);
      expect(quote.points, hasLength(2));
    }
  });

  test(
      'Rejects mismatched listings, currencies, days and inactive or stale quotes',
      () async {
    final wrong = await _load(code: 'AAPL.N');
    expect(wrong.issue, TencentSymbolIssue.wrongVenue);
    expect(wrong.extendedQuote, isNull);
    for (final quote in [
      await _load(symbol: 'usDJI', code: '.DJI'),
      await _load(symbol: 'ukHSBA', code: 'HSBA'),
      await _load(status: 'S'),
      await _load(currency: 'GBP'),
      await _load(close: '345.60'),
      await _load(stamp: '2026-12-23 16:00:00'),
      await _load(stamp: '2026-12-24 08:01:00'),
      await _load(stamp: '2026-12-24 17:01:00'),
      await _load(day: '20261225', fiveDay: true),
    ]) {
      expect(quote.extendedQuote, isNull);
    }
  });
}
