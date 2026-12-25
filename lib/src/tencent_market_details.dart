part of 'tencent_quote_data_source.dart';

class TencentOrderBook {
  const TencentOrderBook({
    required this.buys,
    required this.sells,
    this.quoteTime,
    this.previousClose,
    this.closingTotals,
  });

  final List<TencentOrderLevel> buys;
  final List<TencentOrderLevel> sells;
  final DateTime? quoteTime;
  final double? previousClose;
  final ({double price, int lots, int yuan})? closingTotals;

  int? matchedClosingAmount(TencentSnapshot quote) {
    final totals = closingTotals;
    final stamp = quoteTime;
    if (totals == null ||
        stamp == null ||
        stamp.hour < 15 ||
        stamp.year != quote.time.year ||
        stamp.month != quote.time.month ||
        stamp.day != quote.time.day ||
        totals.price != quote.last ||
        totals.lots != quote.volume) {
      return null;
    }
    return totals.yuan;
  }
}

class TencentOrderLevel {
  const TencentOrderLevel({
    required this.level,
    required this.price,
    required this.volume,
    this.priceDecimals = 2,
  });

  final int level;
  final double price;
  // Mainland quotes use lots and international stock feeds use shares.
  final double volume;
  final int priceDecimals;

  String get priceText => price.toStringAsFixed(priceDecimals);
}

enum TencentTradeSide { buy, sell, neutral, unknown }

class TencentTrade {
  const TencentTrade({
    required this.sequence,
    required this.time,
    required this.price,
    required this.volume,
    required this.side,
    required String providerFields,
    this.priceDecimals = 2,
    this.isBelowOneLot = false,
  }) : _providerFields = providerFields;

  final int sequence;
  final String time;

  /// Raw provider value. A zero on a positive-volume US print means that
  /// the execution price cannot be read at the reported precision.
  final double price;
  final double volume;

  /// The lot counter reads zero despite positive turnover. Keep the raw
  /// counter for comparisons and do not estimate a share count from money.
  final bool isBelowOneLot;
  final TencentTradeSide side;
  final int priceDecimals;
  final String _providerFields;

  bool get hasPrice => price > 0;
  String get priceText => hasPrice ? price.toStringAsFixed(priceDecimals) : '—';
}

class TencentTradeBatch {
  const TencentTradeBatch({
    this.date,
    this.trades = const [],
    this.nextSequence,
  });

  final DateTime? date;
  final List<TencentTrade> trades;

  /// Inclusive sequence bound to pass as throughSequence for the next page.
  final int? nextSequence;

  /// Compare the newest prints, independently of older page corrections.
  bool hasNewTradesSince(TencentTradeBatch? previous) {
    if (trades.isEmpty) return false;
    if (previous == null || previous.trades.isEmpty) return true;
    if (date != previous.date) {
      return date != null &&
          (previous.date == null || date!.isAfter(previous.date!));
    }
    final next = trades.first;
    final last = previous.trades.first;
    final byTime = next.time.compareTo(last.time);
    if (byTime != 0) return byTime > 0;
    if (next.sequence <= last.sequence) return false;
    if (next._providerFields != last._providerFields) return true;

    // A replica may renumber the entire tape. Identical executions within
    // one second are new only if their leading run demonstrably grew.
    // Fetching a longer page alone does not prove growth.
    for (var i = 1; i < trades.length; i++) {
      if (trades[i]._providerFields != next._providerFields) return false;
      if (i == previous.trades.length) return previous.nextSequence == null;
      if (previous.trades[i]._providerFields != last._providerFields) {
        return true;
      }
    }
    return false;
  }

  /// Replicas can disagree on sequence numbers or individual prints even
  /// when the times overlap. Widen once, keeping [appendOlder] strict.
  int? widerOverlapCursor(TencentTradeBatch page) {
    final cursor = nextSequence;
    if (cursor == null ||
        date == null ||
        page.date != date ||
        trades.length <= _minTradeMatches ||
        page.trades.isEmpty ||
        (page.nextSequence != null && page.nextSequence! >= cursor) ||
        page.trades.last.time.compareTo(trades.last.time) > 0 ||
        cursor + _tradeOverlap >= trades.first.sequence) {
      return null;
    }
    return _findTradeOverlap(trades, page.trades) == null
        ? cursor + _tradeOverlap
        : null;
  }

  TencentTradeBatch appendOlder(TencentTradeBatch page) {
    final cursor = nextSequence;
    if (cursor == null) return this;
    final nextCursor = page.nextSequence;
    if (date == null ||
        page.date != date ||
        trades.isEmpty ||
        page.trades.isEmpty ||
        (nextCursor != null && nextCursor >= cursor) ||
        page.trades.last.time.compareTo(trades.last.time) > 0) {
      throw const FormatException('Trade history did not advance');
    }

    // A truncated preview may be too short to splice. Only replace it as a
    // whole when the response repeats every ID and field and adds history.
    if (trades.length <= _minTradeMatches &&
        page.trades.length > trades.length &&
        _isExactPrefixOf(page)) {
      return page;
    }

    final overlap = _findTradeOverlap(trades, page.trades);
    if (overlap == null) {
      throw const FormatException('Trade history pages do not overlap');
    }
    return TencentTradeBatch(
      date: date,
      trades: [
        ...trades.take(overlap.current),
        ...page.trades.skip(overlap.older),
      ],
      nextSequence: nextCursor,
    );
  }

  bool _isExactPrefixOf(TencentTradeBatch page) {
    for (var i = 0; i < trades.length; i++) {
      if (trades[i].sequence != page.trades[i].sequence ||
          trades[i]._providerFields != page.trades[i]._providerFields) {
        return false;
      }
    }
    return true;
  }
}

const _tradeOverlap = 20;
const _minTradeMatches = 5;

extension TencentMarketDetails on TencentQuoteDataSource {
  Future<TencentTradeBatch> fetchTrades(
    String symbol, {
    int limit = 20,
    int? throughSequence,
  }) =>
      _readTrades(symbol, limit: limit, throughSequence: throughSequence);

  Future<TencentTradeBatch> _readTrades(
    String symbol, {
    required int limit,
    int? throughSequence,
    bool strict = false,
  }) async {
    if (limit < 1 || limit > 100) {
      throw RangeError.range(limit, 1, 100, 'limit');
    }
    if (throughSequence != null && throughSequence < 0) {
      throw RangeError.value(throughSequence, 'throughSequence');
    }
    final market = TencentMarket.of(symbol);
    if (!market.hasTrades || isTencentUsIndex(symbol)) {
      return const TencentTradeBatch();
    }
    if (market == TencentMarket.us) {
      final listing = await _listing(symbol);
      if (listing == null) return const TencentTradeBatch();
      symbol = listing;
    }
    final uri = Uri.https(
      'web.ifzq.gtimg.cn',
      '/appstock/app/dealinfo/getMingxiV2',
      {
        'code': symbol,
        'limit': limit.toString(),
        'direction': '1',
        if (throughSequence != null) 'id': throughSequence.toString(),
      },
    );
    final response = await _getJson(uri, deadline: historyTimeout);
    final data = response['data'];
    if (data is! Map) return const TencentTradeBatch();

    final date = _parseMarketTimestamp(data['date']);
    final entries = data['data'];
    if (entries is! List) return TencentTradeBatch(date: date);

    final trades = <TencentTrade>[];
    final priceDecimals = tencentPriceDecimals(symbol);
    for (final entry in entries) {
      final trade =
          entry is String ? _parseTrade(entry, priceDecimals, market) : null;
      if (trade == null && strict) throw const FormatException('腾讯分笔字段有误');
      if (trade == null) continue;
      if (throughSequence != null && trade.sequence > throughSequence) {
        throw const FormatException('Trade history returned a newer page');
      }
      if (trades.isNotEmpty &&
          (trade.sequence >= trades.last.sequence ||
              trade.time.compareTo(trades.last.time) > 0)) {
        throw const FormatException('Trade history is not in descending order');
      }
      trades.add(trade);
    }

    int? nextSequence;
    if (date != null && trades.isNotEmpty && trades.last.sequence > 0) {
      // The provider includes the requested ID. When only five prints are
      // available, excluding the newest would leave just four to verify.
      nextSequence = trades.length <= _minTradeMatches
          ? trades.first.sequence
          : (trades.last.sequence + _tradeOverlap)
              .clamp(0, trades.first.sequence - 1);
    }
    return TencentTradeBatch(
      date: date,
      trades: trades,
      nextSequence: nextSequence,
    );
  }
}

({int current, int older})? _findTradeOverlap(
  List<TencentTrade> current,
  List<TencentTrade> older,
) {
  // At a US close a single second may span several pages. A complete
  // matching suffix (including IDs) is sufficient even within that second.
  final offset =
      current.lastIndexWhere((row) => row.sequence == older.first.sequence);
  final repeated = current.length - offset;
  if (offset >= 0 && repeated >= _minTradeMatches && repeated < older.length) {
    var match = true;
    for (var i = 0; i < repeated; i++) {
      final a = current[offset + i];
      final b = older[i];
      if (a.sequence != b.sequence || a._providerFields != b._providerFields) {
        match = false;
        break;
      }
    }
    if (match) return (current: offset, older: 0);
  }

  // The provider may switch replicas between requests. Compare the reported
  // fields at a whole-second boundary when IDs differ.
  final olderSeconds = <String, int>{};
  for (var i = 0; i < older.length; i++) {
    olderSeconds.putIfAbsent(older[i].time, () => i);
  }

  final start = (current.length - _tradeOverlap * 2).clamp(0, current.length);
  for (var i = start; i < current.length; i++) {
    if (i > 0 && current[i - 1].time == current[i].time) continue;
    final j = olderSeconds[current[i].time];
    if (j == null) continue;

    var matches = 0;
    while (i + matches < current.length &&
        j + matches < older.length &&
        current[i + matches]._providerFields ==
            older[j + matches]._providerFields) {
      matches++;
      if (matches < _minTradeMatches) continue;
      final currentEnd = i + matches;
      final olderEnd = j + matches;
      final lastSecond = current[currentEnd - 1].time;
      // The current page can end exactly on the fifth match. We replace that
      // entire block with the older page, which must continue into a new second.
      if ((currentEnd == current.length ||
              current[currentEnd].time != lastSecond) &&
          olderEnd < older.length &&
          older[olderEnd].time != lastSecond) {
        return (current: i, older: j);
      }
    }
  }
  return null;
}

TencentOrderBook? _parseOrderBook(Object? fields, int priceDecimals,
    {bool omitZeroVolume = false, bool includeDepth = true}) {
  if (fields is! List || fields.length < 5) return null;

  Object? at(int index) => index < fields.length ? fields[index] : null;

  List<TencentOrderLevel> parseLevels(int firstPriceIndex) {
    final levels = <TencentOrderLevel>[];
    for (var level = 1; level <= 5; level++) {
      final index = firstPriceIndex + (level - 1) * 2;
      final rawPrice = at(index);
      final price = _parsePositive(rawPrice);
      final volume = _toDouble(at(index + 1));
      if (price == null ||
          volume == null ||
          !volume.isFinite ||
          volume < 0 ||
          (omitZeroVolume && volume == 0)) {
        continue;
      }
      levels.add(TencentOrderLevel(
        level: level,
        price: price,
        volume: volume,
        priceDecimals: _priceDecimals(rawPrice, priceDecimals),
      ));
    }
    return levels;
  }

  // Mainland qt[35] reports the matching quote price, regular-session
  // volume (lots) and turnover (whole yuan). qt[37] is rounded to 10,000.
  ({double price, int lots, int yuan})? totals;
  final parts = at(35)?.toString().split('/');
  if (parts != null && parts.length == 3) {
    final price = _parsePositive(parts[0]);
    final lots = int.tryParse(parts[1]);
    final yuan = int.tryParse(parts[2]);
    if (price != null && lots != null && lots > 0 && yuan != null && yuan > 0) {
      totals = (price: price, lots: lots, yuan: yuan);
    }
  }
  return TencentOrderBook(
    buys: includeDepth ? parseLevels(9) : const [],
    sells: includeDepth ? parseLevels(19) : const [],
    quoteTime: _parseMarketTimestamp(at(30)),
    previousClose: _parsePositive(at(4)),
    closingTotals: totals,
  );
}

final _tradeTimePattern = RegExp(r'^([01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]$');

TencentTrade? _parseTrade(String row, int priceDecimals, TencentMarket market) {
  // Tencent supplies these records newest first. B, S and M are feed values.
  final fields = row.split('/');
  if (fields.length < 7 || !_tradeTimePattern.hasMatch(fields[1])) return null;
  final sequence = int.tryParse(fields[0]);
  final price = _toDouble(fields[2]);
  final volume = _toDouble(fields[4]);
  if (sequence == null ||
      sequence < 0 ||
      price == null ||
      !price.isFinite ||
      (price <= 0 && !_unpricedUsVolume(market, price, volume)) ||
      volume == null ||
      !volume.isFinite ||
      volume < 0) {
    return null;
  }
  return TencentTrade(
    sequence: sequence,
    time: fields[1],
    price: price,
    volume: volume,
    isBelowOneLot: volume == 0 &&
        (market == TencentMarket.mainland || market == TencentMarket.beijing) &&
        _parsePositive(fields[5]) != null,
    providerFields: row.substring(row.indexOf('/') + 1),
    priceDecimals: _priceDecimals(fields[2], priceDecimals),
    side: switch (fields[6]) {
      'B' => TencentTradeSide.buy,
      'S' => TencentTradeSide.sell,
      'M' => TencentTradeSide.neutral,
      _ => TencentTradeSide.unknown,
    },
  );
}

double? _parsePositive(Object? value) {
  final parsed = _toDouble(value);
  return parsed != null && parsed.isFinite && parsed > 0 ? parsed : null;
}

int _priceDecimals(Object? value, int minimum) {
  final text = value.toString();
  final dot = text.indexOf('.');
  if (dot == -1 || text.contains('e') || text.contains('E')) return minimum;
  return (text.length - dot - 1).clamp(minimum, 20);
}

final _marketTimestampPattern = RegExp(r'^\d{8}(?:\d{6})?$');

DateTime? _parseMarketTimestamp(Object? value) {
  var text = value?.toString() ?? '';
  if (RegExp(r'^\d{4}[-/]\d{2}[-/]\d{2} \d{2}:\d{2}:\d{2}$').hasMatch(text)) {
    text = _toYmdDigits(text);
  }
  if (!_marketTimestampPattern.hasMatch(text)) return null;

  int numberAt(int start, int end) => int.parse(text.substring(start, end));

  final year = numberAt(0, 4);
  final month = numberAt(4, 6);
  final day = numberAt(6, 8);
  final hasTime = text.length == 14;
  final hour = hasTime ? numberAt(8, 10) : 0;
  final minute = hasTime ? numberAt(10, 12) : 0;
  final second = hasTime ? numberAt(12, 14) : 0;
  final time = DateTime(year, month, day, hour, minute, second);
  if (time.year != year ||
      time.month != month ||
      time.day != day ||
      time.hour != hour ||
      time.minute != minute ||
      time.second != second) {
    return null;
  }
  return time;
}

// Statistics only: Eastmoney rows must not enter the Tencent tape, get
// fictitious sequence IDs or be combined with another vendor's prints.
typedef DailyPrint = ({
  String time,
  TencentTradeSide side,
  double volume,
  bool isBelowOneLot,
});

class DailyPrintSummary {
  const DailyPrintSummary._(this.rows, this.date, this.volume, this.difference,
      this.excluded, this.auction,
      {this.tencentAmount, this.rangeNotice, this.priceRanges});
  final List<DailyPrint> rows;
  final DateTime date;
  final int volume;
  final int difference;
  final int excluded;
  final int auction;
  final int? tencentAmount;
  final String? rangeNotice;
  final ({String grouped, String snapshot})? priceRanges;
  String? get rangeDetail {
    final ranges = priceRanges;
    return ranges == null
        ? null
        : '分组末价范围 ${ranges.grouped}，收盘快照范围 ${ranges.snapshot}。';
  }

  String get provider => tencentAmount == null ? '东财' : '腾讯';
  String get label =>
      rangeNotice == null && tencentAmount == null ? provider : '$provider分组';
}

// Restrict the comparison to ordinary mainland A-share lots. In particular,
// the STAR quote counter, ETFs, B shares and bonds have other conventions.
final _ordinaryA =
    RegExp(r'^(sh(600|601|603|605)|sz(000|001|002|003|300|301))[0-9]{3}$');

bool canCompareDayPrints(String symbol, TencentSnapshot? quote,
        double? previousClose, DateTime? session) =>
    quote != null &&
    session != null &&
    _ordinaryA.hasMatch(symbol) &&
    quote.code == symbol.substring(2) &&
    !quote.isInactive &&
    quote.time.year == session.year &&
    quote.time.month == session.month &&
    quote.time.day == session.day &&
    quote.time.hour >= 15 &&
    [previousClose, quote.open, quote.high, quote.low, quote.last, quote.volume]
        .every((v) => v != null && v.isFinite && v > 0) &&
    quote.volume == quote.volume!.truncateToDouble();

extension DayPrintQuery on TencentQuoteDataSource {
  /// Single request, initiated by the statistics control after close.
  /// The feed supplies a time but no trading date. Associate it only with
  /// the chart's verified session when identity, prices and volume agree.
  Future<DailyPrintSummary> fetchDayPrints(
    String symbol, {
    required TencentSnapshot quote,
    required double previousClose,
    required DateTime session,
  }) async {
    if (!canCompareDayPrints(symbol, quote, previousClose, session)) {
      throw const FormatException('尚无同日收盘行情');
    }
    final venue = symbol.startsWith('sh') ? 1 : 0;
    final response = await _getJson(
        Uri.https('push2.eastmoney.com', '/api/qt/stock/details/get', {
      'secid': '$venue.${quote.code}',
      'fields1': 'f1,f2,f3,f4,f5',
      'fields2': 'f51,f52,f53,f54,f55',
      'pos': '-1000000',
      'iscca': '1',
      'fltt': '2',
      'invt': '2',
    }));
    final data = response['data'];
    if (response['rc'] != 0 ||
        response['full'] != 1 ||
        data is! Map ||
        data['market'] != venue ||
        data['code'] != quote.code ||
        _parsePositive(data['prePrice']) != previousClose ||
        data['decimal'] != 2 ||
        data['details'] is! List) {
      throw const FormatException('东财代码或前收未核实');
    }
    final source = data['details'] as List;
    final rows = <DailyPrint>[];
    double? open, close, low, high;
    int volume = 0, auction = 0;
    var lastTime = '';
    for (final row in source) {
      final fields = row is String ? row.split(',') : const <String>[];
      if (fields.length != 5 ||
          !_tradeTimePattern.hasMatch(fields[0]) ||
          fields[0].compareTo(lastTime) < 0) {
        throw const FormatException('东财分笔时间异常');
      }
      final time = lastTime = fields[0];
      if (time.compareTo('09:25:00') < 0 || time.compareTo('15:00:03') > 0) {
        continue;
      }
      final price = _parsePositive(fields[1]);
      final size = int.tryParse(fields[2]);
      if (price == null || !price.isFinite || size == null || size < 0) {
        throw const FormatException('东财分笔价量异常');
      }
      final isAuction =
          time.compareTo('09:30:00') < 0 || time.compareTo('15:00:00') >= 0;
      if (isAuction) auction++;
      // f55 mapping corroborated by AKShare's stock_intraday_em.
      // Eastmoney f55 values (2 buy, 1 sell, 4 neutral); opening and
      // closing auction matches do not establish an aggressor.
      final side = isAuction
          ? TencentTradeSide.unknown
          : switch (fields[4]) {
              '2' => TencentTradeSide.buy,
              '1' => TencentTradeSide.sell,
              '4' => TencentTradeSide.neutral,
              _ => TencentTradeSide.unknown,
            };
      rows.add((
        time: time,
        volume: size.toDouble(),
        side: side,
        isBelowOneLot: size == 0
      ));
      open ??= price;
      close = price;
      if (low == null || price < low) low = price;
      if (high == null || price > high) high = price;
      volume += size;
    }
    return _validatedDay(rows, quote, session, volume,
        source.length - rows.length, auction, open, high, low, close);
  }

  /// Fetch only on explicit request. Stop after one in-flight page on cancel.
  /// The endpoint includes its cursor. Each next page must begin at the
  /// immediately preceding ID, even when adjacent prints have identical data.
  Future<DailyPrintSummary> fetchTencentDayPrints(
    String symbol, {
    required TencentSnapshot quote,
    required double previousClose,
    required DateTime session,
    required int closingAmount,
    required bool Function() cancelled,
    required void Function(int page, int pages) progress,
  }) async {
    if (!canCompareDayPrints(symbol, quote, previousClose, session) ||
        closingAmount <= 0) {
      throw const FormatException('尚无同日收盘行情');
    }
    const limit = 100, maxPages = 55;
    final rows = <DailyPrint>[];
    int? expected;
    int pages = 0, amount = 0, volume = 0, excluded = 0, auction = 0;
    double? open, close, low, high;
    var previousTime = '23:59:59';
    for (int page = 1; page <= maxPages; page++) {
      if (page > 1) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      if (cancelled() || _closed) throw StateError('Cancelled');
      final batch = await _readTrades(symbol,
          limit: limit, throughSequence: expected, strict: true);
      if (cancelled() || _closed) throw StateError('Cancelled');
      if (batch.date != session ||
          batch.trades.isEmpty ||
          batch.trades.length > limit) {
        throw const FormatException('腾讯分笔缺页或跨日');
      }
      if (expected == null) {
        expected = batch.trades.first.sequence;
        pages = expected ~/ limit + 1;
        if (pages > maxPages) throw const FormatException('超过腾讯分页上限');
      }
      for (final trade in batch.trades) {
        if (trade.sequence != expected ||
            trade.time.compareTo(previousTime) > 0) {
          throw const FormatException('腾讯分笔序号不连续');
        }
        expected = trade.sequence - 1;
        final time = previousTime = trade.time;
        if (time.compareTo('09:25:00') < 0 || time.compareTo('15:00:03') > 0) {
          excluded++;
          continue;
        }
        final value = int.tryParse(trade._providerFields.split('/')[4]);
        if (value == null ||
            value <= 0 ||
            trade.volume != trade.volume.truncateToDouble()) {
          throw const FormatException('腾讯分笔量额有误');
        }
        final isAuction =
            time.compareTo('09:30:00') < 0 || time.compareTo('15:00:00') >= 0;
        if (isAuction) auction++;
        final price = trade.price;
        close ??= price;
        open = price;
        if (low == null || price < low) low = price;
        if (high == null || price > high) high = price;
        amount += value;
        volume += trade.volume.toInt();
        rows.add((
          time: time,
          volume: trade.volume,
          side: isAuction ? TencentTradeSide.unknown : trade.side,
          isBelowOneLot: trade.isBelowOneLot
        ));
      }
      if (expected != -1 && batch.trades.length != limit) {
        throw const FormatException('腾讯分笔未到开盘');
      }
      progress(page, pages);
      if (expected == -1) {
        if (amount != closingAmount) throw const FormatException('与收盘成交额不符');
        return _validatedDay(rows.reversed.toList(), quote, session, volume,
            excluded, auction, open, high, low, close,
            tencentAmount: amount);
      }
    }
    throw const FormatException('超过腾讯分页上限');
  }
}

DailyPrintSummary _validatedDay(
    List<DailyPrint> rows,
    TencentSnapshot quote,
    DateTime session,
    int volume,
    int excluded,
    int auction,
    double? open,
    double? high,
    double? low,
    double? close,
    {int? tencentAmount}) {
  if (rows.isEmpty ||
      !rows.any((r) =>
          r.time.compareTo('09:30:00') >= 0 &&
          r.time.compareTo('11:30:03') <= 0) ||
      !rows.any((r) =>
          r.time.compareTo('13:00:00') >= 0 &&
          r.time.compareTo('14:57:03') <= 0) ||
      rows.first.time.compareTo('09:30:00') > 0 ||
      rows.last.time.compareTo('15:00:00') < 0 ||
      open != quote.open ||
      close != quote.last ||
      low == null ||
      high == null ||
      low < quote.low! ||
      high > quote.high! ||
      // Undated Eastmoney rows have no amount or sequence to verify.
      // Require a matching high in addition to open, close and volume.
      (tencentAmount == null && high != quote.high)) {
    throw const FormatException('时段或开高低收不符');
  }
  final difference = volume - quote.volume!.toInt();
  final tolerance = tencentAmount == null ? .005 : .001;
  if (difference.abs() > quote.volume! * tolerance ||
      difference.abs() > rows.length / 2 + 1) {
    throw const FormatException('与收盘总量不符');
  }
  final missing = high != quote.high && low != quote.low
      ? '高低价'
      : high != quote.high
          ? '最高价'
          : low != quote.low
              ? '最低价'
              : null;
  String price(double value) => value.toStringAsFixed(quote.decimals);
  return DailyPrintSummary._(
      List.unmodifiable(rows), session, volume, difference, excluded, auction,
      tencentAmount: tencentAmount,
      rangeNotice: missing == null ? null : '未覆盖$missing',
      priceRanges: missing == null
          ? null
          : (
              grouped: '${price(low)}–${price(high)}',
              snapshot: '${price(quote.low!)}–${price(quote.high!)}'
            ));
}
