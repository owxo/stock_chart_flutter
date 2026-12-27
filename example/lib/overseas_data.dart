import 'dart:convert';
import 'dart:math' show max, min;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show AssetBundle;
import 'package:http/http.dart' as http;
// ignore: implementation_imports
import 'package:stock_chart_flutter/src/exchange_calendar.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';

enum OverseasFeed { minute, fiveDays, daily }

enum OverseasSession {
  pre('盘前'),
  regular('盘中'),
  post('盘后'),
  all('全日');

  const OverseasSession(this.label);
  final String label;
}

bool hasExtendedHours(String symbol) => symbol == 'AAPL' || symbol == 'TSLA';

typedef OverseasPoint = ({
  DateTime time,
  double price,
  double? volume,
  OverseasSession session
});
typedef TradingHours = ({DateTime start, DateTime end});

/// One exchange day of regular trading. No pre/post prices and no weekly or
/// monthly ranges are mixed into this summary.
typedef OverseasQuote = ({
  DateTime date,
  double price,
  double? previous,
  double? high,
  double? low,
  double? open,
  double? volume,
  bool firstBarOpen,
});

DateTime _dayOf(DateTime t) => DateTime.utc(t.year, t.month, t.day);

class OverseasSeries {
  const OverseasSeries({
    required this.points,
    required this.bars,
    required this.hours,
    required this.exchange,
    required this.currency,
    required this.reference,
    required this.regularClose,
    required this.missingDays,
    this.capturedAt,
    this.regularQuote,
  });

  final List<OverseasPoint> points;
  final List<CandleData> bars;
  final Map<OverseasSession, List<TradingHours>> hours;
  final String exchange;
  final String currency;
  final double? reference;
  final double? regularClose;
  final Set<DateTime> missingDays;
  // UTC capture time is present only on fallback. Chart timestamps themselves
  // continue to use the exchange's wall clock, including in playback.
  final DateTime? capturedAt;
  final OverseasQuote? regularQuote;

  // A weekly or monthly view may skip a group with a missing day. Always
  // recover the daily record for the date actually visible on the chart.
  OverseasQuote? quoteFor(DateTime time) {
    final date = _dayOf(time);
    if (bars.isEmpty) {
      return regularQuote?.date == date ? regularQuote : null;
    }
    final index = bars.lastIndexWhere((bar) => bar.time == date);
    if (index < 0) return null;
    final bar = bars[index];
    final prior = index > 0 ? bars[index - 1] : null;
    final gap = prior != null &&
        missingDays.any((day) => day.isAfter(prior.time) && day.isBefore(date));
    return (
      date: date,
      price: bar.close,
      previous: gap ? null : prior?.close,
      high: bar.high,
      low: bar.low,
      open: bar.open,
      volume: currency == '点' ? null : bar.volume,
      firstBarOpen: false
    );
  }

  // Native weekly and monthly responses sometimes append a second record
  // for the last trading day. Aggregate the unique daily OHLC records once.
  List<CandleData> aggregate({required bool monthly}) {
    final groups = <DateTime, List<CandleData>>{};
    DateTime bucket(DateTime date) => monthly
        ? DateTime.utc(date.year, date.month)
        : date.subtract(Duration(days: date.weekday - DateTime.monday));
    final incomplete = missingDays.map(bucket).toSet();
    for (final bar in bars) {
      final key = bucket(bar.time);
      if (incomplete.contains(key)) continue;
      groups.putIfAbsent(key, () => []).add(bar);
    }
    return [
      for (final group in groups.values)
        CandleData(
          time: group.last.time,
          open: group.first.open,
          close: group.last.close,
          high: group.map((b) => b.high).reduce(max),
          low: group.map((b) => b.low).reduce(min),
          volume: group.any((b) => b.volume == null)
              ? null
              : group.fold<double>(0, (sum, b) => sum + b.volume!),
        ),
    ];
  }
}

Future<OverseasSeries> fetchOverseas(String symbol, OverseasFeed feed,
    {http.Client? client, AssetBundle? snapshots}) async {
  final (range, interval) = switch (feed) {
    OverseasFeed.minute => ('1d', '1m'),
    OverseasFeed.fiveDays => ('5d', '5m'),
    OverseasFeed.daily => ('10y', '1d'),
  };
  final uri =
      Uri.https('query1.finance.yahoo.com', '/v8/finance/chart/$symbol', {
    'range': range,
    'interval': interval,
    if (hasExtendedHours(symbol) && feed == OverseasFeed.minute)
      'includePrePost': 'true',
  });
  final source = client ?? http.Client();
  try {
    final result = await source.get(uri, headers: {
      if (!kIsWeb) 'User-Agent': 'StockChartFlutterExample/1.0'
    }).timeout(const Duration(seconds: 12));
    if (result.statusCode != 200) {
      throw http.ClientException('HTTP ${result.statusCode}', uri);
    }
    final json = jsonDecode(utf8.decode(result.bodyBytes));
    final chart = json['chart'];
    if (chart is! Map ||
        chart['error'] != null ||
        chart['result'] is! List ||
        (chart['result'] as List).isEmpty) {
      throw const FormatException('Chart unavailable');
    }
    return parseOverseas(chart['result'][0] as Map, symbol, feed);
  } catch (error, trace) {
    if (snapshots == null) rethrow;
    try {
      final code = symbol.replaceFirst('^', '');
      final path = 'assets/overseas/$code-$interval.json';
      final saved = jsonDecode(await snapshots.loadString(path));
      final captured = DateTime.parse(saved['capturedAt'] as String);
      final result = saved['result'] as Map;
      final meta = result['meta'] as Map;
      if (!captured.isUtc ||
          saved['source'] != uri.toString() ||
          meta['range'] != range ||
          meta['dataGranularity'] != interval) {
        throw const FormatException('Unexpected snapshot');
      }
      return parseOverseas(result, symbol, feed, capturedAt: captured);
    } catch (_) {
      // No optional asset (or a corrupt/mismatched one). Keep the original
      // network error so a normal installation has exactly its usual retry.
      Error.throwWithStackTrace(error, trace);
    }
  } finally {
    if (client == null) source.close();
  }
}

double? _price(Object? value) =>
    value is num && value.isFinite && value > 0 ? value.toDouble() : null;

// DateTime.utc stores the exchange's wall-clock fields independently of the
// phone timezone. The chart and labels must never call toLocal() on them.
OverseasSeries parseOverseas(Map data, String symbol, OverseasFeed feed,
    {DateTime? capturedAt}) {
  final meta = data['meta'] as Map;
  if (meta['symbol'] != symbol || meta['gmtoffset'] is! int) {
    throw const FormatException('Missing exchange clock or wrong ticker');
  }
  final offset = meta['gmtoffset'] as int;
  DateTime wall(int timestamp, [int? delta]) =>
      DateTime.fromMillisecondsSinceEpoch(
          (timestamp + (delta ?? offset)) * 1000,
          isUtc: true);
  final hours = <OverseasSession, List<TradingHours>>{};
  final offsets = <({int start, int end, int seconds})>[];
  final periods = meta['tradingPeriods'];
  final current = meta['currentTradingPeriod'];
  for (final session in const [
    OverseasSession.pre,
    OverseasSession.regular,
    OverseasSession.post
  ]) {
    final windows = <TradingHours>[];
    void add(Object? item) {
      if (item is List) {
        for (final element in item) {
          add(element);
        }
      } else if (item is Map && item['start'] is int && item['end'] is int) {
        final start = wall(item['start'], item['gmtoffset'] as int?);
        final end = wall(item['end'], item['gmtoffset'] as int?);
        if (start.isBefore(end)) {
          windows.add((start: start, end: end));
          if (item['gmtoffset'] is int && item['gmtoffset'] != offset) {
            offsets.add((
              start: item['start'],
              end: item['end'],
              seconds: item['gmtoffset']
            ));
          }
        }
      }
    }

    if (periods is Map) {
      add(periods[session.name]);
    } else if (session == OverseasSession.regular) {
      add(periods);
    }
    if (current is Map) {
      final latest = current[session.name];
      if (windows.isEmpty) {
        add(latest);
      } else if (latest is Map && latest['start'] is int) {
        final day = _dayOf(wall(latest['start'], latest['gmtoffset'] as int?));
        if (!windows.any((w) => _dayOf(w.start) == day)) add(latest);
      }
    }
    if (windows.isNotEmpty) hours[session] = windows;
  }
  final stamps = data['timestamp'] as List? ?? const [];
  final quotes = data['indicators']['quote'][0] as Map;
  final points = <OverseasPoint>[];
  final bars = <DateTime, CandleData>{};
  final missingDays = <DateTime>{};
  final openingPrices = <DateTime, double>{};
  final regularByDay = <DateTime, TradingHours>{};
  for (final w in hours[OverseasSession.regular] ?? const <TradingHours>[]) {
    final day = _dayOf(w.start);
    final prior = regularByDay[day];
    regularByDay[day] = prior == null
        ? w
        : (
            start: w.start.isBefore(prior.start) ? w.start : prior.start,
            end: w.end.isAfter(prior.end) ? w.end : prior.end,
          );
  }
  for (var i = 0; i < stamps.length; i++) {
    final stamp = stamps[i];
    if (stamp is! int) continue;
    final time = wall(
        stamp,
        offsets
            .where((o) => stamp >= o.start && stamp <= o.end)
            .firstOrNull
            ?.seconds);
    Object? field(String key) => (quotes[key] as List?)?.elementAtOrNull(i);
    final close = _price(field('close'));
    final raw = field('volume');
    final volume =
        raw is num && raw.isFinite && raw >= 0 ? raw.toDouble() : null;
    if (feed == OverseasFeed.daily) {
      final open = _price(field('open'));
      final high = _price(field('high'));
      final low = _price(field('low'));
      final date = DateTime.utc(time.year, time.month, time.day);
      if (open == null ||
          high == null ||
          low == null ||
          close == null ||
          min(open, close) < low ||
          max(open, close) > high) {
        missingDays.add(date);
        continue;
      }
      bars[date] = CandleData(
          time: date,
          open: open,
          high: high,
          low: low,
          close: close,
          volume: volume);
    } else {
      if (close == null) continue;
      final day = _dayOf(time);
      var session = OverseasSession.regular;
      if (hasExtendedHours(symbol) && feed == OverseasFeed.minute) {
        // Around a holiday, currentTradingPeriod may refer to the next
        // exchange day. Only use the calendar if this day has no window.
        var regular = regularByDay[day];
        if (regular == null) {
          final end = exchangeCloseMinute('us', day);
          if (end == null) throw const FormatException('Missing session');
          regular = (
            start: day.add(const Duration(hours: 9, minutes: 30)),
            end: day.add(Duration(minutes: end))
          );
          regularByDay[day] = regular;
          (hours[OverseasSession.regular] ??= []).add(regular);
        }
        // The closing auction prints at the exact regular-session boundary.
        session = time.isBefore(regular.start)
            ? OverseasSession.pre
            : time.isAfter(regular.end) ||
                    (time == regular.end && (volume ?? 0) == 0)
                ? OverseasSession.post
                : OverseasSession.regular;
      }
      // A late first print cannot recover the missing opening interval.
      if (session == OverseasSession.regular &&
          regularByDay[day]?.start == time) {
        final open = _price(field('open'));
        if (open != null) openingPrices[day] = open;
      }
      if (points.isNotEmpty && time.isBefore(points.last.time)) {
        throw const FormatException('Minute sequence is out of order');
      }
      points.add((time: time, price: close, volume: volume, session: session));
    }
  }
  final ordered = bars.values.toList()
    ..sort((a, b) => a.time.compareTo(b.time));
  OverseasQuote? quote;
  if (points.isNotEmpty) {
    final day = _dayOf(points.last.time);
    final timestamp = meta['regularMarketTime'];
    final sameDay = timestamp is int &&
        timestamp > 0 &&
        timestamp < 10000000000 &&
        _dayOf(wall(timestamp)) == day;
    final last = points.reversed
        .where((p) =>
            p.session == OverseasSession.regular && _dayOf(p.time) == day)
        .firstOrNull;
    final latest = sameDay
        ? _price(meta['regularMarketPrice']) ?? last?.price
        : last?.price;
    if (latest != null) {
      // chartPreviousClose is the baseline BEFORE the chart starts. On a
      // five-day feed it is not yesterday's close for the latest day.
      final previous = sameDay || timestamp == null
          ? _price(meta['previousClose']) ??
              (feed == OverseasFeed.minute
                  ? _price(meta['chartPreviousClose'])
                  : null)
          : null;
      final high = sameDay ? _price(meta['regularMarketDayHigh']) : null;
      final low = sameDay ? _price(meta['regularMarketDayLow']) : null;
      final open = sameDay ? _price(meta['regularMarketOpen']) : null;
      quote = (
        date: day,
        price: latest,
        previous: previous,
        high: high != null && high >= latest ? high : null,
        low: low != null && low <= latest ? low : null,
        open: open ?? openingPrices[day],
        firstBarOpen: open == null && openingPrices.containsKey(day),
        volume: sameDay && symbol != '^N225'
            ? _price(meta['regularMarketVolume'])
            : null
      );
    }
  }
  return OverseasSeries(
    regularQuote: quote,
    capturedAt: capturedAt,
    points: points,
    bars: ordered,
    missingDays: missingDays..removeAll(bars.keys),
    hours: hours,
    exchange: switch (meta['exchangeTimezoneName']) {
      'Asia/Tokyo' => '东京时间',
      'Asia/Seoul' => '首尔时间',
      'America/New_York' => '美东时间',
      _ => '交易所时间',
    },
    currency: symbol == '^N225' ? '点' : meta['currency']?.toString() ?? '',
    reference:
        _price(meta['chartPreviousClose']) ?? _price(meta['previousClose']),
    regularClose: _price(meta['regularMarketPrice']),
  );
}
