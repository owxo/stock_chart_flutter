part of 'tencent_stock_chart_page.dart';

// Replicas can alternate between two prices for the same UK quote or
// completed candle. Keep the first complete record, and disclose the other
// observed price. Never combine OHLC, depth or change from different replies.
extension _UkPrices on _TencentStockChartPageState {
  bool _keepUkSnapshot(TencentSnapshot next) {
    final old = _snapshot;
    if (old == null ||
        old.time != next.time ||
        old.code != next.code ||
        old.status != next.status ||
        old.isInactive ||
        old.currency != next.currency ||
        old.volume == null ||
        old.volume != next.volume ||
        old.last == null ||
        next.last == null) {
      _otherUkPrices.remove(_Feed.snapshot);
      return false;
    }
    if (old.last == next.last) return false;
    _otherUkPrices[_Feed.snapshot] = next.last!;
    return true;
  }

  // Compare only active listings with a known, consistent quote unit.
  TencentSnapshot? get _ukQuote {
    final q = _snapshot;
    if (_market != TencentMarket.uk ||
        q == null ||
        _referenceLabel(q) != null ||
        _ukQuoteUnits.length != 1 ||
        q.currency.isEmpty) {
      return null;
    }
    return q;
  }

  bool _ukClosedOn(DateTime date) {
    final q = _ukQuote;
    return q != null &&
        DateUtils.isSameDay(date, q.time) &&
        q.time.hour * 60 + q.time.minute >=
            (exchangeCloseMinute('uk', date) ?? 990);
  }

  // Compare the two source precisions, not the chart's display precision.
  // A monthly close can be more precise than the daily close (and vice versa).
  bool _ukRounding(TencentCandle day, double value, int decimals) {
    if (day.closeDecimals == decimals) return false;
    final halfTick = 0.5 / pow(10, min(day.closeDecimals, decimals));
    return (day.close - value).abs() <= halfTick + 1e-9;
  }

  bool _ukUnitMatches(TencentCandle day, TencentSnapshot quote) {
    final attached = day.dailySnapshot;
    return attached == null ||
        (attached.code == quote.code && attached.currency == quote.currency);
  }

  bool _keepUkClose(_Feed feed, CandleData? old, CandleData? next) {
    if (old is! TencentCandle ||
        next is! TencentCandle ||
        old.time != next.time ||
        old.volume == null ||
        old.volume != next.volume ||
        old.isAdjusted != next.isAdjusted ||
        old.missingPrice ||
        next.missingPrice ||
        old.hasRangeConflict ||
        next.hasRangeConflict ||
        !_ukClosedOn(next.time)) {
      _otherUkPrices.remove(feed);
      return false;
    }
    if (old.close == next.close) return false;
    _otherUkPrices[feed] = next.close;
    return true;
  }

  String? _ukCloseNotice(_Feed feed, CandleData bar) {
    if (_market != TencentMarket.uk ||
        bar is! TencentCandle ||
        !_ukClosedOn(bar.time)) {
      return null;
    }
    final other = _otherUkPrices[feed];
    if (other != null) {
      return _tr('末根成交量未变，收盘价有差异 · 保留 {0}，另报 {1}',
          [_quotePrice(bar.close), _quotePrice(other)]);
    }
    // A mismatch can be present on the first load, before any repeat call.
    final day = _dayCandles.lastOrNull;
    final q = _snapshot;
    if (feed == _Feed.day ||
        day is! TencentCandle ||
        q == null ||
        !_ukUnitMatches(day, q) ||
        day.time != bar.time ||
        day.volume != q.volume ||
        day.isAdjusted != bar.isAdjusted ||
        day.missingPrice ||
        bar.missingPrice ||
        day.hasRangeConflict ||
        bar.hasRangeConflict ||
        day.close == bar.close) {
      return null;
    }
    final rounded = _ukRounding(day, bar.close, bar.closeDecimals);
    // The general period check already explains a lower precision bar.
    if (rounded && _needsCloseCheck(bar)) return null;
    final label = rounded ? _tr('末根价差在舍入范围内') : _tr('末根收盘价与日K不同');
    return _tr('{0} · 本周期 {1} · 日K {2}', [
      label,
      bar.close.toStringAsFixed(bar.closeDecimals),
      day.close.toStringAsFixed(day.closeDecimals)
    ]);
  }

  // The daily response can contain a different quote even when the header
  // agrees with the bar. Only compare snapshots of the same completed trade
  // date, volume and currency. Keep the independently selected quote intact.
  String? get _ukDayNotice {
    final q = _ukQuote;
    final day = _dayCandles.lastOrNull;
    if (q == null ||
        q.last == null ||
        day is! TencentCandle ||
        day.isAdjusted ||
        day.missingPrice ||
        day.hasRangeConflict ||
        !_ukClosedOn(day.time) ||
        (q.volume ?? 0) <= 0 ||
        day.volume != q.volume) {
      return null;
    }
    if (!_ukUnitMatches(day, q)) return null;
    final attached = day.dailySnapshot;
    final candidates = [
      ('快照', q.last),
      ('另一快照', _otherUkPrices[_Feed.snapshot]),
      if (attached != null &&
          attached.time == q.time &&
          attached.status == q.status &&
          attached.volume == q.volume)
        ('日K附带快照', attached.last),
    ];
    for (final (source, value) in candidates) {
      if (value == null || value == day.close) continue;
      if (_needsCloseCheck(day) && _ukRounding(day, value, q.decimals)) {
        continue;
      }
      final close = day.close.toStringAsFixed(day.closeDecimals);
      return _tr('{0} 日K收盘 {1} · {2} {3} {4}', [
        _dateLabel(day.time),
        close,
        _tr(source),
        _quotePrice(value),
        q.currency
      ]);
    }
    return null;
  }

  String? get _ukPriorLabel => _ukPriorComparison?.label;
  String? get _ukPriorNotice => _ukPriorComparison?.notice;

  ({String label, String notice})? get _ukPriorComparison {
    final q = _ukQuote;
    final prior = _orderBook?.previousClose;
    if (q == null || prior == null || prior <= 0 || _dayCandles.length < 2) {
      return null;
    }
    final today = _dayCandles.last;
    final previous = _dayCandles[_dayCandles.length - 2];
    if (today is! TencentCandle ||
        previous is! TencentCandle ||
        today.isAdjusted ||
        previous.isAdjusted ||
        !_ukUnitMatches(today, q) ||
        !DateUtils.isSameDay(today.time, q.time) ||
        !previous.time.isBefore(today.time) ||
        previous.missingClose ||
        previous.hasRangeConflict ||
        previous.close == prior) {
      return null;
    }
    final digits = q.previousCloseDecimals ?? q.decimals;
    final rounded = _ukRounding(previous, prior, digits);
    final close = previous.close.toStringAsFixed(previous.closeDecimals);
    final values = _tr('快照昨收 {0} · {1} 未复权日K收盘 {2}',
        [prior.toStringAsFixed(digits), _dateLabel(previous.time), close]);
    return (
      label: rounded ? _tr('昨收与日K精度不同') : _tr('昨收与日K有差异'),
      notice: rounded ? _tr('{0} · 价差在舍入范围内', [values]) : values,
    );
  }

  String? get _ukMinuteNotice {
    final q = _ukQuote;
    final end = _intradayLine.lastOrNull;
    if (q == null ||
        q.last == null ||
        end is! TencentMinutePoint ||
        !end.hasPrice ||
        end.isReference ||
        !DateUtils.isSameDay(end.time, q.time) ||
        end.time.isAfter(q.time) ||
        end.time.hour != 16 ||
        end.time.minute != 30 ||
        end.cumulativeVolume == null ||
        end.cumulativeVolume != q.volume ||
        end.value == q.last) {
      return null;
    }
    final clock = _formatClock(q.time.hour * 60 + q.time.minute);
    return _tr('16:30 分时末价 {0} · {1} 快照 {2}',
        [_quotePrice(end.value), clock, _quotePrice(q.last)]);
  }
}
