part of 'tencent_quote_data_source.dart';

final _beijingStock = RegExp(r'^bj920[0-9]{3}$');
final _trendTime = RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$');

typedef _BeijingSession = ({String code, DateTime day, double previousClose});
typedef _Trend = ({double price, double average});

/// Only the latest session is retained. Cache the source's original prices too
/// so that corrected Tencent minutes are checked again, even without a fetch.
class _BeijingAverages {
  _BeijingAverages(this.session);
  final _BeijingSession session;
  final values = <DateTime, _Trend>{};
  Future<void>? pending;
  DateTime? lastAttempt;

  void accept(Map<String, dynamic> json) {
    final data = json['data'];
    if (json['rc'] != 0 ||
        data is! Map ||
        data['code'] != session.code ||
        data['market'] != 0 ||
        data['type'] != 81 ||
        _parsePositive(data['preClose']) != session.previousClose) {
      return;
    }
    final seconds = data['time'];
    if (seconds is! int || seconds < 1000000000 || seconds >= 10000000000) {
      return;
    }
    final update =
        DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true)
            .add(const Duration(hours: 8));
    final through = DateTime(
        update.year, update.month, update.day, update.hour, update.minute);
    if (DateTime(update.year, update.month, update.day) != session.day) return;
    final rows = data['trends'];
    if (rows is! List) return;
    final accepted = <DateTime, _Trend>{};
    final seen = <DateTime>{};
    for (final row in rows) {
      if (row is! String) continue;
      final fields = row.split(',');
      if (fields.length != 8 || !_trendTime.hasMatch(fields.first)) continue;
      final stamp = fields.first;
      if (_parseTencentDate(stamp.substring(0, 10)) != session.day) continue;
      final time =
          _atMinute(session.day, stamp.substring(11).replaceFirst(':', ''));
      if (time == null || time.isAfter(through)) continue;
      if (!seen.add(time)) {
        accepted.remove(time);
        continue;
      }
      final price = _parsePositive(fields[2]);
      final average = _parsePositive(fields[7]);
      if (price != null && average != null) {
        accepted[time] = (price: price, average: average);
      }
    }
    // A partial update must not erase minutes absent from this response.
    for (final time in seen) {
      values.remove(time);
    }
    values.addAll(accepted);
  }
}

extension _BeijingSupplement on TencentQuoteDataSource {
  Future<void> _readBeijing(_BeijingAverages cache) async {
    final endpoint = Uri.parse(
        'https://push2his.eastmoney.com/api/qt/stock/trends2/get'
        '?secid=0.${cache.session.code}&fields1=f1,f2,f3,f4,f5,f6,f7,f8,f9,f10,f11'
        '&fields2=f51,f52,f53,f54,f55,f56,f57,f58&ndays=1&iscr=0&iscca=0');
    const limit = Duration(milliseconds: 1500);
    try {
      cache.accept(await _getJson(endpoint,
          deadline: timeout < limit ? timeout : limit));
    } on Exception {
      // The optional feed can be unavailable, malformed, delayed or blocked
      // by a browser. Return Tencent's data and any previously verified rows.
    } finally {
      cache.pending = null;
    }
  }

  Future<TencentMinuteQuote> _supplementBeijing(
      String symbol, TencentMinuteQuote quote) async {
    final day = quote.sessionDate;
    final snap = quote.snapshot;
    final previous = quote.orderBook?.previousClose;
    if (day == null ||
        snap == null ||
        snap.isInactive ||
        snap.code != symbol.substring(2) ||
        previous == null ||
        DateTime(snap.time.year, snap.time.month, snap.time.day) != day) {
      return quote;
    }
    bool eligible(TencentMinutePoint point) {
      final minute = point.time.hour * 60 + point.time.minute;
      return ((minute >= 570 && minute <= 690) ||
              (minute > 780 && minute <= 900)) &&
          !point.time.isAfter(snap.time) &&
          point.hasPrice &&
          !point.isReference &&
          (point.cumulativeVolume ?? 0) > 0 &&
          point.cumulativeTurnover == null &&
          point.averagePrice == null &&
          !point.averagePriceWithheld &&
          (point.sessionPreviousClose == null ||
              point.sessionPreviousClose == previous);
    }

    final candidates =
        quote.timeline.whereType<TencentMinutePoint>().where(eligible);
    if (candidates.isEmpty) return quote;
    final key = (code: snap.code, day: day, previousClose: previous);
    if (_beijingAverages?.session != key) {
      _beijingAverages = _BeijingAverages(key);
    }
    final cache = _beijingAverages!;
    final now = DateTime.now();
    final last = cache.lastAttempt;
    if (cache.pending == null &&
        (last == null || now.difference(last) >= const Duration(seconds: 45)) &&
        candidates.any((p) => cache.values[p.time]?.price != p.value)) {
      cache.lastAttempt = now;
      cache.pending = _readBeijing(cache);
    }
    if (cache.pending != null) await cache.pending;
    final changed = <DateTime, TencentMinutePoint>{};
    for (final p in candidates) {
      final entry = cache.values[p.time];
      if (entry == null ||
          entry.price != p.value ||
          (snap.low != null && entry.average < snap.low!) ||
          (snap.high != null && entry.average > snap.high!)) {
        continue;
      }
      changed[p.time] = TencentMinutePoint(
          time: p.time,
          value: p.value,
          priceDecimals: p.priceDecimals,
          sessionPreviousClose: p.sessionPreviousClose,
          volume: p.volume,
          lateBondClose: p.lateBondClose,
          cumulativeVolume: p.cumulativeVolume,
          cumulativeTurnover: p.cumulativeTurnover,
          isReference: p.isReference,
          volumeRevised: p.volumeRevised,
          volumeCorrected: p.volumeCorrected,
          averagePrice: entry.average,
          averagePriceWithheld: p.averagePriceWithheld);
    }
    if (changed.isEmpty) return quote;
    List<LinePoint> merge(List<LinePoint> source) =>
        [for (final p in source) changed[p.time] ?? p];
    final timeline = merge(quote.timeline);
    return TencentMinuteQuote(
        points: identical(quote.points, quote.timeline)
            ? timeline
            : merge(quote.points),
        timeline: timeline,
        orderBook: quote.orderBook,
        snapshot: snap,
        extendedQuote: quote.extendedQuote,
        issue: quote.issue,
        sessionDate: day);
  }
}
