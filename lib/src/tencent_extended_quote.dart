part of 'tencent_quote_data_source.dart';

/// A single US after-hours quote. The provider can repeat the regular
/// session's cumulative volume here, so it is deliberately not exposed.
class TencentExtendedQuote {
  const TencentExtendedQuote({
    required this.code,
    required this.time,
    required this.timeZone,
    required this.last,
    required this.regularClose,
    required this.change,
    required this.changePercent,
    required this.decimals,
    required this.percentDecimals,
  });

  /// Exchange-qualified code from the matching regular quote, e.g. AAPL.OQ.
  final String code;

  /// Exchange wall clock, interpreted with [timeZone] rather than device time.
  final DateTime time;
  final String timeZone;
  final double last;
  final double regularClose;
  final double change;

  /// In percentage points, as reported by the feed.
  final double changePercent;
  final int decimals;
  final int percentDecimals;
}

// Accept ordinary quoted decimals only. In particular, do not flatten a
// sub-cent ticker to 0.00 or format an unbounded precision from a bad field.
final _extendedDecimal = RegExp(r'^[+-]?\d+(?:\.\d{1,6})?$');

double? _extendedNumber(Object? raw) {
  if (!_extendedDecimal.hasMatch(raw.toString())) return null;
  final value = _toDouble(raw);
  return value != null && value.isFinite ? value : null;
}

TencentExtendedQuote? _readExtendedQuote(
  String symbol,
  Object? raw,
  TencentSnapshot? snapshot,
  DateTime? session,
) {
  // Both UsMinute and dayus put one pandata object next to qt, not one
  // per historical day. Bind it to the latest session and its US listing.
  if (raw is! Map ||
      raw['tag'] != 'after' ||
      snapshot == null ||
      snapshot.isInactive ||
      snapshot.currency != 'USD' ||
      !matchesUsStock(symbol, snapshot.code) ||
      session == null) {
    return null;
  }
  // Current responses identify the stock via qt. Reject any contradictory
  // listing if a provider additionally includes a code on the quote itself.
  final code = raw['code'];
  if (code != null && code != snapshot.code && code != 'us${snapshot.code}') {
    return null;
  }
  final cutoff = exchangeCloseMinute('us', session);
  if (cutoff == null) return null;
  final close = snapshot.last;
  final zone = raw['season'];
  final time = _parseMarketTimestamp(raw['time']);
  bool sameDay(DateTime stamp) =>
      DateTime(stamp.year, stamp.month, stamp.day) == session;
  if (close == null ||
      time == null ||
      zone is! String ||
      (zone != 'EST' && zone != 'EDT') ||
      !sameDay(time) ||
      !sameDay(snapshot.time) ||
      snapshot.time.hour * 60 + snapshot.time.minute < 570 ||
      !time.isAfter(snapshot.time) ||
      time.hour * 60 + time.minute < cutoff ||
      time.isAfter(DateTime(session.year, session.month, session.day, 20))) {
    return null;
  }

  final last = _extendedNumber(raw['last']);
  final change = _extendedNumber(raw['netchange']);
  final percent = _extendedNumber(raw['pct']);
  if (last == null || last <= 0 || change == null || percent == null) {
    return null;
  }
  // Validate against the regular close, never yesterday's close. Keep the
  // reported change and percentage, allowing for rounding of either field.
  final delta = last - close;
  final changeDigits = _priceDecimals(raw['netchange'], 2);
  final percentDigits = _priceDecimals(raw['pct'], 2);
  bool agrees(double reported, double expected, int digits) =>
      reported * expected >= 0 &&
      (reported - expected).abs() <= .5 * pow(10, -digits) + 1e-9;
  if (!agrees(change, delta, changeDigits) ||
      !agrees(percent, delta / close * 100, percentDigits)) {
    return null;
  }

  return TencentExtendedQuote(
    code: snapshot.code,
    time: time,
    timeZone: zone,
    last: last,
    regularClose: close,
    change: change,
    changePercent: percent,
    decimals: _priceDecimals(raw['last'], changeDigits),
    percentDecimals: percentDigits,
  );
}
