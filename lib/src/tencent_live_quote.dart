import 'package:flutter/material.dart' show DateUtils;
import 'chart_strings.dart';
import 'tencent_quote_data_source.dart';

/// A comparison only. Neither response is allowed to supply missing fields
/// for the other. In particular, the minute label is not a quote timestamp.
typedef LiveQuoteComparison = ({
  String label,
  String details,
  bool different,
  bool recheck,
});

bool _matchesStock(String symbol, TencentSnapshot q) {
  if (symbol.startsWith('uk')) {
    return !isTencentUkIndex(symbol) && symbol.substring(2) == q.code;
  }
  return q.currency == 'USD' && matchesUsStock(symbol, q.code);
}

/// UsMinute and dayus can describe different trades in the same second.
/// Keep the whole higher-volume quote and book. Do not reject the minute
/// series itself, which can carry genuine corrections to earlier minutes.
bool isSameSecondRollback(
    String symbol, TencentSnapshot? previous, TencentSnapshot next) {
  return previous != null &&
      previous.time == next.time &&
      previous.code == next.code &&
      previous.status == next.status &&
      previous.currency == next.currency &&
      next.currency.isNotEmpty &&
      !previous.isInactive &&
      !next.isInactive &&
      previous.last != null &&
      next.last != null &&
      previous.volume != null &&
      next.volume != null &&
      previous.volume! > next.volume! &&
      _matchesStock(symbol, next) &&
      TencentMarket.of(symbol).inContinuousSession(next.time);
}

LiveQuoteComparison? compareLiveQuote({
  required String symbol,
  required TencentSnapshot quote,
  required String period,
  required String price,
  TencentCandle? bar,
  TencentMinutePoint? minute,
  String? precisionNotice,
  ChartStrings tr = ChartStrings.zh,
}) {
  final market = TencentMarket.of(symbol);
  bool trading(TencentSnapshot q) =>
      !q.isInactive &&
      market.inContinuousSession(q.time) &&
      q.last != null &&
      (q.volume ?? 0) > 0;
  if (!_matchesStock(symbol, quote) ||
      quote.currency.isEmpty ||
      !trading(quote)) {
    return null;
  }
  String clock(DateTime time) => time.toIso8601String().substring(11, 19);
  final first = clock(quote.time);
  final total = quote.volume!;
  final String second, otherPrice, source;
  final double last, shares;
  var newer = false;
  if (bar != null) {
    final attached = bar.dailySnapshot;
    if (attached == null ||
        !trading(attached) ||
        quote.code != attached.code ||
        quote.currency != attached.currency ||
        quote.status != attached.status ||
        !DateUtils.isSameDay(quote.time, bar.time) ||
        !DateUtils.isSameDay(attached.time, bar.time) ||
        bar.isAdjusted ||
        attached.last != bar.close ||
        (bar.volume ?? 0) < attached.volume! ||
        (period == 'day' && bar.volume != attached.volume)) {
      return null;
    }
    source = switch (period) {
      'day' => tr('日K末根'),
      'week' => tr('周K末根'),
      'month' => tr('月K末根'),
      _ => throw ArgumentError.value(period),
    };
    second = clock(attached.time);
    last = bar.close;
    otherPrice = last.toStringAsFixed(bar.closeDecimals);
    shares = attached.volume!;
    // Different transactions can share the same second. A price difference
    // alone, or a later clock with the same total, does not prove a new trade.
    newer = market == TencentMarket.uk &&
        total > shares &&
        !quote.time.isBefore(attached.time);
  } else if (minute != null &&
      DateUtils.isSameDay(quote.time, minute.time) &&
      minute.hasPrice &&
      !minute.isReference &&
      (minute.cumulativeVolume ?? 0) > 0) {
    source = tr('分时');
    second = clock(minute.time).substring(0, 5);
    last = minute.value;
    otherPrice = last.toStringAsFixed(minute.priceDecimals);
    shares = minute.cumulativeVolume!;
  } else {
    return null;
  }
  final priceDiff = quote.last != last;
  final volumeDiff = total != shares;
  final suffix = first == second && volumeDiff
      ? tr(' · 同秒量不同')
      : !priceDiff && volumeDiff
          ? tr(' · 当日量不同')
          : '';
  final notice = precisionNotice == null ? '' : ' · $precisionNotice';
  return (
    label:
        '${tr('快照')} $first $price · $source $second $otherPrice$suffix$notice',
    details: '${tr('快照')} $first　$price ${quote.currency}　${tr('当日 {0} 股', [
          total.toStringAsFixed(0)
        ])}\n'
        '$source $second　$otherPrice ${quote.currency}　${tr('当日 {0} 股', [
          shares.toStringAsFixed(0)
        ])}$notice',
    different: priceDiff || volumeDiff || precisionNotice != null,
    recheck: newer && priceDiff,
  );
}
