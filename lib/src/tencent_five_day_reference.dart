part of 'tencent_stock_chart_page.dart';

extension _FiveDayReference on _TencentStockChartPageState {
  // The price at the start of the plot is already a trade. The latest
  // order-book close belongs to the last session, not the first one.
  double? _fiveDayReference(List<LinePoint> data) {
    final first = data.firstOrNull;
    final quote = _snapshot;
    if (!_embedded ||
        (_market != TencentMarket.mainland &&
            _market != TencentMarket.beijing) ||
        first is! TencentMinutePoint ||
        quote?.isInactive == true ||
        quote?.status == 'S' ||
        quote?.status == 'D' ||
        !_belongsToSession(data.last.time, _session)) {
      return null;
    }

    // An incomplete response, or a flat zero-volume day during suspension,
    // must not silently turn a shorter return into a five-session return.
    DateTime? previous;
    var sessions = 0;
    var traded = false;
    for (final point in data) {
      if (point is! TencentMinutePoint) return null;
      if (previous != null && !point.time.isAfter(previous)) return null;
      if (!DateUtils.isSameDay(previous, point.time)) {
        if (previous != null && !traded) return null;
        sessions++;
        traded = false;
      }
      previous = point.time;
      if (point.hasPrice &&
          !point.isReference &&
          (point.cumulativeVolume ?? 0) > 0) {
        traded = true;
      }
    }
    if (sessions != 5 || !traded) return null;
    final reported = first.sessionPreviousClose;
    if (reported != null) return reported;

    // Without prec, accept only the preceding weekday's raw traded close.
    // A longer gap could be a holiday, missing data or a suspended listing.
    final start = DateUtils.dateOnly(first.time);
    final index = _dayCandles.indexWhere((bar) => bar.time == start);
    if (index < 1 || start.weekday > DateTime.friday) return null;
    final day = _dayCandles[index];
    final prior = _dayCandles[index - 1];
    final expected = DateUtils.addDaysToDate(
        start, start.weekday == DateTime.monday ? -3 : -1);
    if (day is! TencentCandle ||
        day.isAdjusted ||
        day.hasRangeConflict ||
        day.missingPrice ||
        (day.volume ?? 0) <= 0 ||
        day.split != null ||
        day.distribution != null ||
        prior is! TencentCandle ||
        prior.time != expected ||
        prior.isAdjusted ||
        prior.hasRangeConflict ||
        [prior.open, prior.close, prior.low, prior.high, prior.volume ?? 0]
            .any((v) => !v.isFinite || v <= 0)) {
      return null;
    }
    return prior.close;
  }
}
