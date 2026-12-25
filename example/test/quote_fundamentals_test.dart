import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart'
    show ConvertibleBondInfo, QuoteFundamentals;
// ignore: implementation_imports
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart'
    show TencentQuoteDataSource;
import 'package:stock_chart_flutter_example/quote_fundamentals.dart';

final _day = DateTime(2026, 12, 25, 15, 1);
typedef _Row = Map<String, dynamic>;
const _listing = {
  'SECUCODE': '000001.SZ',
  'SECURITY_CODE': '000001',
  'ORG_CODE': '10004085'
};
const _valuation = {
  ..._listing,
  'TRADE_DATE': '2026-12-25 00:00:00', 'CLOSE_PRICE': 12.06,
  'PS_TTM': 1.74817645, 'TOTAL_SHARES': 19405918198,
  'TOTAL_MARKET_CAP': 234035373467.88, 'FREE_SHARES_A': 19405684991,
  // Deliberately wrong to detect accidentally deriving EPS from the multiple.
  'PE_TTM': 3,
};
const _quarter = {
  ..._listing,
  'SECURITY_TYPE': 'A股',
  'REPORTDATE': '2026-09-30 00:00:00',
  'NOTICE_DATE': '2026-10-24 00:00:00',
  'UPDATE_DATE': '2026-10-24 00:00:00',
  'PARENT_NETPROFIT': 39186000000,
  'BPS': 24.564619189941,
  'WEIGHTAVG_ROE': 8.07,
  'BASIC_EPS': 1.94,
};
const _annual = {
  ..._listing,
  'SECURITY_TYPE': 'A股',
  'REPORTDATE': '2025-12-31',
  'NOTICE_DATE': '2026-03-21',
  'UPDATE_DATE': '2026-03-21',
  'PARENT_NETPROFIT': 42633000000,
  'BPS': 23.25,
  'WEIGHTAVG_ROE': 9.15,
};
const _prior = {
  ..._listing,
  'SECURITY_TYPE': 'A股',
  'UPDATE_DATE': '2026-10-24',
  'REPORTDATE': '2025-09-30',
  'NOTICE_DATE': '2025-10-25',
  'PARENT_NETPROFIT': 38339000000,
};

http.Response _reply(List<_Row> rows) => http.Response.bytes(
    utf8.encode(jsonEncode({
      'code': 0,
      'success': true,
      'result': {'data': rows}
    })),
    200);

Future<QuoteFundamentals?> _load({
  List<_Row> reports = const [_annual, _quarter, _prior],
  List<_Row> valuations = const [_valuation],
  FutureOr<http.Response> Function()? reportError,
  FutureOr<http.Response> Function()? valuationError,
}) async {
  final client = MockClient((request) async {
    final params = request.url.queryParameters;
    expect(request.url.host, 'datacenter-web.eastmoney.com');
    expect(params['filter'], '(SECUCODE="000001.SZ")');
    if (params['reportName'] == 'RPT_VALUEANALYSIS_DET') {
      return valuationError == null
          ? _reply(valuations)
          : await valuationError();
    }
    expect(params['reportName'], 'RPT_LICO_FN_CPD');
    return reportError == null ? _reply(reports) : await reportError();
  });
  addTearDown(client.close);
  return fetchQuoteFundamentals('sz000001', _day, 12.06, client: client);
}

Future<ConvertibleBondInfo?> _bond({
  _Row terms = const {},
  _Row valuation = const {},
  bool noHistory = false,
}) async {
  final client = MockClient((request) async {
    final params = request.url.queryParameters;
    expect(params['filter'], '(SECUCODE="113052.SH")');
    if (params['reportName'] == 'RPT_BOND_CB_LIST') {
      expect(params['quoteColumns'], contains('f235~10~SECURITY_CODE'));
      return _reply([
        {
          'SECUCODE': '113052.SH',
          'SECURITY_CODE': '113052',
          'SECURITY_NAME_ABBR': '兴业转债',
          'TRADE_MARKET': 'CNSESH',
          'CONVERT_STOCK_CODE': '601166',
          'SECURITY_SHORT_NAME': '兴业银行',
          'BOND_EXPIRE': '6',
          'RATING': 'AAA',
          'VALUE_DATE': '2021-12-27 00:00:00',
          'EXPIRE_DATE': '2027-12-27',
          'TRANSFER_START_DATE': '2022-06-30',
          'TRANSFER_END_DATE': '2027-12-26',
          'ACTUAL_ISSUE_SCALE': 500,
          'PAR_VALUE': 100,
          'DELIST_DATE': null,
          'LISTING_DATE': '2022-01-14',
          'BOND_PRICE': 110.702,
          'BOND_COUNT': 413517584.0,
          'BOND_CAP': 45777223584,
          'BOND_TIME': 1798186320,
          'CONVERSION_PRICE': 20.13,
          'STOCK_PRICE': 19.89,
          'STOCK_TIME': 1798186310,
          'STOCK_CODE': '601166',
          'STOCK_MARKET': 1,
          ...terms,
        }
      ]);
    }
    expect(params['reportName'], 'RPTA_WEB_KZZ_LS');
    if (noHistory) return http.Response('', 503);
    return _reply([
      {
        'DATE': '2026-12-25 00:00:00',
        'ZCODE': '113052',
        'SWAPVALUE': 98.80774963,
        'PUREBONDVALUE': 109.72233524,
        'PUREBONDOR': 0.8928581,
        'SWAPOR': 12.03777074,
        'FCLOSE': 110.702,
        'SECUCODE': '113052.SH',
        'BOND_NAME_ABBR': '兴业转债',
        ...valuation,
      }
    ]);
  });
  addTearDown(client.close);
  final quote =
      await fetchQuoteFundamentals('sh113052', _day, 110.702, client: client);
  return quote?.convertibleBond;
}

void main() {
  test('Industrial Bank bond terms, units and dated valuations', () async {
    final data = (await _bond())!;
    expect(data.stockName, '兴业银行');
    expect(data.stockCode, '601166');
    expect(data.market, '上交所');
    expect(data.termYears, 6);
    expect(data.rating, 'AAA');
    expect(data.issueAmount, 50000000000);
    expect(data.remainingAmount, 41351758400);
    expect(data.interestStart, DateTime(2021, 12, 27));
    expect(data.maturity, DateTime(2027, 12, 27));
    expect(data.conversionStart, DateTime(2022, 6, 30));
    expect(data.conversionPrice, 20.13);
    expect(data.stockPrice, 19.89);
    expect(data.conversionValue, 98.80774963);
    expect(data.conversionPremiumPercent, 12.03777074);
    expect(data.straightBondValue, 109.72233524);
    expect(data.straightBondPremiumPercent, .8928581);
  });
  test('Reject principal in the wrong unit or above the issuance', () async {
    for (final patch in <_Row>[
      {'BOND_COUNT': 41351758.4},
      {'BOND_COUNT': 4135175},
      {'BOND_CAP': 45777223585},
      {'BOND_PRICE': 110.701},
      {'ACTUAL_ISSUE_SCALE': 400},
    ]) {
      expect((await _bond(terms: patch))!.remainingAmount, isNull);
    }
  });
  test('Reject other bonds, incorrect dates and underlying exchanges',
      () async {
    for (final patch in <_Row>[
      {'SECUCODE': '113052.SZ'},
      {'TRADE_MARKET': 'CNSESZ'},
      {'SECURITY_CODE': '110085'},
      {'CONVERT_STOCK_CODE': '000001'},
      {'BOND_TIME': 1798186320 - 86400},
      {'BOND_TIME': 1798186320000},
      {'LISTING_DATE': '2027-01-01'},
      {'DELIST_DATE': '2026-12-25'},
      {'EXPIRE_DATE': '2026-12-24'},
      {'VALUE_DATE': '2022-02-31'},
    ]) {
      expect(await _bond(terms: patch), isNull, reason: patch.toString());
    }
  });
  test('Do not combine inconsistent stock and bond snapshots', () async {
    for (final patch in <_Row>[
      {'STOCK_CODE': '600438'},
      {'STOCK_MARKET': 0},
      {'STOCK_TIME': 1798186310 - 7200},
      {'STOCK_TIME': 1798186310 - 86400},
      {'STOCK_PRICE': '-'},
      {'BOND_PRICE': 110.701},
    ]) {
      final bond = (await _bond(terms: patch))!;
      expect(bond.stockPrice, isNull);
      expect(bond.conversionValue, isNull);
      expect(bond.conversionPremiumPercent, isNull);
      expect(bond.straightBondValue, 109.72233524);
    }
    final invalid = (await _bond(terms: {
      'TRANSFER_START_DATE': '2028-01-01',
      'RATING': '-',
      'ACTUAL_ISSUE_SCALE': -1,
      'PAR_VALUE': 1,
      'BOND_EXPIRE': '10'
    }))!;
    expect(invalid.conversionStart, isNull);
    expect(invalid.rating, isNull);
    expect(invalid.issueAmount, isNull);
    expect(invalid.termYears, isNull);
    expect(invalid.conversionValue, isNull);
  });
  test('Stale or absent history leaves verified terms and prices intact',
      () async {
    for (final patch in <_Row>[
      {'FCLOSE': 110.701},
      {'DATE': '2026-12-24'},
      {'ZCODE': '110085'},
      {'SECUCODE': '113052.SZ'},
      {'BOND_NAME_ABBR': '通22转债'},
    ]) {
      final bond = (await _bond(valuation: patch))!;
      expect(bond.straightBondValue, isNull);
      expect(bond.conversionValue, isNull);
      expect(bond.stockPrice, 19.89);
    }
    final badUnits =
        (await _bond(valuation: {'SWAPOR': .1203777, 'PUREBONDOR': .0089}))!;
    expect(badUnits.conversionPremiumPercent, isNull);
    expect(badUnits.straightBondPremiumPercent, isNull);
    final offline = (await _bond(noHistory: true))!;
    expect(offline.straightBondValue, isNull);
    expect(offline.conversionPrice, 20.13);
    final quoted = (await _bond(
        noHistory: true, terms: {'SWAPVALUE': 98.8077, 'SWAPOR': 12.04}))!;
    expect(quoted.conversionValue, 98.8077);
    expect(quoted.conversionPremiumPercent, 12.04);
    expect(quoted.straightBondValue, isNull);
  });
  test(
      'Ping An values preserve shares and yuan, and use trailing parent earnings',
      () async {
    final quote = (await _load())!;
    expect(quote.salesRatioTtm, 1.74817645);
    expect(quote.bookValuePerShare, 24.564619189941);
    expect(quote.weightedRoePercent, 8.07);
    expect(quote.earningsPerShareTtm, closeTo(2.24055360619221, 1e-10));
    expect(quote.reportDate, DateTime(2026, 9, 30));
    expect(quote.freeFloatShares, isNull);
  });
  test('Unsupported symbols and invalid prices issue no requests', () async {
    final client = MockClient((_) async => fail('Unexpected HTTP request'));
    addTearDown(client.close);
    for (final code in [
      'sh000001',
      'sz399001',
      'sh510300',
      'hk00700',
      'usAAPL.OQ',
      'sz00000',
      'sz113052',
      'sh019746'
    ]) {
      expect(await fetchQuoteFundamentals(code, _day, 12.06, client: client),
          isNull);
    }
    for (final price in [double.nan, double.infinity, 0.0, -1.0]) {
      expect(
          await fetchQuoteFundamentals('sz000001', _day, price, client: client),
          isNull);
    }
  });
  test(
      'Different stock, exchange, close, day or currency suppress valuation only',
      () async {
    for (final patch in <_Row>[
      {'SECUCODE': '000001.SH'},
      {'SECURITY_CODE': '600519'},
      {'CLOSE_PRICE': 12.05},
      {'TRADE_DATE': '2026-12-24'},
      {'TRADE_DATE': '2026-11-55'},
      {'CURRENCY': 'USD'},
    ]) {
      final result = (await _load(valuations: [
        {..._valuation, ...patch}
      ]))!;
      expect(result.salesRatioTtm, isNull, reason: patch.toString());
      expect(result.earningsPerShareTtm, isNull);
      expect(result.weightedRoePercent, 8.07);
    }
  });
  test('Never attach unannounced, restated-later, invalid or wrong reports',
      () async {
    for (final patch in <_Row>[
      {'SECUCODE': '000001.SH'},
      {'SECURITY_CODE': '002594'},
      {'SECURITY_TYPE': 'B股'},
      {'REPORTDATE': '2026-09-29'},
      {'REPORTDATE': '2026-09-31'},
      {'NOTICE_DATE': '2026-12-26'},
      {'NOTICE_DATE': '2026-09-01'},
      {'NOTICE_DATE': null},
      {'UPDATE_DATE': '2026-12-26'}
    ]) {
      final result = (await _load(reports: [
        {..._quarter, ...patch}
      ]))!;
      expect(result.bookValuePerShare, isNull, reason: patch.toString());
      expect(result.reportDate, isNull);
      expect(result.weightedRoePercent, isNull);
      expect(result.salesRatioTtm, 1.74817645);
    }
  });
  test(
      'Missing comparable profit, issuer mismatch or share-unit error leaves EPS blank',
      () async {
    for (final rows in <List<_Row>>[
      [_quarter],
      [_quarter, _annual],
      [_quarter, _prior],
      [
        _quarter,
        _annual,
        {..._prior, 'ORG_CODE': 'other'}
      ],
      [_quarter, _annual, _prior, _prior],
      [
        _quarter,
        _annual,
        {..._prior, 'PARENT_NETPROFIT': null}
      ],
    ]) {
      expect((await _load(reports: rows))!.earningsPerShareTtm, isNull);
    }
    expect(
        (await _load(valuations: [
          {..._valuation, 'TOTAL_SHARES': 194059.18}
        ]))!
            .earningsPerShareTtm,
        isNull);
    expect(
        (await _load(valuations: [
          {..._valuation, 'TOTAL_MARKET_CAP': 2340.35}
        ]))!
            .earningsPerShareTtm,
        isNull);
    final annual = (await _load(reports: [_annual]))!;
    expect(
        annual.earningsPerShareTtm, closeTo(42633000000 / 19405918198, 1e-10));
  });
  test('Malformed or unreachable endpoints do not discard the other response',
      () async {
    for (final error in <FutureOr<http.Response> Function()>[
      () => throw TimeoutException('timeout'),
      () => http.Response('', 503),
      () => http.Response('bad json', 200),
      () => http.Response('{"code":1}', 200),
      () => http.Response('{"code":0,"success":true,"result":{"data":{}}}', 200)
    ]) {
      expect((await _load(reportError: error))!.salesRatioTtm, 1.74817645);
      expect((await _load(valuationError: error))!.bookValuePerShare,
          24.564619189941);
      expect(await _load(reportError: error, valuationError: error), isNull);
    }
  });
  if (const bool.fromEnvironment('CHECK_FUNDAMENTALS')) {
    for (final pair in [('sh113052', '601166'), ('sz127030', '000301')]) {
      test('Public bond terms and Tencent snapshot match ${pair.$1}', () async {
        final source = TencentQuoteDataSource();
        addTearDown(source.close);
        final quote = (await source.fetchMinuteQuote(pair.$1)).snapshot!;
        final data =
            (await fetchQuoteFundamentals(pair.$1, quote.time, quote.last!))!
                .convertibleBond!;
        expect(data.stockCode, pair.$2);
        expect(data.maturity!.isBefore(quote.time), isFalse);
        expect(data.issueAmount, greaterThan(0));
        expect(data.remainingAmount, greaterThan(0));
        expect(data.conversionPrice, greaterThan(0));
        expect(data.stockPrice, greaterThan(0));
      });
    }
    for (final symbol in ['sz000001', 'sh600519', 'sz002594', 'bj920982']) {
      test('Public Eastmoney statements and valuation match Tencent $symbol',
          () async {
        final source = TencentQuoteDataSource();
        addTearDown(source.close);
        final quote = (await source.fetchMinuteQuote(symbol)).snapshot!;
        final data =
            (await fetchQuoteFundamentals(symbol, quote.time, quote.last!))!;
        expect(data.reportDate!.isAfter(quote.time), isFalse);
        expect(data.salesRatioTtm, isNotNull);
        expect(data.bookValuePerShare, isNotNull);
        expect(data.weightedRoePercent, isNotNull);
        expect(data.earningsPerShareTtm, isNotNull);
        expect(data.freeFloatShares, isNull);
      });
    }
  }
}
