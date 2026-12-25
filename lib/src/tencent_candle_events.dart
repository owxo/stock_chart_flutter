part of 'tencent_stock_chart_page.dart';

// A weekly/monthly response may not carry an action documented on
// its daily record. Cache only action metadata for the current listing.
class _OlderSplits {
  final events = <DateTime, String>{};
  DateTime? first;
  DateTime? through;
  int? pendingGeneration;
  bool failed = false;

  // Preserve confirmed events as the 320-session daily window moves.
  // Inside that window the latest daily response remains authoritative.
  void rememberDaily(List<CandleData> days) {
    if (first == null || days.isEmpty) return;
    events.removeWhere((date, _) => !date.isBefore(days.first.time));
    for (final candle in days.whereType<TencentCandle>()) {
      if (candle.split case final split?) events[split.date] = split.text;
    }
  }

  void clear() {
    events.clear();
    first = null;
    through = null;
    pendingGeneration = null;
    failed = false;
  }
}

extension _HistoricalActions on _TencentStockChartPageState {
  // Show the two source prices alongside a confirmed cash distribution.
  // Never infer a dividend from a gap or recompute the previous close.
  String? get _distributionNotice {
    final quote = _snapshot;
    final day = _dayCandles.lastOrNull;
    if (quote == null ||
        quote.isInactive ||
        (_market != TencentMarket.hongKong &&
            (_market != TencentMarket.us || quote.currency != 'USD')) ||
        day is! TencentCandle ||
        day.distribution == null ||
        day.isAdjusted ||
        !DateUtils.isSameDay(day.time, quote.time)) {
      return null;
    }
    final terms = day.distribution!.replaceAll(RegExp(r'[;；]+$'), '');
    final event = _tr('{0} 除息 · {1}', [_dateLabel(day.time), terms]);
    final prior = _orderBook?.previousClose;
    if (prior == null || prior <= 0 || _dayCandles.length < 2) return event;
    final previous = _dayCandles[_dayCandles.length - 2];
    if (previous is! TencentCandle ||
        previous.isAdjusted ||
        previous.missingClose ||
        previous.hasRangeConflict ||
        !previous.time.isBefore(day.time) ||
        previous.close == prior) {
      return event;
    }
    final prices = _tr('快照昨收 {0} · {1} 未复权日K收盘 {2}', [
      _quotePrice(prior),
      _dateLabel(previous.time),
      previous.close.toStringAsFixed(previous.closeDecimals)
    ]);
    return '$event · $prices';
  }

  bool get _pairedCounter =>
      TencentQuoteDataSource.needsCounterHistory(_symbol);

  void _updateCandleEvents() {
    // A single counter's rolling daily window cannot supersede paired evidence.
    if (!_pairedCounter) _olderSplits.rememberDaily(_dayCandles);
    _candleEvents = _CandleEvents.byPeriod({
      _Feed.day: _dayCandles,
      _Feed.week: _weekCandles,
      _Feed.month: _monthCandles,
    }, _olderSplits);
  }

  // Also gate the first paint while the tab is animating or the daily
  // request is still in flight. An idle fetch alone does not prove coverage.
  bool _needsActionHistory(_Feed period) {
    if ((_market != TencentMarket.us && _market != TencentMarket.hongKong) ||
        isTencentOverseasIndex(_symbol) ||
        (period != _Feed.week &&
            period != _Feed.month &&
            !(period == _Feed.day && _pairedCounter))) {
      return false;
    }
    final first = _candles(period).firstOrNull;
    if (first is! TencentCandle || first.isAdjusted) return false;
    if (_pairedCounter) {
      final oldest = _olderSplits.first;
      final newest = _olderSplits.through;
      return oldest == null ||
          newest == null ||
          first.time.isBefore(oldest) ||
          _candles(period).last.time.isAfter(newest);
    }
    final covered = _olderSplits.first ?? _dayCandles.firstOrNull?.time;
    return covered == null || first.time.isBefore(covered);
  }

  // Fetch only when an uncovered, unadjusted period is opened. Each
  // completion rechecks the active period before requesting another page.
  void _checkOlderSplits() async {
    final period = _visibleFeed;
    if (!_needsActionHistory(period) ||
        _tabController.indexIsChanging ||
        !_completed.contains(_Feed.day) ||
        !_completed.contains(period) ||
        _olderSplits.pendingGeneration == _candleGeneration) {
      return;
    }
    final series = _candles(period);
    final through = _olderSplits.through;
    final latest = _pairedCounter &&
        (through == null || series.last.time.isAfter(through));
    final before = latest
        ? DateUtils.addDaysToDate(series.last.time, 1)
        : _olderSplits.first ??
            _dayCandles.firstOrNull?.time ??
            DateUtils.addDaysToDate(series.last.time, 1);
    final request = _requestGeneration;
    final generation = _candleGeneration;
    _olderSplits.pendingGeneration = generation;
    if (_olderSplits.failed) {
      _olderSplits.failed = false;
      _applyOlderSplits();
    }
    final page = await _tryQuote(_quoteDataSource.fetchOlderSplits(
        _symbol, series.first.time, before,
        requiredSession: latest ? series.last.time : null));
    if (!_isCurrentRequest(request) || generation != _candleGeneration) return;
    _olderSplits.pendingGeneration = null;
    _olderSplits.failed = page == null;
    if (page != null) {
      if (latest) {
        _olderSplits.events.clear();
        _olderSplits.through = series.last.time;
      }
      _olderSplits.first = page.first;
      _olderSplits.events.addAll(page.splits);
    }
    _applyOlderSplits();
    if (page != null) _checkOlderSplits();
  }
}

/// The same corporate action can appear on the daily and weekly feeds but
/// be omitted from the monthly row. Only segment charts using raw prices.
class _CandleEvents {
  const _CandleEvents(this.indices, this.notices);

  final Set<int> indices;
  final List<ChartMessage> notices;

  // A long interval may be a suspension or a limitation of the feed.
  // Report the actual dates without inferring the cause or inventing bars.
  static ChartMessage? _longestGap(List<CandleData> candles) {
    const threshold = Duration(days: 90);
    var longest = Duration.zero;
    var end = 0;
    for (var i = 1; i < candles.length; i++) {
      final from = candles[i - 1].time;
      final to = candles[i].time;
      // Calendar dates in the market must not depend on local DST changes.
      final elapsed = DateTime.utc(to.year, to.month, to.day)
          .difference(DateTime.utc(from.year, from.month, from.day));
      if (elapsed > longest) {
        longest = elapsed;
        end = i;
      }
    }
    if (longest < threshold) return null;
    return ChartMessage('{0} 至 {1} 相隔 {2} 天 · 指标按已有记录计算', [
      _dateLabel(candles[end - 1].time),
      _dateLabel(candles[end].time),
      longest.inDays
    ]);
  }

  static Map<_Feed, _CandleEvents> byPeriod(
      Map<_Feed, List<CandleData>> histories, _OlderSplits older) {
    final splits = {...older.events};
    for (final series in histories.values) {
      for (final candle in series.whereType<TencentCandle>()) {
        final split = candle.split;
        if (split != null) splits[split.date] = split.text;
      }
    }
    final dates = splits.keys.toList()..sort();
    final result = <_Feed, _CandleEvents>{};
    for (final entry in histories.entries) {
      final candles = entry.value;
      final first = candles.firstOrNull;
      if (first is! TencentCandle) continue;
      final records = candles.whereType<TencentCandle>();
      final conflicts = records.where((bar) => bar.hasRangeConflict).length;
      final notices = <ChartMessage>[
        if (conflicts > 0) ChartMessage('{0} 根高低价异常 · 保留原值', [conflicts]),
        if (records.any((bar) => bar.missingClose))
          const ChartMessage('零价留空 · 缺收盘价处指标断开')
        else if (records.any((bar) => bar.missingPrice))
          const ChartMessage('部分报价精度不足 · 零价留空'),
        if (_longestGap(candles) case final gap?) gap,
      ];
      final indices = <int>{};
      DateTime? latest;
      var index = 0;
      var count = 0;
      for (final date in first.isAdjusted ? const <DateTime>[] : dates) {
        if (date.isBefore(first.time)) continue;
        while (index < candles.length && candles[index].time.isBefore(date)) {
          index++;
        }
        if (index == candles.length) break;
        indices.add(index);
        latest = date;
        count++;
      }
      if (latest != null) {
        final event = '${_dateLabel(latest)} ${splits[latest]}';
        notices.insert(
            0,
            count == 1
                ? ChartMessage('{0}', [event])
                : ChartMessage('共{0}次股本变动，最近一次 {1}', [count, event]));
      }
      if (notices.isNotEmpty) {
        result[entry.key] = _CandleEvents(indices, notices);
      }
    }
    return result;
  }
}

// In an unadjusted feed a rounded zero cannot be used as a traded price.
// Never apply this rule to an adjusted series, which may cross zero.
extension _QuotedPrices on TencentCandle {
  bool get missingClose => !isAdjusted && close == 0;
  bool get missingPrice =>
      !isAdjusted && (open == 0 || high == 0 || low == 0 || close == 0);

  bool get hasRangeConflict {
    bool quoted(double value) => isAdjusted || value != 0;
    bool outside(double value) =>
        quoted(value) &&
        ((quoted(low) && value < low) || (quoted(high) && value > high));
    return (quoted(low) && quoted(high) && low > high) ||
        outside(open) ||
        outside(close);
  }
}
