import 'exchange_calendar.dart';
import 'models/candle_data.dart';
import 'models/line_point.dart';
import 'tencent_quote_data_source.dart';

/// A short, page-local history of accepted responses. Never seed a lookup
/// from memory: compare only after the new request confirms the same session.
class TencentQuoteHistory {
  final _recent = <String, _ListingHistory>{};

  _ListingHistory _listing(String symbol) {
    final history = _recent.remove(symbol) ?? _ListingHistory();
    _recent[symbol] = history;
    if (_recent.length > 8) _recent.remove(_recent.keys.first);
    return history;
  }

  List<CandleData> chooseCandles(
      String symbol, String period, List<CandleData> incoming) {
    final last = incoming.lastOrNull;
    if (last is! TencentCandle || last.quoteTime == null) return incoming;
    final periods = _listing(symbol).periods;
    final prior = periods[period];
    if (prior != null) {
      final old = prior.last as TencentCandle;
      if (old.time == last.time &&
          old.isAdjusted == last.isAdjusted &&
          isOlder(last, old)) {
        return prior;
      }
    }
    periods[period] = incoming;
    return incoming;
  }

  static bool isOlder(CandleData next, CandleData previous) {
    if (next.time != previous.time) return next.time.isBefore(previous.time);
    if (next is TencentCandle &&
        previous is TencentCandle &&
        next.quoteTime != null &&
        previous.quoteTime != null &&
        next.quoteTime!.isBefore(previous.quoteTime!)) {
      return true;
    }
    final before = previous.volume;
    final after = next.volume;
    return before != null && after != null && after < before;
  }

  TencentMinuteQuote chooseQuote(String symbol, TencentMinuteQuote incoming,
      {required bool fiveDay}) {
    final next = incoming.snapshot;
    if (next == null ||
        symbol.length <= 2 ||
        next.code != symbol.substring(2)) {
      return incoming;
    }
    final history = _listing(symbol);
    final prior = fiveDay ? history.fiveDay : history.minute;
    final old = prior?.snapshot;
    if (old != null &&
        old.status == next.status &&
        old.currency == next.currency &&
        old.time.year == next.time.year &&
        old.time.month == next.time.month &&
        old.time.day == next.time.day &&
        prior!.sessionDate == incoming.sessionDate &&
        (next.time.isBefore(old.time) ||
            (next.time == old.time &&
                old.volume != null &&
                next.volume != null &&
                next.volume! < old.volume!))) {
      return prior;
    }
    if (fiveDay) {
      history.fiveDay = incoming;
    } else {
      history.minute = incoming;
    }
    return incoming;
  }
}

class _ListingHistory {
  final periods = <String, List<CandleData>>{};
  TencentMinuteQuote? minute;
  TencentMinuteQuote? fiveDay;
}

/// The US and UK feeds can reassign shares across a minute boundary while
/// new trades arrive. Keep the new increments, including zero,
/// and identify the affected readings until superseded by a new value.
List<LinePoint> markMinuteRevisions(
    List<LinePoint> previous, List<LinePoint> incoming, TencentMarket market) {
  if (!market.usesUsMinute) return incoming;
  final before = previous.lastOrNull;
  final after = incoming.lastOrNull;
  if (before is! TencentMinutePoint ||
      after is! TencentMinutePoint ||
      before.time.year != after.time.year ||
      before.time.month != after.time.month ||
      before.time.day != after.time.day ||
      after.time.isBefore(before.time) ||
      !market.inContinuousSession(before.time) ||
      !market.inContinuousSession(after.time)) {
    return incoming;
  }
  final sameTotal = (after.cumulativeVolume ?? 0) > 0 &&
      after.cumulativeVolume == before.cumulativeVolume;
  final prior = {
    for (final p in previous.whereType<TencentMinutePoint>()) p.time: p
  };
  // A closed minute can be revised in either direction. The previous
  // open minute can still grow normally, but a decrease is a correction
  // even if another minute has since opened and the session total rose.
  bool editedBoundary(TencentMinutePoint point) {
    final old = prior[point.time]?.cumulativeVolume;
    final current = point.cumulativeVolume;
    return old != null &&
        current != null &&
        (current < old || (current > old && point.time.isBefore(before.time)));
  }

  List<LinePoint>? result;
  for (var i = 0; i < incoming.length; i++) {
    final point = incoming[i];
    if (point is! TencentMinutePoint || point.volume == null) continue;
    final old = prior[point.time];
    // The first response for a new minute may already contain a transfer
    // from the previous last minute, even before any fresh trades arrive.
    final left = i > 0 ? incoming[i - 1] : null;
    final adjacent = left is TencentMinutePoint &&
        isConsecutiveTradingMinute(left.time, point.time, market);
    final editedLeft = adjacent && editedBoundary(left);
    final shifted = old == null
        ? (editedLeft || (adjacent && sameTotal && left.time == before.time)) &&
            point.volume! > 0
        : old.volume != null &&
            old.volume != point.volume &&
            (sameTotal || editedBoundary(point) || editedLeft);
    final retained =
        old != null && old.volumeCorrected && old.volume == point.volume;
    if (!shifted && !retained) continue;
    result ??= List<LinePoint>.of(incoming);
    result[i] = TencentMinutePoint(
      time: point.time,
      lateBondClose: point.lateBondClose,
      value: point.value,
      priceDecimals: point.priceDecimals,
      volume: point.volume,
      cumulativeVolume: point.cumulativeVolume,
      cumulativeTurnover: point.cumulativeTurnover,
      isReference: point.isReference,
      volumeRevised: point.volumeRevised,
      volumeCorrected: true,
      averagePrice: point.averagePrice,
      averagePriceWithheld: point.averagePriceWithheld,
    );
  }
  return result ?? incoming;
}

/// Tencent encodes exchange wall time without a time-zone offset. Only
/// compare live quotes within the same UTC+8 trading interval. An unchanged
/// timestamp on a thinly traded stock does not prove a transport failure.
int? quoteLagSeconds(String symbol, DateTime stamp, DateTime received) {
  final now = received.toUtc().add(const Duration(hours: 8));
  if (now.year != stamp.year ||
      now.month != stamp.month ||
      now.day != stamp.day ||
      now.weekday > DateTime.friday) {
    return null;
  }
  final market = TencentMarket.of(symbol);
  final scheduled = exchangeCloseMinute(market.name, now);
  if (scheduled == null) return null;
  final hk = market == TencentMarket.hongKong;
  final close = scheduled +
      ((isTencentBondRepo(symbol) || isTencentLateBond(symbol)) ? 30 : 0);
  final morningEnd = hk ? 12 * 60 : 11 * 60 + 30;
  final quoteMinute = stamp.hour * 60 + stamp.minute;
  final minute = now.hour * 60 + now.minute;
  final morning = quoteMinute >= 9 * 60 + 30 && minute < morningEnd;
  final afternoon = quoteMinute >= 13 * 60 && minute < close;
  if (!morning && !afternoon) return null;
  final age = (minute - quoteMinute) * 60 + now.second - stamp.second;
  return age >= 15 ? age : null;
}
