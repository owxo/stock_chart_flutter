import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:stock_chart_flutter/stock_chart_flutter.dart'
    show ConvertibleBondInfo, QuoteFundamentals;

typedef _Row = Map<String, dynamic>;

final _aShare =
    RegExp(r'^(?:sz(?:00[0-3]|30[01])|sh(?:60[0135]|688)|bj920)\d{3}$');
final _convertible =
    RegExp(r'^(?:sh(?:110|111|113|118)|sz(?:123|127|128))\d{3}$');
final _dateStamp = RegExp(r'^\d{4}-\d{2}-\d{2}(?: 00:00:00)?$');

DateTime? _date(Object? raw) {
  if (raw is! String || !_dateStamp.hasMatch(raw)) return null;
  final date = DateTime.tryParse(raw);
  if (date == null ||
      date.toIso8601String().substring(0, 10) != raw.substring(0, 10)) {
    return null;
  }
  return date;
}

double? _number(Object? value) =>
    value is num && value.isFinite ? value.toDouble() : null;

bool _quarterEnd(DateTime date) =>
    date.month % 3 == 0 && DateTime(date.year, date.month + 1, 0) == date;

Future<List<_Row>> _rows(
    http.Client source, String listing, String report, String sort,
    {String columns = 'ALL', String? quoteColumns, int count = 1}) async {
  final uri = Uri.https('datacenter-web.eastmoney.com', '/api/data/v1/get', {
    'reportName': report,
    'columns': columns,
    'sortColumns': sort,
    'sortTypes': '-1',
    'pageNumber': '1',
    'pageSize': '$count',
    'filter': '(SECUCODE="$listing")',
    'source': 'WEB',
    'client': 'WEB',
    if (quoteColumns != null) 'quoteColumns': quoteColumns,
  });
  try {
    final response = await source.get(uri).timeout(const Duration(seconds: 4));
    if (response.statusCode != 200) return const [];
    final json = jsonDecode(utf8.decode(response.bodyBytes));
    if (json is! Map || json['success'] != true || json['code'] != 0) {
      return const [];
    }
    final result = json['result'];
    if (result is! Map || result['data'] is! List) return const [];
    final data = result['data'] as List;
    final code = report == 'RPTA_WEB_KZZ_LS' ? 'ZCODE' : 'SECURITY_CODE';
    return data
        .whereType<_Row>()
        .where((row) =>
            row['SECUCODE'] == listing &&
            row[code] == listing.substring(0, 6) &&
            (report != 'RPT_LICO_FN_CPD' || row['SECURITY_TYPE'] == 'A股') &&
            (row['CURRENCY'] == null || row['CURRENCY'] == 'CNY'))
        .toList();
  } on Exception {
    // Either response is independently useful. A timeout or malformed public
    // response must not discard valid data from the other request.
    return const [];
  }
}

// Eastmoney's PARENT_NETPROFIT is cumulative from January and expressed in
// yuan. Convert to trailing four quarters, then divide by the trading day's
// total shares, not circulating shares or a rounded valuation multiple.
double? _earnings(
    _Row? valuation, Map<DateTime, _Row> reports, DateTime? latest) {
  if (valuation == null || latest == null) return null;
  final shares = _number(valuation['TOTAL_SHARES']);
  final capital = _number(valuation['TOTAL_MARKET_CAP']);
  final price = _number(valuation['CLOSE_PRICE']);
  if (shares == null ||
      shares <= 0 ||
      shares.truncateToDouble() != shares ||
      capital == null ||
      price == null ||
      (shares * price - capital).abs() > .01) {
    return null;
  }
  double? profit(DateTime date) {
    final row = reports[date];
    if (row == null || row['ORG_CODE'] != valuation['ORG_CODE']) return null;
    return _number(row['PARENT_NETPROFIT']);
  }

  final current = profit(latest);
  if (current == null) return null;
  var total = current;
  if (latest.month != 12) {
    final year = profit(DateTime(latest.year - 1, 12, 31));
    final prior = profit(DateTime(latest.year - 1, latest.month, latest.day));
    if (year == null || prior == null) return null;
    total += year - prior;
  }
  final eps = total / shares;
  return eps.isFinite ? eps : null;
}

double? _positive(Object? raw) {
  final value = _number(raw);
  return value != null && value > 0 ? value : null;
}

DateTime? _quoteTime(Object? epoch, DateTime day) {
  if (epoch is! int || epoch <= 0 || epoch > 9999999999) return null;
  final local = DateTime.fromMillisecondsSinceEpoch(epoch * 1000, isUtc: true)
      .add(const Duration(hours: 8));
  return DateTime(local.year, local.month, local.day) == day ? local : null;
}

// Reject a wrong unit or mismatched valuation without synthesizing a premium.
double? _premium(Object? raw, double? value, double last,
    {double tolerance = .0001}) {
  final pct = _number(raw);
  if (pct == null ||
      value == null ||
      (pct - (last / value - 1) * 100).abs() > tolerance) {
    return null;
  }
  return pct;
}

// f38 counts individual bonds. Check it against the quoted market value
// (f20, rounded to yuan) before using par value to compute principal.
double? _remaining(_Row row, double? issued, double? par, double last) {
  final count = _positive(row['BOND_COUNT']);
  final market = _positive(row['BOND_CAP']);
  if (count == null ||
      count.truncateToDouble() != count ||
      market == null ||
      par == null ||
      issued == null ||
      (count * last - market).abs() > .5001 ||
      count * par > issued) {
    return null;
  }
  return count * par;
}

Future<QuoteFundamentals?> _bond(
    http.Client source, String listing, DateTime day, double last) async {
  final responses = await Future.wait([
    _rows(source, listing, 'RPT_BOND_CB_LIST', 'PUBLIC_START_DATE',
        columns: 'SECUCODE,SECURITY_CODE,SECURITY_NAME_ABBR,TRADE_MARKET,'
            'CONVERT_STOCK_CODE,SECURITY_SHORT_NAME,BOND_EXPIRE,RATING,'
            'VALUE_DATE,EXPIRE_DATE,TRANSFER_START_DATE,TRANSFER_END_DATE,'
            'ACTUAL_ISSUE_SCALE,PAR_VALUE,DELIST_DATE,LISTING_DATE',
        quoteColumns:
            'f2~10~SECURITY_CODE~BOND_PRICE,f124~10~SECURITY_CODE~BOND_TIME,'
            'f20~10~SECURITY_CODE~BOND_CAP,f38~10~SECURITY_CODE~BOND_COUNT,'
            'f236~10~SECURITY_CODE~SWAPVALUE,f237~10~SECURITY_CODE~SWAPOR,'
            'f235~10~SECURITY_CODE~CONVERSION_PRICE,f2~01~CONVERT_STOCK_CODE~STOCK_PRICE,'
            'f124~01~CONVERT_STOCK_CODE~STOCK_TIME,f12~01~CONVERT_STOCK_CODE~STOCK_CODE,'
            'f13~01~CONVERT_STOCK_CODE~STOCK_MARKET'),
    _rows(source, listing, 'RPTA_WEB_KZZ_LS', 'DATE'),
  ]);
  final row = responses.first.singleOrNull;
  if (row == null) return null;
  final sh = listing.endsWith('.SH');
  final code = row['CONVERT_STOCK_CODE'];
  final name = row['SECURITY_SHORT_NAME'];
  final start = _date(row['VALUE_DATE']);
  final listed = _date(row['LISTING_DATE']);
  final end = _date(row['EXPIRE_DATE']);
  final delisted = _date(row['DELIST_DATE']);
  final bondTime = _quoteTime(row['BOND_TIME'], day);
  if (row['TRADE_MARKET'] != (sh ? 'CNSESH' : 'CNSESZ') ||
      code is! String ||
      !_aShare.hasMatch('${sh ? 'sh' : 'sz'}$code') ||
      name is! String ||
      name.trim().isEmpty ||
      name == '-' ||
      start == null ||
      listed == null ||
      end == null ||
      start.isAfter(listed) ||
      listed.isAfter(day) ||
      end.isBefore(day) ||
      (row['DELIST_DATE'] != null &&
          (delisted == null || !delisted.isAfter(day))) ||
      bondTime == null) {
    return null;
  }
  final conversion = _date(row['TRANSFER_START_DATE']);
  final conversionEnd = _date(row['TRANSFER_END_DATE']);
  final term = int.tryParse('${row['BOND_EXPIRE']}');
  final rating = row['RATING'];
  // Eastmoney records the original issue size in hundreds of millions of yuan.
  final scale = _positive(row['ACTUAL_ISSUE_SCALE']);
  final issued = scale == null ? null : _positive(scale * 1e8);
  final samePrice = _positive(row['BOND_PRICE']) == last;
  final conversionPrice = samePrice ? _positive(row['CONVERSION_PRICE']) : null;
  // Limit intraday skew to one minute. After close the two feeds can update
  // at different times while still carrying their respective closing prices.
  final stockTime = _quoteTime(row['STOCK_TIME'], day);
  final stockPrice = samePrice &&
          row['STOCK_CODE'] == code &&
          row['STOCK_MARKET'] == (sh ? 1 : 0) &&
          stockTime != null &&
          ((stockTime.hour >= 15 && bondTime.hour >= 15) ||
              stockTime.difference(bondTime).inSeconds.abs() <= 60)
      ? _positive(row['STOCK_PRICE'])
      : null;
  final daily = responses.last
      .where((r) =>
          _date(r['DATE']) == day &&
          _positive(r['FCLOSE']) == last &&
          r['BOND_NAME_ABBR'] == row['SECURITY_NAME_ABBR'])
      .singleOrNull;
  final straight = _positive(daily?['PUREBONDVALUE']);
  // The quote has four decimals for conversion value and two for premium.
  // Prefer the higher precision daily valuation when its close matches.
  final swap = _positive((daily ?? row)['SWAPVALUE']);
  final par = _positive(row['PAR_VALUE']);
  final verifiedSwap = swap != null &&
          stockPrice != null &&
          conversionPrice != null &&
          par != null &&
          (par * stockPrice / conversionPrice - swap).abs() < .0001
      ? swap
      : null;
  final bond = ConvertibleBondInfo(
    stockName: name,
    stockCode: code,
    market: sh ? '上交所' : '深交所',
    rating: rating is String && RegExp(r'^[A-D]{1,3}[+-]?$').hasMatch(rating)
        ? rating
        : null,
    issueAmount: issued,
    remainingAmount: samePrice ? _remaining(row, issued, par, last) : null,
    interestStart: start,
    maturity: end,
    conversionStart: conversion != null &&
            !conversion.isBefore(listed) &&
            conversionEnd != null &&
            !conversionEnd.isBefore(conversion) &&
            !conversionEnd.isAfter(end)
        ? conversion
        : null,
    termYears:
        term != null && term > 0 && end.year - start.year == term ? term : null,
    stockPrice: stockPrice,
    conversionPrice: conversionPrice,
    conversionValue: verifiedSwap,
    conversionPremiumPercent: _premium(
        (daily ?? row)['SWAPOR'], verifiedSwap, last,
        tolerance: daily == null ? .0055 : .0001),
    straightBondValue: straight,
    straightBondPremiumPercent: _premium(daily?['PUREBONDOR'], straight, last),
  );
  return QuoteFundamentals(convertibleBond: bond);
}

/// Optional detail for mainland A shares and convertible bonds. Valuations
/// must match the trading day and close. Statements use the most recently
/// disclosed quarter as of that day, with book value in yuan per share and
/// weighted ROE in percent.
Future<QuoteFundamentals?> fetchQuoteFundamentals(
    String symbol, DateTime tradingDay, double last,
    {http.Client? client}) async {
  final bond = _convertible.hasMatch(symbol);
  if ((!bond && !_aShare.hasMatch(symbol)) || !last.isFinite || last <= 0) {
    return null;
  }
  final listing =
      '${symbol.substring(2)}.${symbol.substring(0, 2).toUpperCase()}';
  final day = DateTime(tradingDay.year, tradingDay.month, tradingDay.day);
  final source = client ?? http.Client();
  try {
    if (bond) return await _bond(source, listing, day, last);
    final results = await Future.wait([
      _rows(source, listing, 'RPT_VALUEANALYSIS_DET', 'TRADE_DATE'),
      _rows(source, listing, 'RPT_LICO_FN_CPD', 'REPORTDATE', count: 5),
    ]);
    final valuation = results.first
        .where((row) =>
            _date(row['TRADE_DATE']) == day &&
            _number(row['CLOSE_PRICE']) == last)
        .singleOrNull;
    final reports = <DateTime, _Row>{};
    final seen = <DateTime>{};
    for (final row in results.last) {
      final date = _date(row['REPORTDATE']);
      final notice = _date(row['NOTICE_DATE']);
      final update = _date(row['UPDATE_DATE']);
      if (date == null ||
          !_quarterEnd(date) ||
          notice == null ||
          notice.isBefore(date) ||
          notice.isAfter(day) ||
          (row['UPDATE_DATE'] != null &&
              (update == null || update.isAfter(day)))) {
        continue;
      }
      if (!seen.add(date)) {
        reports.remove(date);
        continue;
      }
      reports[date] = row;
    }
    final latest = (reports.keys.toList()..sort()).lastOrNull;
    final report = reports[latest];
    final ps = _number(valuation?['PS_TTM']);
    final sales = ps != null && ps > 0 ? ps : null;
    final book = _number(report?['BPS']);
    final roe = _number(report?['WEIGHTAVG_ROE']);
    final eps = _earnings(valuation, reports, latest);
    if (sales == null && book == null && roe == null && eps == null) {
      return null;
    }
    // FREE_SHARES_A represents listed A shares; it is not free float.
    return QuoteFundamentals(
      salesRatioTtm: sales,
      bookValuePerShare: book,
      weightedRoePercent: roe,
      earningsPerShareTtm: eps,
      reportDate: book != null || roe != null || eps != null ? latest : null,
    );
  } finally {
    if (client == null) source.close();
  }
}
