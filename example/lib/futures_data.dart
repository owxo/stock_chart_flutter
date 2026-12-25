import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:stock_chart_flutter/stock_chart_flutter.dart';

import 'futures_instrument.dart';

class MarketFeed {
  MarketFeed(this.instrument);
  final Instrument instrument;
  final _client = http.Client();

  void close() => _client.close();

  Future<String> _get(Uri uri) async {
    final response =
        await _client.get(uri).timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw Exception('HTTP ${response.statusCode}');
    }
    return utf8.decode(response.bodyBytes);
  }

  Future<FuturesQuote> snapshot() async {
    if (!instrument.domestic) throw UnsupportedError('No futures snapshot');
    final url = Uri.https('futsseapi.eastmoney.com',
        '/static/${instrument.market}_${instrument.symbol}');
    return FuturesQuote.parse(await _get(url), instrument);
  }

  Uri _uri(int minutes) {
    final daily = minutes == 0;
    final symbol = instrument.symbol;
    if (instrument.forex) {
      final method = daily ? 'getDayKLine' : 'getMinKline';
      return Uri.https('vip.stock.finance.sina.com.cn',
          '/forex/api/jsonp.php/var _k=/NewForexService.$method', {
        'symbol': 'fx_s${symbol.toLowerCase()}',
        'scale': daily ? '1' : '$minutes',
        'datalen': daily
            ? '350'
            : minutes == 1
                ? '1440'
                : '500'
      });
    }
    final method = instrument.cfd
        ? 'GlobalFuturesService.getGlobalFutures${daily ? "DailyKLine" : "MinLine"}'
        : 'InnerFuturesNewService.${daily ? "getDailyKLine" : "getFewMinLine"}';
    return Uri.https(
        'stock2.finance.sina.com.cn',
        '/futures/api/jsonp.php/var _k=/$method',
        {'symbol': symbol.toUpperCase(), if (!daily) 'type': '$minutes'});
  }

  Future<BarSeries> history(int minutes) async {
    if (!const [0, 1, 5, 15, 30, 60].contains(minutes) ||
        (instrument.cfd && minutes != 0)) {
      throw ArgumentError.value(minutes);
    }
    return parseSeries(await _get(_uri(minutes)), instrument, minutes);
  }

  Future<List<MinutePrice>> intraday() async {
    if (instrument.cfd) return parseCfdMinutes(await _get(_uri(1)), instrument);
    if (instrument.domestic) {
      final url = Uri.https(
          'stock2.finance.sina.com.cn',
          '/futures/api/jsonp.php/var _k=/InnerFuturesNewService.getMinLine',
          {'symbol': instrument.symbol.toUpperCase()});
      return parseFuturesMinutes(await _get(url), instrument);
    }
    final series = await history(1);
    return lastSession(series.bars, instrument);
  }
}

double? _number(Object? raw) {
  final n = double.tryParse(raw.toString());
  return n != null && n.isFinite ? n : null;
}

int? _integer(Object? raw) {
  final n = _number(raw);
  return n != null && n.truncateToDouble() == n ? n.toInt() : null;
}

class FuturesQuote {
  FuturesQuote._(this.time, this._data, this.instrument);
  final DateTime time;
  final Instrument instrument;
  final Map<String, dynamic> _data;

  double? field(String key) => _number(_data[key]);
  int? count(String key) => _integer(_data[key]);
  double get last => field('p')!;
  double get previousSettlement => field('zjsj')!;

  factory FuturesQuote.parse(String body, Instrument instrument) {
    final data = jsonDecode(body)['qt'];
    if (!instrument.domestic ||
        data is! Map<String, dynamic> ||
        data['uid'] != '${instrument.exchange}|${instrument.symbol}' ||
        data['dm'] != instrument.symbol ||
        data['sc'] != instrument.market) {
      throw const FormatException('Wrong futures contract');
    }
    final timestamp = _integer(data['utime']);
    if (timestamp == null ||
        timestamp < 1000000000 ||
        timestamp >= 10000000000 ||
        (_number(data['p']) ?? 0) <= 0 ||
        (_number(data['zjsj']) ?? 0) <= 0) {
      throw const FormatException('Missing settlement, price or timestamp');
    }
    // Use UTC containers to avoid applying the device's zone to Beijing time.
    final stamp =
        DateTime.fromMillisecondsSinceEpoch(timestamp * 1000, isUtc: true)
            .add(const Duration(hours: 8));
    return FuturesQuote._(stamp, data, instrument);
  }

  // Orders in this array run from ask 5 through ask 1, then bid 1 through bid 5.
  // Suppress padded levels and require the first level to match the direct fields.
  (double, int)? depth(bool bid, int level) {
    final first = field(bid ? 'mrj' : 'mcj');
    final count1 = count(bid ? 'mrl' : 'mcl');
    if (first == null || first <= 0 || count1 == null || count1 <= 0) {
      return null;
    }
    if (level == 1) return (first, count1);
    final prices = _data['mmpjg'], sizes = _data['mmpl'];
    if (level < 1 ||
        level > 5 ||
        prices is! List ||
        sizes is! List ||
        prices.length != 10 ||
        sizes.length != 10) {
      return null;
    }
    final top = bid ? 5 : 4;
    if (_number(prices[top]) != first || _integer(sizes[top]) != count1) {
      return null;
    }
    final index = bid ? 4 + level : 5 - level;
    final p = _number(prices[index]), s = _integer(sizes[index]);
    if (p == null ||
        s == null ||
        s <= 0 ||
        p <= 0 ||
        (bid ? p >= first : p <= first)) {
      return null;
    }
    return (p, s);
  }
}

dynamic _payload(String body) {
  // Never evaluate script. Only decode the JSON value of this exact wrapper.
  const prefix = 'var _k=(';
  final start = body.indexOf(prefix);
  final end = body.lastIndexOf(');');
  if (start < 0 || end <= start + prefix.length) {
    throw const FormatException('Invalid quote wrapper');
  }
  return jsonDecode(body.substring(start + prefix.length, end));
}

String stamp(DateTime time, int length) =>
    time.toIso8601String().substring(0, length).replaceFirst('T', ' ');

DateTime _date(Object? raw, bool daily) {
  if (raw is! String) throw const FormatException('Missing date');
  final result = DateTime.tryParse(daily ? '${raw}T00:00:00Z' : '${raw}Z');
  if (result == null ||
      stamp(result, daily ? 10 : 19) != raw ||
      result.second != 0) {
    throw const FormatException('Invalid date');
  }
  return result;
}

class MarketBar extends CandleData {
  const MarketBar(
      {required super.time,
      required super.open,
      required super.high,
      required super.low,
      required super.close,
      super.volume,
      this.interest});
  final int? interest;
}

class BarSeries {
  BarSeries(this.bars, {this.rejected = const [], this.resets = const {}});
  final List<MarketBar> bars;
  final List<DateTime> rejected;
  int get skipped => rejected.length;
  final Set<int> resets;

  // Aggregate only the supplied trading dates. Omit a whole week/month if a
  // rejected daily quote falls inside it rather than inventing an OHLC range.
  BarSeries aggregate({required bool monthly}) {
    DateTime group(DateTime d) => monthly
        ? DateTime.utc(d.year, d.month)
        : d.subtract(Duration(days: d.weekday - 1));
    final rejectedGroups = rejected.map(group).toSet();
    final result = <MarketBar>[];
    final breaks = <int>{};
    for (var i = 0; i < bars.length;) {
      var end = i + 1;
      while (
          end < bars.length && group(bars[end].time) == group(bars[i].time)) {
        end++;
      }
      final rows = bars.getRange(i, end);
      final missing = rejectedGroups.contains(group(bars[i].time));
      if (missing || resets.contains(i)) breaks.add(result.length);
      if (!missing) {
        result.add(MarketBar(
            time: bars[end - 1].time,
            open: bars[i].open,
            high: rows.map((e) => e.high).reduce(math.max),
            low: rows.map((e) => e.low).reduce(math.min),
            close: bars[end - 1].close,
            volume: rows.every((e) => e.volume != null)
                ? rows.fold<double>(0, (sum, e) => sum + e.volume!)
                : null));
      }
      i = end;
    }
    if (result.isEmpty) throw const FormatException('No valid periods');
    return BarSeries(result, rejected: rejected, resets: breaks);
  }
}

BarSeries parseSeries(String body, Instrument instrument, int minutes) {
  final raw = _payload(body);
  final daily = minutes == 0;
  final List<dynamic> rows;
  if (instrument.forex && daily && raw is String) {
    // FX history is pipe-delimited date, open, LOW, HIGH, close.
    rows = raw.split('|').where((s) => s.isNotEmpty).toList();
  } else if (raw is List) {
    rows = raw;
  } else {
    throw const FormatException('Invalid history');
  }
  final bars = <MarketBar>[];
  final breaks = <int>{};
  final rejected = <DateTime>[];
  DateTime? previous;
  // Some providers return multiple decades even when a limit was requested.
  for (final row
      in rows.skip(math.max(0, rows.length - (minutes == 1 ? 1440 : 1024)))) {
    final List<dynamic> fields;
    if (instrument.forex && daily && row is String) {
      final f = row.split(',');
      if (f.length < 5) throw const FormatException('Incomplete FX row');
      fields = [f[0], f[1], f[3], f[2], f[4]];
    } else if (row is Map) {
      final keys = instrument.cfd
          ? ['date', 'open', 'high', 'low', 'close']
          : ['d', 'o', 'h', 'l', 'c'];
      fields = [for (final k in keys) row[k]];
    } else {
      throw const FormatException('Invalid row');
    }
    final time = _date(fields[0], daily);
    if (previous != null && !time.isAfter(previous)) {
      throw const FormatException('Out-of-order data');
    }
    previous = time;
    if (!daily && instrument.domestic) {
      final slot = instrument.slot(time);
      if (minutes <= 15 && slot % minutes != 0) {
        throw const FormatException('Invalid minute interval');
      }
    }
    final open = _number(fields[1]),
        high = _number(fields[2]),
        low = _number(fields[3]),
        close = _number(fields[4]);
    final volume = instrument.domestic ? _integer(row['v']) : null;
    if (open == null ||
        high == null ||
        low == null ||
        close == null ||
        low <= 0 ||
        open < low ||
        open > high ||
        close < low ||
        close > high ||
        (instrument.domestic && (volume == null || volume < 0))) {
      // Some CFD daily histories mix a settlement outside the intraday range
      // with OHLC. Reject that row and restart indicators, never clamp prices.
      if (!instrument.cfd) throw const FormatException('Invalid OHLC bar');
      rejected.add(time);
      breaks.add(bars.length);
      continue;
    }
    bars.add(MarketBar(
        time: time,
        open: open,
        high: high,
        low: low,
        close: close,
        volume: volume?.toDouble(),
        interest: instrument.domestic ? _integer(row['p']) : null));
  }
  if (bars.isEmpty) throw const FormatException('No bars');
  return BarSeries(bars, rejected: rejected, resets: breaks);
}

class MinutePrice {
  const MinutePrice(this.time, this.price, this.slot,
      {this.volume, this.interest, this.average, this.previousClose});
  final DateTime time;
  final double price;
  final int slot;
  final int? volume, interest;
  final double? average, previousClose;
}

// This feed contains one trading date plus exchange clock labels. For a
// night session the trading date may be the following Monday. Do not infer
// a calendar timestamp (or a trade direction) from these rows.
List<MinutePrice> parseFuturesMinutes(String body, Instrument instrument) {
  final rows = _payload(body);
  if (!instrument.domestic ||
      rows is! List ||
      rows.isEmpty ||
      rows.first is! List ||
      rows.first.length != 7) {
    throw const FormatException('Missing domestic minute data');
  }
  final date = rows.first[6];
  final previous = _number(rows.first[5]);
  final result = <MinutePrice>[];
  for (final row in rows) {
    if (row is! List || row.length != (result.isEmpty ? 7 : 5)) {
      throw const FormatException('Invalid minute row');
    }
    final time = _date('$date ${row[0]}:00', false);
    final slot = instrument.slot(time, quote: true);
    final price = _number(row[1]), average = _number(row[2]);
    final volume = _integer(row[3]), interest = _integer(row[4]);
    if (price == null ||
        price <= 0 ||
        volume == null ||
        volume < 0 ||
        (result.isNotEmpty && slot <= result.last.slot)) {
      throw const FormatException('Invalid futures quote');
    }
    result.add(MinutePrice(time, price, slot,
        volume: volume,
        interest: interest,
        previousClose: previous != null && previous > 0 ? previous : null,
        average: average != null && average > 0 ? average : null));
  }
  return result;
}

List<MinutePrice> lastSession(List<MarketBar> bars, Instrument instrument) {
  final end = bars.last.time;
  final open = DateTime.utc(end.year, end.month, end.day)
      .add(Duration(minutes: instrument.forexStart));
  final origin =
      end.isBefore(open) ? open.subtract(const Duration(days: 1)) : open;
  if (end.difference(origin).inMinutes > instrument.forexSpan) {
    throw const FormatException('Unexpected FX minute');
  }
  return [
    for (final b in bars)
      if (!b.time.isBefore(origin))
        MinutePrice(b.time, b.close, b.time.difference(origin).inMinutes)
  ];
}

List<MinutePrice> parseCfdMinutes(String body, Instrument instrument) {
  final rows = _payload(body)['minLine_1d'];
  if (!instrument.cfd || rows is! List || rows.isEmpty) {
    throw const FormatException('No CFD quotes');
  }
  final result = <MinutePrice>[];
  for (final row in rows) {
    final first = result.isEmpty;
    if (row is! List || row.length != (first ? 10 : 6)) {
      throw const FormatException('Invalid CFD row');
    }
    final time = _date(row.last, false);
    final price = _number(row[first ? 5 : 1]);
    if (price == null ||
        price <= 0 ||
        row[first ? 4 : 0] != stamp(time, 16).substring(11) ||
        (!first && !time.isAfter(result.last.time))) {
      throw const FormatException('Invalid CFD minute');
    }
    result.add(MinutePrice(
        time, price, first ? 0 : time.difference(result.first.time).inMinutes));
  }
  return result;
}
