import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';
import 'package:stock_chart_flutter/src/models/candle_data.dart';

// Selected quote fields observed on Dec 24–25, 2026. Slots differ by market.
List<String> _fields(String symbol, Map<int, String> values, {int width = 83}) {
  final fields = List.filled(width, '')
    ..[2] = symbol.substring(2)
    ..[30] = '20261225160136';
  for (final field in values.entries) {
    if (field.key < width) fields[field.key] = field.value;
  }
  return fields;
}

Future<TencentSnapshot> _read(String symbol, Map<int, String> values,
    {int width = 83}) async {
  final fields = _fields(symbol, values, width: width);
  final source = TencentQuoteDataSource(
      client: MockClient((req) async => http.Response(
          jsonEncode({
            'code': 0,
            'data': {
              symbol: {
                'qt': {symbol: fields}
              }
            }
          }),
          200)));
  addTearDown(source.close);
  return (await source.fetchSnapshot(symbol)).snapshot!;
}

const _bank = {
  0: '51',
  3: '12.06',
  4: '12.06',
  6: '800925',
  7: '407660',
  8: '393265',
  33: '12.13',
  34: '12.01',
  35: '12.06/800925/968212327',
  36: '800925',
  37: '96821',
  38: '0.41',
  39: '5.38',
  43: '1.00',
  44: '2340.33',
  45: '2340.35',
  46: '0.49',
  47: '13.27',
  48: '10.85',
  49: '0.63',
  51: '12.09',
  52: '4.48',
  53: '5.49',
  57: '96821.2327',
  58: '58.8528',
  59: '488',
  61: 'GP-A',
  64: '5.05',
  72: '19405684991',
  73: '19405918198',
  74: '27.20',
  82: 'CNY'
};

Future<List<CandleData>> _history(String symbol, Map<int, String> quote,
    Map<String, Map<String, String>> actions,
    {String first = '2025-12-25',
    String last = '2026-12-25',
    String period = 'day'}) async {
  int requests = 0;
  // Only action dates, period bounds and a day with an empty action slot
  // are needed. An older dividend on the boundary must not enter the sum.
  List<Object> row(String date, Map<String, String> action) =>
      [date, quote[3]!, quote[3]!, quote[3]!, quote[3]!, 100, action];
  final source = TencentQuoteDataSource(client: MockClient((request) async {
    requests++;
    expect(request.url.path, endsWith('/newfqkline/get'));
    return http.Response.bytes(
        utf8.encode(jsonEncode({
          'code': 0,
          'data': {
            symbol: {
              'qt': {symbol: _fields(symbol, quote)},
              'qfq$period': [
                row(first, {'cqr': first, 'FHcontent': '10派1元', 'fh_sh': '1'}),
                for (final a in actions.entries) row(a.key, a.value),
                row(last, {})
              ]
            }
          }
        })),
        200,
        headers: const {'content-type': 'text/html; charset=utf-8'});
  }));
  addTearDown(source.close);
  final result = await source.fetchKline(symbol, period: period, count: 320);
  expect(requests, 1);
  return result;
}

Map<String, String> _cash(String date, String amount) =>
    {'cqr': date, 'FHcontent': '10派$amount元', 'fh_sh': amount};

void main() {
  test(
      'Trailing dividends sum actual ex-date actions and verify the independently reported yield',
      () async {
    for (final (symbol, price, rate, events, expected) in [
      (
        'sz000001',
        '12.06',
        '5.05',
        {'2026-06-12': '3.6', '2026-09-24': '2.49'},
        .609
      ),
      (
        'sh600519',
        '1531.49',
        '3.50',
        {'2026-06-26': '280.242', '2026-12-18': '256'},
        53.6242
      ),
      ('sz002594', '74.70', '0.48', {'2026-07-31': '3.58'}, .358),
      (
        'sh600036',
        '44.09',
        '4.57',
        {'2026-01-16': '10.13', '2026-07-10': '10.03'},
        2.016
      ),
      ('sz000858', '75.68', '3.41', {'2026-07-16': '25.7969'}, 2.57969),
    ]) {
      final fields = {3: price, 61: 'GP-A', 64: rate, 82: 'CNY'};
      final q = await _read(symbol, fields);
      final daily = await _history(symbol, fields,
          {for (final e in events.entries) e.key: _cash(e.key, e.value)});
      expect(q.dividendYieldTtmPercent, double.parse(rate));
      expect(tencentDividendTtm(symbol, q, daily), closeTo(expected, 1e-10));
      expect(tencentDividendTtm(symbol, q, daily.take(1).toList()), isNull);
    }
  });

  test(
      'Dividends reject stale dates, short history, mixed actions and rounded-yield mismatches',
      () async {
    const code = 'sz000001', date = '2026-06-12';
    final events = {
      date: _cash(date, '3.6'),
      '2026-09-24': _cash('2026-09-24', '2.49')
    };
    final q = await _read(code, _bank);
    final good = await _history(code, _bank, events);
    expect(tencentDividendTtm('sh000001', q, good), isNull);
    expect(tencentDividendTtm(code, null, good), isNull);
    expect(tencentDividendTtm(code, q, []), isNull);
    for (final changes in [
      {64: '4.99'},
      {64: 'NaN'},
      {64: '-1'},
      {30: '20261224153100'},
      {3: '12.50'},
      {61: 'ETF'},
      {40: 'D'}
    ]) {
      expect(
          tencentDividendTtm(
              code, await _read(code, {..._bank, ...changes}), good),
          isNull);
    }
    for (final bad in [
      await _history(code, _bank, events, first: '2025-12-26'),
      await _history(code, _bank, events, last: '2026-12-24'),
      await _history(code, _bank, events, period: 'week'),
      await _history(code, _bank, {date: events[date]!}),
      for (final change in [
        {'cqr': '2026-06-11'},
        {'fh_sh': '3.5'},
        {'fh_sh': 'Infinity'},
        {'FHcontent': '10转2股, 10派3.6元'},
        {'hgcgContent': '拆股'},
      ])
        await _history(code, _bank, {
          ...events,
          date: {...events[date]!, ...change}
        })
    ]) {
      expect(tencentDividendTtm(code, q, bad), isNull);
    }
  });

  test(
      'Mainland caps and amount use yuan while percent values retain percentage points',
      () async {
    final q = await _read('sz000001', _bank);
    expect(q.marketCap, 234035000000);
    expect(q.floatMarketCap, 234033000000);
    expect(q.turnoverAmount, 968212327);
    expect(q.turnoverPercent, .41);
    expect(q.peRatio, 5.38);
    expect(q.peTtm, 5.38);
    expect(q.volumeRatio, .63);
    expect(q.amplitudePercent, 1);
    expect(q.limitUp, 13.27);
    expect(q.limitDown, 10.85);
    expect(q.high52Week, isNull);
    expect(q.low52Week, isNull);
    expect(q.averagePrice, 12.09);
    expect(q.outerVolume, 407660);
    expect(q.innerVolume, 393265);
    expect(q.totalShares, 19405918198);
    expect(q.floatShares, 19405684991);
    expect(q.staticPe, 5.49);
    expect(q.dynamicPe, 4.48);
    expect(q.priceToBook, .49);
    expect(q.afterHoursAmount, 588528);
    expect(q.afterHoursVolume, 488);
    expect(q.bidAskImbalancePercent, 27.2);
    final bj = await _read('bj920982', {
      3: '111.92',
      6: '6586',
      35: '111.92/6586/74477640',
      36: '6586',
      37: '7447.76',
      38: '1.19',
      39: '30.34',
      44: '62.08',
      45: '132.82',
      49: '1.08',
      57: '7447.7640',
      61: 'GP',
      72: '55465106',
      73: '118672583',
      82: 'CNY'
    });
    expect(bj.marketCap, 13282000000);
    expect(bj.volumeRatio, 1.08);
    expect(bj.turnoverAmount, 74477640);
  });

  test('STAR shares have no extra lot multiplier in fixed-price trading',
      () async {
    final q = await _read('sh688981', {
      3: '115.50',
      6: '34668432',
      7: '19892559',
      8: '14775873',
      35: '115.50/34668432/3960780633',
      36: '34668432',
      37: '396078',
      57: '396078.0633',
      58: '237.4565',
      59: '20559',
      61: 'GP-A-KCB',
      82: 'CNY'
    });
    expect(q.afterHoursAmount, 2374565);
    expect(q.afterHoursVolume, 20559);
    expect(q.outerVolume, 19892559);
    expect(q.innerVolume, 14775873);
  });

  test(
      'Reject inconsistent limits, amounts, volume pairs and invalid commission ratio',
      () async {
    final q = await _read('sz000001', {
      ..._bank,
      7: '407',
      47: '12.08',
      51: '19.55',
      52: 'NaN',
      53: '-Infinity',
      58: '0.005',
      74: '-101.01'
    });
    expect(q.limitUp, isNull);
    expect(q.limitDown, isNull);
    expect(q.averagePrice, isNull);
    expect(q.outerVolume, isNull);
    expect(q.innerVolume, isNull);
    expect(q.staticPe, isNull);
    expect(q.dynamicPe, isNull);
    expect(q.afterHoursAmount, isNull);
    expect(q.afterHoursVolume, isNull);
    expect(q.bidAskImbalancePercent, isNull);
    expect(q.peTtm, 5.38);
  });

  test('Domestic bonds and ETFs never expose equity earnings or mix lot sizes',
      () async {
    for (final (code, kind, price, volume, amount, ratio, rate) in [
      ('sh510300', 'ETF', '3.978', 9364673, 3743613571, .36, 1.38),
      ('sh113052', 'ZQ-KZZ', '110.702', 976678, 1082106369, 1.77, 2.36),
      ('sz127045', 'ZQ-KZZ', '107.804', 190648, 205765276, 1.38, 2.00),
      ('sh019746', 'ZQ-GZ', '114.247', 175700, 200622049, 1.28, null)
    ]) {
      final q = await _read(code, {
        3: price,
        6: '$volume',
        35: '$price/$volume/$amount',
        36: '$volume',
        37: '${(amount / 10000).round()}',
        38: rate?.toString() ?? '',
        39: '99',
        44: '2697.20',
        45: '2697.20',
        49: '$ratio',
        57: '${amount / 10000}',
        61: kind,
        82: 'CNY'
      });
      expect(q.turnoverAmount, amount);
      expect(q.peTtm, isNull);
      expect(q.peRatio, isNull);
      expect(q.marketCap, kind == 'ETF' ? 269720000000 : null);
      expect(q.volumeRatio, ratio);
      expect(q.turnoverPercent, rate);
    }
  });

  test(
      'HK 52-week low and placeholder counters do not supply volume ratio and turnover',
      () async {
    final q = await _read('hk01211', {
      3: '57.050',
      4: '56.550',
      6: '6821037.0',
      33: '57.150',
      34: '55.900',
      35: '57.050',
      36: '6821037.0',
      37: '386657463.820',
      38: '0',
      39: '14.40',
      43: '2.21',
      44: '2101.3797',
      45: '5201.3612',
      48: '112.989',
      49: '52.450',
      50: '0.35',
      59: '0.19',
      63: 'GP',
      69: '9117197565.00',
      70: '3683400000.00',
      73: '56.686',
      75: 'HKD'
    });
    expect(q.marketCap, closeTo(520136120000, 0.01));
    expect(q.floatMarketCap, closeTo(210137970000, 0.01));
    expect(q.volumeRatio, .35);
    expect(q.turnoverPercent, .19);
    expect(q.turnoverAmount, 386657463.82);
    expect(q.averagePrice, closeTo(56.68602352, 1e-8));
    expect(q.high52Week, 112.989);
    expect(q.low52Week, 52.45);
    expect(q.peRatio, 14.4);
    expect(q.peTtm, isNull);
    expect(q.amplitudePercent, 2.21);
    expect(q.limitUp, isNull);
    expect(q.innerVolume, isNull);
    expect(q.totalShares, 9117197565);
    expect(q.floatShares, 3683400000);
  });

  test('US quote units are dollars and UK GBX capitalization stays in pence',
      () async {
    final tsla = await _read('usTSLA.OQ', {
      0: 'delay',
      3: '393.52',
      4: '394.02',
      6: '13762933',
      33: '399.50',
      34: '393.00',
      35: 'USD',
      36: '13762933',
      37: '5434690868',
      38: '0.35',
      39: '432.44',
      43: '1.65',
      44: '12788.88413',
      45: '15554.89307',
      48: '489.09',
      49: '297.38',
      50: '-1680',
      56: 'GP',
      62: '3952757946',
      63: '3249868909',
      64: '0.66',
      67: '394.88'
    });
    expect(tsla.marketCap, closeTo(1555489307000, .01));
    expect(tsla.floatMarketCap, closeTo(1278888413000, .01));
    expect(tsla.turnoverAmount, 5434690868);
    expect(tsla.volumeRatio, isNull);
    expect(tsla.dividendYieldTtmPercent, isNull);
    expect(tsla.averagePrice, closeTo(394.87882910, 1e-8));
    expect(tsla.high52Week, 489.09);
    expect(tsla.low52Week, 297.38);
    expect(tsla.limitUp, isNull);
    expect(tsla.limitDown, isNull);
    expect(tsla.totalShares, 3952757946);
    expect(tsla.floatShares, 3249868909);
    expect(tsla.peRatio, 432.44);
    expect(tsla.peTtm, isNull);
    final uk = await _read('ukHSBA', {
      3: '1230.60',
      4: '1218.00',
      6: '4131371',
      33: '1236.60',
      34: '1229.00',
      35: 'GBX',
      36: '4131371',
      37: '4804416618',
      38: '0.02',
      39: '10.82',
      43: '0.62',
      45: '210173.97772',
      48: '1638.58',
      49: '1096.76',
      50: '-25586',
      53: '2684.97897',
      56: 'GP',
      62: '17078984050',
      67: '1162.91'
    });
    expect(uk.marketCap, closeTo(21017397772000, .01));
    expect(uk.floatMarketCap, isNull);
    expect(uk.turnoverPercent, .02);
    expect(uk.turnoverAmount, isNull); // [37] / [6] below the reported low
    expect(uk.volumeRatio, isNull);
    expect(uk.averagePrice, isNull);
    expect(uk.high52Week, 1638.58);
    expect(uk.low52Week, 1096.76);
  });

  test(
      'Reject stale foreign price ranges and a mismatched average or cumulative volume',
      () async {
    const fields = {
      3: '345.67',
      6: '12929927',
      33: '345.83',
      34: '342.60',
      35: 'USD',
      36: '12929927',
      37: '4459499790',
      48: '360.83',
      49: '242.57',
      56: 'GP',
      67: '344.90'
    };
    final good = await _read('usAAPL.OQ', fields);
    expect(good.averagePrice, closeTo(344.89752262, 1e-8));
    for (final changed in [
      {48: '345.81', 67: '345.20'},
      {49: 'NaN', 36: '12929928'},
      {49: '350', 37: '0'},
      {48: '', 67: 'Infinity'}
    ]) {
      final q = await _read('usAAPL.OQ', {...fields, ...changed});
      expect(q.high52Week, isNull);
      expect(q.low52Week, isNull);
      expect(q.averagePrice, isNull);
    }
  });

  test(
      'Indices distinguish currency counters from shares and synthetic index times volume',
      () async {
    final hsi = await _read('hkHSI', {
      3: '22697.410',
      4: '22593.490',
      6: '9340267.7647',
      33: '22697.410',
      34: '22512.290',
      36: '9340267.7647',
      37: '9340267.765',
      43: '0.82',
      50: '1.09',
      59: '0',
      63: 'ZS',
      75: 'HKD'
    });
    expect(hsi.turnoverAmount, closeTo(93402677647, .01));
    expect(hsi.turnoverPercent, isNull);
    expect(hsi.volumeRatio, isNull);
    final ndx = await _read('usNDX', {
      2: '.NDX',
      3: '28003.51',
      4: '27865.04',
      6: '720887888',
      33: '28118.45',
      34: '27938.34',
      35: 'USD',
      36: '720887888',
      37: '20187392405996',
      43: '0.65',
      56: 'ZS'
    });
    expect(ndx.turnoverAmount, isNull);
    expect(ndx.amplitudePercent, .65);
    final sh = await _read('sh000001', {
      3: '3557.74',
      6: '386261986',
      35: '3557.74/386261986/556386297557',
      36: '386261986',
      37: '55638630',
      38: '0.79',
      39: '16.23',
      44: '562247.98',
      45: '623336.76',
      49: '0.95',
      57: '55638629.7557',
      61: 'ZS',
      72: '4869639469081',
      82: 'CNY'
    });
    expect(sh.turnoverAmount, 556386297557);
    expect(sh.marketCap, closeTo(62333676000000, .01));
    expect(sh.peRatio, 16.23);
    expect(sh.peTtm, isNull);
  });

  test('Ignore a different listing attached to a valid price series', () async {
    for (final (symbol, other) in [
      ('sz000001', '000002'),
      ('sh600519', '600518'),
      ('bj920982', '920981'),
      ('hk00700', '00701'),
    ]) {
      final fields = _fields(symbol, {..._bank, 2: other});
      final source = TencentQuoteDataSource(client: MockClient((request) async {
        const day = {
          'date': '20261225',
          'data': ['0930 10.00 1 1000']
        };
        return http.Response(
            jsonEncode({
              'data': {
                symbol: {
                  'qt': {symbol: fields},
                  'data': request.url.path.endsWith('/day/query') ? [day] : day,
                }
              }
            }),
            200);
      }));
      addTearDown(source.close);
      expect((await source.fetchSnapshot(symbol)).snapshot, isNull);
      for (final quote in [
        await source.fetchMinuteQuote(symbol),
        await source.fetchFiveDayQuote(symbol),
      ]) {
        expect(quote.snapshot, isNull);
        expect(quote.orderBook, isNull);
        expect(quote.points.single.value, 10);
      }
      final daily = await _history(symbol, {..._bank, 2: other}, {});
      expect((daily.last as TencentCandle).quoteTime, isNull);
    }
  });

  test(
      'Partial, crossed, stale and non-finite quote extensions remain unavailable',
      () async {
    for (final q in [
      await _read('sz000001', _bank, width: 35),
      await _read('sz000001', {..._bank, 40: 'S'}),
      await _read('sz000001', {..._bank, 82: 'USD'}),
      await _read('sz000001', {
        ..._bank,
        35: '12.06/800925/NaN',
        38: 'Infinity',
        39: '-Infinity',
        44: 'NaN',
        45: '1e307',
        49: '-0.04'
      })
    ]) {
      expect(q.last, 12.06);
      expect(q.marketCap, isNull);
      expect(q.floatMarketCap, isNull);
      expect(q.turnoverAmount, isNull);
      expect(q.peRatio, isNull);
      expect(q.turnoverPercent, isNull);
      expect(q.volumeRatio, isNull);
    }
    final invalid = await _read(
        'sz000001', {..._bank, 43: '0', 45: '123.00', 57: '12111.0000'});
    expect(invalid.amplitudePercent, isNull);
    expect(invalid.turnoverAmount, isNull);
    expect(invalid.marketCap, isNull);
  });
}
