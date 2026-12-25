part of 'tencent_stock_chart_page.dart';

extension _SessionNotices on _TencentStockChartPageState {
  String? _lineNotice(List<LinePoint> line,
      {required bool minute, required String? precisionNotice}) {
    final points = line.whereType<TencentMinutePoint>();
    final notices = [
      if (_historyNotice(line.last.time) case final history?) history,
      if (_hkClosingInterval case final close? when close.total != null)
        _tr('收盘汇总 · 分时 {0} / 五日 16:00 · 15:59 后合计，未计入分钟柱', [close.clock]),
      if (minute || _hkClosingInterval != null)
        if (_hkClosingReference case final reference?) reference,
      if (!minute)
        if (_fiveDayGap(line) case final gap?) gap,
      if (precisionNotice != null) precisionNotice,
      if (minute) ...[
        if (_ukClosingMoveNotice case final warning?) warning,
        if (_ukMinuteNotice case final warning?) warning,
      ],
      if (_outsideQuoteRange(points)) _tr('部分分时价超出快照区间'),
      if (_usCloseNotice(line, fiveDay: !minute) case final warning?) warning,
      if (_mainlandCloseNotice(minute ? _intradayLine : line)
          case final warning?)
        warning,
      if (_referenceNotice(points) case final reference?) reference,
      if (points.any((p) => p.averagePriceWithheld))
        _market == TencentMarket.hongKong
            ? _tr('部分均价超出当日区间，已留空')
            : _tr('部分均价精度不足，已留空'),
    ];
    return notices.isEmpty ? null : notices.join(' · ');
  }

  // The current session uses its timestamped snapshot. A completed HK
  // session can instead be checked against its own unadjusted daily range.
  List<LinePoint> _checkedFiveDayLine() {
    final source = _fiveDaySource;
    if (_market != TencentMarket.hongKong ||
        _isHkIndex ||
        source.isEmpty ||
        _dayCandles.isEmpty) {
      return source;
    }
    final latest = DateUtils.dateOnly(source.last.time);
    final days = <DateTime, TencentCandle>{
      for (final day in _dayCandles.whereType<TencentCandle>())
        if (!day.isAdjusted &&
            day.time.isBefore(latest) &&
            day.high > 0 &&
            day.low > 0 &&
            !day.hasRangeConflict)
          day.time: day,
    };
    List<LinePoint>? result;
    TencentCandle? day;
    DateTime? date;
    for (var i = 0; i < source.length; i++) {
      final p = source[i];
      if (p is! TencentMinutePoint || p.averagePrice == null) continue;
      if (!DateUtils.isSameDay(date, p.time)) {
        date = DateUtils.dateOnly(p.time);
        day = days[date];
      }
      final average = p.averagePrice!;
      if (day == null ||
          (average >= day.low - 1e-9 && average <= day.high + 1e-9)) {
        continue;
      }
      result ??= source.toList(growable: false);
      result[i] = TencentMinutePoint(
        time: p.time,
        lateBondClose: p.lateBondClose,
        value: p.value,
        priceDecimals: p.priceDecimals,
        volume: p.volume,
        cumulativeVolume: p.cumulativeVolume,
        cumulativeTurnover: p.cumulativeTurnover,
        isReference: p.isReference,
        volumeRevised: p.volumeRevised,
        averagePriceWithheld: true,
      );
    }
    return result ?? source;
  }

  // Keep the endpoint for each historical session, including a later
  // execution that invalidates an earlier reference. US minutes omit amounts.
  Map<DateTime, String> get _dailyReferenceNotes {
    final hk = _market == TencentMarket.hongKong;
    if ((!hk && _market != TencentMarket.us) ||
        isTencentOverseasIndex(_symbol)) {
      return const {};
    }
    final ends = <DateTime, TencentMinutePoint>{};
    final zeroDays = <DateTime>{};
    DateTime? date;
    for (final point in _fiveDayLine.whereType<TencentMinutePoint>()) {
      if (date == null || !DateUtils.isSameDay(date, point.time)) {
        date = DateUtils.dateOnly(point.time);
        zeroDays.add(date);
      }
      ends[date] = point;
      if (!point.isReference ||
          point.cumulativeVolume != 0 ||
          (hk && point.cumulativeTurnover != 0)) {
        zeroDays.remove(date);
      }
    }
    final current = _session;
    if (current != null) {
      // Current single-session and snapshot checks take precedence over
      // an older five-day response, even before the first trade.
      zeroDays.remove(current);
      ends.remove(current);
      if (_zeroVolumeReference(current, 0)) zeroDays.add(current);
      if (_hkClosingReference != null) {
        ends[current] = _intradayLine.last as TencentMinutePoint;
      }
    }
    final notes = <DateTime, String>{};
    for (final day in _dayCandles.whereType<TencentCandle>()) {
      if (day.missingClose || day.hasRangeConflict) continue;
      if (day.volume == 0 && zeroDays.contains(day.time)) {
        notes[day.time] = _tr('零成交参考价');
        continue;
      }
      // Only the unadjusted close can be compared with the exact minute
      // price. A historical HK close is timestamped 16:00 in the five-day feed.
      final end = ends[day.time];
      if (hk &&
          !day.isAdjusted &&
          end != null &&
          end.time.hour == 16 &&
          (end.time.minute == 0 || day.time == current) &&
          end.isReference &&
          (day.volume ?? 0) > 0 &&
          end.cumulativeVolume == day.volume &&
          end.value == day.close) {
        notes[day.time] = _tr('收盘参考价');
      }
    }
    return notes;
  }

  // Tencent can timestamp the same close at 16:00 in the five-day feed
  // and much later in the single session. Only pair identical endpoints
  // and baselines. Keep both feeds intact, including their original clocks.
  ({String clock, double? total})? get _hkClosingInterval {
    if (_market != TencentMarket.hongKong ||
        _intradayLine.length < 2 ||
        _fiveDayLine.length < 2) {
      return null;
    }
    final end = _intradayLine.last;
    final close = _fiveDayLine.last;
    final before = _intradayLine[_intradayLine.length - 2];
    final baseline = _fiveDayLine[_fiveDayLine.length - 2];
    if (end is! TencentMinutePoint ||
        close is! TencentMinutePoint ||
        before is! TencentMinutePoint ||
        baseline is! TencentMinutePoint ||
        !DateUtils.isSameDay(end.time, close.time) ||
        close.time.hour != 16 ||
        close.time.minute != 0 ||
        !end.time.isAfter(close.time) ||
        before.time != baseline.time ||
        close.time.difference(baseline.time).inMinutes != 1 ||
        before.cumulativeVolume != baseline.cumulativeVolume ||
        end.cumulativeVolume != close.cumulativeVolume ||
        end.value != close.value ||
        close.volume == null) {
      return null;
    }
    // A matching reference price has no closing volume to plot or sum.
    // Check amounts too, so a corrected counter cannot look like a match.
    if (close.volume == 0 &&
        (!end.isReference ||
            !close.isReference ||
            before.value != baseline.value ||
            before.cumulativeTurnover != baseline.cumulativeTurnover ||
            end.cumulativeTurnover != close.cumulativeTurnover)) {
      return null;
    }
    return (
      clock: _formatClock(end.time.hour * 60 + end.time.minute),
      total: close.volume == 0 ? null : close.volume,
    );
  }

  // The strip describes the snapshot, so the last minute must explain
  // exactly this quote. An ensuing trade invalidates the reference label.
  String? get _hkClosingReference {
    if (_market != TencentMarket.hongKong ||
        _isHkIndex ||
        _intradayLine.length < 2) {
      return null;
    }
    final q = _snapshot;
    final end = _intradayLine.last;
    if (q == null ||
        q.isInactive ||
        end is! TencentMinutePoint ||
        !end.isReference ||
        end.time.hour != 16 ||
        end.volume != 0 ||
        (end.cumulativeVolume ?? 0) <= 0 ||
        end.cumulativeVolume != q.volume ||
        end.value != q.last ||
        !DateUtils.isSameDay(end.time, q.time) ||
        end.time.isAfter(q.time)) {
      return null;
    }
    // Keep the final move when the auction quote changed. A flat close can
    // also carry a reference from earlier in the session. The parser ends
    // that run on a trade, a counter correction or a gap in coverage.
    final prior = _intradayLine[_intradayLine.length - 2];
    final base = prior.value != end.value
        ? prior
        : _intradayLine.reversed
            .whereType<TencentMinutePoint>()
            .where((p) => !p.isReference)
            .firstOrNull;
    if (base == null) return null;
    final move = base.value == end.value
        ? _tr('报价变动后回到 {0}', [_quotePrice(end.value)])
        : _tr('报价由 {0} 变为 {1}',
            [_quotePrice(base.value), _quotePrice(end.value)]);
    final clock = _formatClock(end.time.hour * 60 + end.time.minute);
    final times = _hkClosingInterval == null
        ? _tr('分时 {0}', [clock])
        : _tr('分时 {0} / 五日 16:00', [clock]);
    return _tr('{0} · {1}，量额未变，收盘价仅供参考', [times, move]);
  }

  // The chart gives each available day equal width. Flag a gap of at least
  // a calendar week without inferring why intermediate dates are absent.
  String? _fiveDayGap(List<LinePoint> line) {
    var longest = 0;
    String? notice;
    var previous = line.first.time;
    for (final point in line) {
      final next = point.time;
      if (DateUtils.isSameDay(previous, next)) continue;
      final days = DateTime.utc(next.year, next.month, next.day)
          .difference(DateTime.utc(previous.year, previous.month, previous.day))
          .inDays;
      if (days >= 7 && days > longest) {
        longest = days;
        notice = _tr('{0} 至 {1} 相隔 {2} 天',
            [_dateLabel(previous), _dateLabel(next), days]);
      }
      previous = next;
    }
    return notice;
  }

  // After the first trade the UK feed lacks turnover, so a price change
  // on the same share counter alone cannot classify a closing reference.
  String? get _ukClosingMoveNotice {
    if (!_isUkStock || _intradayLine.length < 2) return null;
    final end = _intradayLine.last;
    final before = _intradayLine[_intradayLine.length - 2];
    if (end is! TencentMinutePoint ||
        before is! TencentMinutePoint ||
        end.time.hour != 16 ||
        end.time.minute != 30 ||
        !isConsecutiveTradingMinute(before.time, end.time, _market) ||
        !before.hasPrice ||
        !end.hasPrice ||
        before.value == end.value ||
        end.cumulativeVolume == null ||
        before.cumulativeVolume != end.cumulativeVolume) {
      return null;
    }
    final from = before.value.toStringAsFixed(before.priceDecimals);
    final to = end.value.toStringAsFixed(end.priceDecimals);
    return _tr('16:29 至 16:30 报价由 {0} 变为 {1}，累计量未增加', [from, to]);
  }

  String? _referenceNotice(Iterable<TencentMinutePoint> points) {
    final references = points.where((p) => p.isReference);
    if (references.isEmpty) return null;
    if (_market == TencentMarket.uk &&
        _zeroVolumeReference(points.last.time, _snapshot?.volume)) {
      return _tr('当日无成交，灰线为参考报价');
    }
    if (_market == TencentMarket.us) {
      if (points.every((p) => p.cumulativeVolume == 0)) {
        return _tr('分时成交量为零，灰线为参考报价');
      }
      if (!DateUtils.isSameDay(points.first.time, points.last.time)) {
        return _tr('灰线为零成交日或首笔成交前的参考报价');
      }
    }
    if (_market == TencentMarket.hongKong) {
      if (points.every((p) => p.cumulativeVolume == 0)) {
        return _tr('成交量为零，灰线为参考报价');
      }
      if (!DateUtils.isSameDay(points.first.time, points.last.time) ||
          references.any((p) => (p.cumulativeVolume ?? 0) > 0)) {
        return references.any((p) => p.cumulativeVolume == 0)
            ? _tr('灰线为首笔成交前参考价或无新增成交的报价')
            : _tr('灰线为无新增成交的参考报价');
      }
    }
    return _tr('灰线为首笔成交前参考价');
  }

  // A later quote may cover a longer session than the chart. Never apply
  // its bounds to earlier trading days, or to prices after the quote.
  bool _outsideQuoteRange(Iterable<TencentMinutePoint> points) {
    final quote = switch (_market) {
      TencentMarket.hongKong => _snapshot,
      TencentMarket.us when !isTencentUsIndex(_symbol) => _snapshot,
      TencentMarket.uk => _ukQuote,
      _ => null,
    };
    if (quote == null || quote.isInactive) return false;
    final high = quote.high;
    final low = quote.low;
    if (high == null || low == null || low > high) return false;
    return points.any((p) =>
        p.hasPrice &&
        !p.isReference &&
        (!_market.usesUsMinute || (p.cumulativeVolume ?? 0) > 0) &&
        (p.value > high || p.value < low) &&
        !p.time.isAfter(quote.time) &&
        DateUtils.isSameDay(p.time, quote.time));
  }

  // The US chart stops at 16:00 while a separate snapshot has second
  // precision. Compare like-for-like share counts, never after-hours trades.
  String? _usCloseNotice(List<LinePoint> line,
      {bool fiveDay = false, bool requireDay = false}) {
    if (_market != TencentMarket.us || isTencentUsIndex(_symbol)) return null;
    final q = _snapshot;
    final end = line.lastOrNull;
    if (q == null ||
        q.isInactive ||
        q.last == null ||
        end is! TencentMinutePoint ||
        !end.hasPrice ||
        end.isReference ||
        end.time.hour != 16 ||
        end.time.minute != 0 ||
        !DateUtils.isSameDay(end.time, q.time) ||
        end.time.isAfter(q.time) ||
        (end.cumulativeVolume ?? 0) <= 0 ||
        end.cumulativeVolume != q.volume ||
        end.value == q.last) {
      return null;
    }
    final day = _dayCandles.lastOrNull;
    final confirmed = day is TencentCandle &&
        !day.isAdjusted &&
        !day.missingPrice &&
        !day.hasRangeConflict &&
        DateUtils.isSameDay(day.time, q.time) &&
        day.volume == q.volume &&
        day.close == q.last;
    if (requireDay && !confirmed) return null;
    final price =
        end.value.toStringAsFixed(max(end.priceDecimals, _priceDecimals));
    final clock = q.time.toIso8601String().substring(11, 19);
    return _tr('16:00 {0}末价 {1} · {2} 快照{3} {4}', [
      _tr(fiveDay ? '五日' : '分时'),
      price,
      clock,
      confirmed ? _tr('及未复权日K') : '',
      _quotePrice(q.last)
    ]);
  }

  // Keep all original counters and prices available to the session switch.
  // On a shortened session the feed can repeat one quote until normal close.
  // Suppress that tail only if price and every reported counter are unchanged.
  List<LinePoint>? _withoutRepeatedTail(List<LinePoint> line) {
    if (line.length < 2) return null;
    final hk = _market == TencentMarket.hongKong;
    final end = line.last.time;
    if (end.hour * 60 + end.minute < 959) return null;
    final boundary = hk ? 12 : 13;
    final index = line.lastIndexWhere((p) =>
        p.time.hour == boundary &&
        p.time.minute == 0 &&
        DateUtils.isSameDay(p.time, end));
    if (index < 1 || index + 1 == line.length) return null;
    final anchor = line[index];
    if (anchor is! TencentMinutePoint ||
        !anchor.hasPrice ||
        (anchor.cumulativeVolume ?? 0) <= 0 ||
        (hk && (anchor.cumulativeTurnover ?? 0) <= 0)) {
      return null;
    }
    // A partial or halted series is not sufficient evidence for this filter.
    if (line.length - index - 1 < 179) return null;
    for (final p in line.skip(index + 1)) {
      if (p is! TencentMinutePoint ||
          p.value != anchor.value ||
          p.cumulativeVolume != anchor.cumulativeVolume ||
          p.cumulativeTurnover != anchor.cumulativeTurnover ||
          !DateUtils.isSameDay(p.time, end)) {
        return null;
      }
    }
    return line.sublist(0, index + 1);
  }

  List<LinePoint>? _regularSession(List<LinePoint> line) {
    if (_embedded &&
        (_market == TencentMarket.hongKong || _market == TencentMarket.us)) {
      final compact = _withoutRepeatedTail(line);
      if (compact != null) return compact;
    }
    if (_embedded && _isHkIndex && line.length > 1) {
      // A late identical summary (e.g. 18:30) must not stretch the plot.
      // Keep it accessible, and never discard an actual change.
      final last = line.last, prev = line[line.length - 2];
      if (last is TencentMinutePoint &&
          prev is TencentMinutePoint &&
          last.time.hour * 60 + last.time.minute > 970 &&
          DateUtils.isSameDay(prev.time, last.time) &&
          last.value == prev.value &&
          last.cumulativeTurnover != null &&
          last.cumulativeTurnover == prev.cumulativeTurnover) {
        return line.sublist(0, line.length - 1);
      }
      return null;
    }
    if (!_embedded ||
        _market != TencentMarket.mainland ||
        isTencentMainlandIndex(_symbol) ||
        isTencentBond(_symbol) ||
        isTencentBondRepo(_symbol) ||
        line.isEmpty) {
      return null;
    }
    final last = line.last.time;
    if (last.hour != 15 || last.minute == 0 || last.minute > 30) return null;
    final close = line.lastIndexWhere((p) =>
        p.time.hour == 15 &&
        p.time.minute == 0 &&
        DateUtils.isSameDay(p.time, last) &&
        _hasPrice(p));
    return close < 0 ? null : line.sublist(0, close + 1);
  }

  // Cash bonds and repos can continue trading after 15:00.
  int get _mainlandCloseMinute =>
      15 * 60 +
      ((isTencentBondRepo(_symbol) || isTencentLateBond(_symbol)) ? 30 : 0);

  String? _mainlandCloseNotice(List<LinePoint> line) {
    if (_market != TencentMarket.mainland && _market != TencentMarket.beijing) {
      return null;
    }
    final quote = _snapshot;
    final day = _dayCandles.lastOrNull;
    final cutoff = _mainlandCloseMinute;
    if (quote == null ||
        quote.isInactive ||
        quote.time.hour * 60 + quote.time.minute < cutoff ||
        day == null ||
        !DateUtils.isSameDay(quote.time, day.time)) {
      return null;
    }
    final index = line.lastIndexWhere((p) =>
        p is TencentMinutePoint &&
        p.time.hour * 60 + p.time.minute == cutoff &&
        DateUtils.isSameDay(p.time, day.time));
    if (index == -1) return null;
    final close = line[index] as TencentMinutePoint;
    final notices = <String>[];
    if (isTencentMainlandIndex(_symbol) &&
        quote.time.isAfter(close.time) &&
        close.hasPrice &&
        quote.last == day.close &&
        close.value != day.close) {
      final clock = _formatClock(quote.time.hour * 60 + quote.time.minute);
      final level =
          close.value.toStringAsFixed(max(_priceDecimals, close.priceDecimals));
      notices.add(_tr('15:00 分时 {0} · {1} 快照及日K {2}',
          [level, clock, _quotePrice(day.close)]));
    }
    final total = close.cumulativeVolume;
    if (total != null &&
        day.volume != null &&
        day.volume == quote.volume &&
        total != day.volume) {
      notices.add(_tr('{0} 累计量不同 · 分时 {1} · 日K {2} {3}', [
        _formatClock(cutoff),
        _formatPanelVolume(total),
        _formatPanelVolume(day.volume!),
        _tr(_candleVolumeUnit)
      ]));
    } else if (_market == TencentMarket.mainland &&
        !isTencentBondRepo(_symbol) &&
        !isTencentMainlandIndex(_symbol) &&
        total != null &&
        total == day.volume &&
        total == quote.volume) {
      // Compare raw counters, not the per-minute bars (STAR bars use lots).
      // A later quote can include extended trading, so only describe the
      // cutoff while all three sources agree at the regular close.
      var latest = total;
      for (final point in line.skip(index + 1)) {
        final time = point.time;
        final count =
            point is TencentMinutePoint ? point.cumulativeVolume : null;
        if (!DateUtils.isSameDay(time, close.time) ||
            time.hour != 15 ||
            time.minute > 30 ||
            count == null ||
            count < latest) {
          return null;
        }
        latest = count;
      }
      if (latest > total) {
        notices.add(_tr('日K量与 {0} 一致 · 盘后增加 {1} {2}', [
          _formatClock(cutoff),
          _formatPanelVolume(latest - total),
          _tr(_candleVolumeUnit)
        ]));
      }
    }
    return notices.isEmpty ? null : notices.join(' · ');
  }
}
