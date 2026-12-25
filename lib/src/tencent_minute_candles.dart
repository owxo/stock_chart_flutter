import 'dart:convert';
import 'dart:math' show max;

import 'package:http/http.dart' as http;

import 'tencent_quote_data_source.dart';

const _periods = {1, 5, 15, 30, 60, 120};

/// Market support does not imply a particular listing has traded.
bool supportsTencentMinuteCandles(String symbol) {
  final code = normalizeTencentSymbol(symbol);
  return code.startsWith('sh') || code.startsWith('sz');
}

/// Loads native, unadjusted minute OHLC bars, never sampled intraday prices.
///
/// [TencentCandle.time] is the provider's bucket end, possibly *after* the
/// latest trade. [TencentCandle.quoteTime] is the matching snapshot time on
/// the last bar. Counters retain the same raw units as the daily K line.
/// An unsupported market or missing series returns an empty list. Transport,
/// provider and malformed-response errors propagate so callers can retry.
Future<List<TencentCandle>> fetchTencentMinuteCandles(
  String symbol, {
  required int minutes,
  int count = 320,
  http.Client? client,
  Duration timeout = const Duration(seconds: 8),
}) async {
  if (!_periods.contains(minutes)) {
    throw ArgumentError.value(
        minutes, 'minutes', 'Expected 1, 5, 15, 30, 60 or 120');
  }
  if (count < 1) throw ArgumentError.value(count, 'count');
  if (!supportsTencentMinuteCandles(symbol)) return const [];
  final code = normalizeTencentSymbol(symbol);
  final period = 'm$minutes';
  final uri = Uri.https(
      'proxy.finance.qq.com',
      '/ifzqgtimg/appstock/app/kline/mkline',
      {'param': '$code,$period,,$count'});
  final source = client ?? http.Client();
  try {
    final response = await source.get(uri).timeout(timeout);
    if (response.statusCode != 200) {
      throw http.ClientException('HTTP ${response.statusCode}', uri);
    }
    final result = jsonDecode(utf8.decode(response.bodyBytes));
    if (result is! Map || (result['code'] != 0 && result['code'] != '0')) {
      throw const FormatException('Tencent minute K request failed');
    }
    final data = result['data'];
    final series = data is Map ? data[code] : null;
    if (series == null) return const [];
    if (series is! Map) throw const FormatException('Invalid quote record');
    final bars = series[period];
    if (bars == null) return const [];
    if (bars is! List) throw const FormatException('Invalid minute K series');
    if (bars.isEmpty) return const [];

    final qt = series['qt'];
    final fields = qt is Map ? qt[code] : null;
    if (fields is List && fields.length > 2 && fields[2] != code.substring(2)) {
      throw const FormatException('Mismatched quote code');
    }
    final stamp = fields is List && fields.length > 30
        ? _stamp(fields[30], seconds: true)
        : null;
    final candles = <TencentCandle>[];
    for (final row in bars) {
      if (row is! List || row.length < 5) {
        throw const FormatException('Incomplete minute K bar');
      }
      final time = _stamp(row[0]);
      if (time == null ||
          (candles.isNotEmpty && !time.isAfter(candles.last.time))) {
        throw const FormatException('Invalid minute K timestamp');
      }
      // The order is open, close, high, low. Some auctions put the reported
      // open outside the continuous range. Do not rewrite provider extremes.
      final open = _price(row[1]);
      final close = _price(row[2]);
      final high = _price(row[3]);
      final low = _price(row[4]);
      if (low.value > high.value) {
        throw const FormatException('Inverted minute K range');
      }
      final volume = row.length > 5 ? double.tryParse(row[5].toString()) : null;
      candles.add(TencentCandle(
        time: time,
        open: open.value,
        high: high.value,
        low: low.value,
        close: close.value,
        volume:
            volume != null && volume.isFinite && volume >= 0 ? volume : null,
        closeDecimals: close.digits,
        priceDecimals:
            max(max(open.digits, close.digits), max(high.digits, low.digits)),
        quoteTime: identical(row, bars.last) &&
                stamp != null &&
                stamp.year == time.year &&
                stamp.month == time.month &&
                stamp.day == time.day &&
                (stamp.hour != 0 || stamp.minute != 0)
            ? stamp
            : null,
      ));
    }
    return candles;
  } finally {
    if (client == null) source.close();
  }
}

final _pricePattern = RegExp(r'^\d+(?:\.(\d{1,20}))?$');

({double value, int digits}) _price(Object? raw) {
  final text = raw.toString();
  final match = _pricePattern.firstMatch(text);
  final value = double.tryParse(text);
  if (match == null || value == null || !value.isFinite || value <= 0) {
    throw const FormatException('Invalid minute K price');
  }
  return (value: value, digits: match[1]?.length ?? 0);
}

final _digits = RegExp(r'^\d+$');

DateTime? _stamp(Object? raw, {bool seconds = false}) {
  final text = raw.toString();
  if (text.length != (seconds ? 14 : 12) || !_digits.hasMatch(text)) {
    return null;
  }
  final year = int.parse(text.substring(0, 4));
  int pair(int i) => int.parse(text.substring(i, i + 2));
  final month = pair(4);
  final day = pair(6);
  final hour = pair(8);
  final minute = pair(10);
  final second = seconds ? pair(12) : 0;
  if (hour >= 24 || minute >= 60 || second >= 60) return null;
  final time = DateTime(year, month, day, hour, minute, second);
  if (time.year != year || time.month != month || time.day != day) return null;
  return time;
}
