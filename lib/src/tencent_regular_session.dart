import 'exchange_calendar.dart';
import 'models/line_point.dart';
import 'tencent_quote_data_source.dart';

/// Shorten confirmed early-close sessions for display only. The raw timeline
/// stays available for inspecting provider data and for the next refresh.
List<LinePoint> regularEquityMinutes(
    List<LinePoint> source, TencentMarket market, TencentSnapshot? snapshot) {
  if (source.isEmpty ||
      !(market.usesUsMinute || market == TencentMarket.hongKong)) {
    return source;
  }
  final normalClose = market == TencentMarket.uk ? 990 : 960;
  final result = <LinePoint>[];
  var copied = 0;
  for (int begin = 0; begin < source.length;) {
    final date = source[begin].time;
    var end = begin + 1;
    while (end < source.length && _sameDate(source[end].time, date)) {
      end++;
    }
    final close = exchangeCloseMinute(market.name, date);
    if (close != null && close < normalClose) {
      // Work backwards. Never discard an auction print, a later correction,
      // a changed turnover counter or a gap with no supporting data.
      var last = end - 1;
      while (last > begin &&
          _minute(source[last - 1]) >= close &&
          _unchanged(source[last - 1], source[last])) {
        last--;
      }
      final anchor = source[last];
      final prior = last > begin ? source[last - 1] : null;
      final merged = market == TencentMarket.us &&
              prior is TencentMinutePoint &&
              anchor is TencentMinutePoint
          ? _closingPrint(prior, anchor, close, snapshot)
          : null;
      if (merged != null || last < end - 1) {
        result.addAll(
            source.getRange(copied, merged == null ? last + 1 : last - 1));
        if (merged != null) result.add(merged);
        copied = end;
      }
    }
    begin = end;
  }
  if (copied == 0) return source;
  return result..addAll(source.getRange(copied, source.length));
}

int _minute(LinePoint p) => p.time.hour * 60 + p.time.minute;
bool _sameDate(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

bool _unchanged(LinePoint a, LinePoint b) =>
    a is TencentMinutePoint &&
    b is TencentMinutePoint &&
    a.hasPrice &&
    a.value == b.value &&
    !a.isReference &&
    !b.isReference &&
    !b.volumeRevised &&
    !b.volumeCorrected &&
    ((a.cumulativeVolume ?? 0) > 0 || (a.cumulativeTurnover ?? 0) > 0) &&
    a.cumulativeVolume == b.cumulativeVolume &&
    a.cumulativeTurnover == b.cumulativeTurnover;

/// US minute counters may put a 13:00:01 closing cross into the 13:01 bucket.
/// Only fold it into the close if the independent snapshot agrees on the day,
/// closing minute, last price and share count. Preserve both increments.
TencentMinutePoint? _closingPrint(TencentMinutePoint atClose,
    TencentMinutePoint next, int close, TencentSnapshot? snapshot) {
  final before = atClose.cumulativeVolume;
  final after = next.cumulativeVolume;
  if (snapshot == null ||
      snapshot.isInactive ||
      !_sameDate(snapshot.time, next.time) ||
      snapshot.time.hour * 60 + snapshot.time.minute != close ||
      _minute(atClose) != close ||
      _minute(next) != close + 1 ||
      !atClose.hasPrice ||
      !next.hasPrice ||
      atClose.isReference ||
      next.isReference ||
      before == null ||
      after == null ||
      before >= after ||
      snapshot.volume != after ||
      snapshot.last != next.value ||
      atClose.volumeRevised ||
      next.volumeRevised) {
    return null;
  }
  return TencentMinutePoint(
    time: atClose.time,
    value: next.value,
    priceDecimals: next.priceDecimals,
    sessionPreviousClose: atClose.sessionPreviousClose,
    volume: atClose.volume == null || next.volume == null
        ? null
        : atClose.volume! + next.volume!,
    cumulativeVolume: after,
    cumulativeTurnover: next.cumulativeTurnover,
    volumeCorrected: atClose.volumeCorrected || next.volumeCorrected,
    averagePrice: next.averagePrice,
    averagePriceWithheld: next.averagePriceWithheld,
  );
}
