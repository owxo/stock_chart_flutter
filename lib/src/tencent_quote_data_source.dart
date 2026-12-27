import 'dart:async';
import 'dart:convert';
import 'dart:math' show pow;

import 'package:http/http.dart' as http;

import 'exchange_calendar.dart';
import 'models/candle_data.dart';
import 'models/line_point.dart';

part 'tencent_beijing_average.dart';
part 'tencent_extended_quote.dart';
part 'tencent_market_details.dart';
part 'tencent_markets.dart';

/// Exchange-listed bonds quoted in lots of ten, excluding bond ETFs and repos.
bool isTencentBond(String symbol) =>
    _isTenUnitBond(normalizeTencentSymbol(symbol));

/// Shanghai cash bonds whose regular quote session continues to 15:30.
bool isTencentLateBond(String symbol) {
  final code = normalizeTencentSymbol(symbol);
  return code.startsWith('sh0') && _isTenUnitBond(code);
}

/// Price precision for charts, including when no depth snapshot is available.
int tencentPriceDecimals(String symbol) {
  final code = normalizeTencentSymbol(symbol);
  if (code.startsWith('hk')) return 3;
  if (code.startsWith('kr') || code.startsWith('jp')) return 0;
  final isFund = code.startsWith('sh5') ||
      code.startsWith('sz15') ||
      code.startsWith('sz16') ||
      code.startsWith('sz18');
  return isFund ||
          _isTenUnitBond(code) ||
          isTencentBondRepo(code) ||
          code.startsWith('sh900')
      ? 3
      : 2;
}

// Index turnover and volume describe constituent trades. Their ratio is
// not an average index level, even when both counters are supplied.
bool isTencentMainlandIndex(String code) =>
    code.startsWith('sh000') ||
    code.startsWith('sz399') ||
    code.startsWith('sz980') ||
    code == 'bj$_bse50Code';

class TencentMinutePoint extends LinePoint {
  const TencentMinutePoint({
    required super.time,
    required super.value,
    this.priceDecimals = 0,
    this.lateBondClose = false,
    this.sessionPreviousClose,
    this.volume,
    this.cumulativeVolume,
    this.cumulativeTurnover,
    this.isReference = false,
    this.volumeRevised = false,
    this.volumeCorrected = false,
    this.averagePrice,
    this.averagePriceWithheld = false,
  });

  /// Some mainland cash bonds continue trading after the stock session.
  final bool lateBondClose;

  /// Reported precision can differ across days, even for one listing.
  final int priceDecimals;

  /// Mainland five-day blocks include their own prior close (`prec`).
  /// The separate order book only describes the latest session.
  final double? sessionPreviousClose;

  /// Some US executions fall below the provider's price precision.
  bool get hasPrice => value > 0;

  /// Volume for this minute, in lots (手) for mainland A shares.
  /// Hong Kong indices report turnover in HKD instead of traded shares.
  final double? volume;

  /// Unscaled provider counter, in the same units as daily candles.
  final double? cumulativeVolume;

  /// Reported amount, when supplied. A missing counter cannot confirm zero.
  final double? cumulativeTurnover;

  /// A reference quote before the first trade or without a matching trade.
  final bool isReference;

  /// The reported cumulative volume fell between consecutive minutes.
  /// There is no reliable incremental volume for this point.
  final bool volumeRevised;

  /// The feed revised a minute counter, possibly alongside new trades.
  /// The increment remains available, including a corrected value of zero.
  final bool volumeCorrected;

  /// Volume-weighted average from daily counters or, when explicitly enabled,
  /// an Eastmoney Beijing minute average with no Tencent turnover counter.
  final double? averagePrice;

  /// An average was available, but its precision or range was unreliable.
  final bool averagePriceWithheld;
}

/// A valid provider response can still reject the requested security.
enum TencentSymbolIssue { notFound, wrongVenue }

class TencentMinuteQuote {
  const TencentMinuteQuote({
    required this.points,
    List<LinePoint>? timeline,
    this.orderBook,
    this.snapshot,
    this.extendedQuote,
    this.issue,
    this.sessionDate,
  }) : timeline = timeline ?? points;

  /// Only minutes with a usable price, for price-only consumers.
  final List<LinePoint> points;

  /// Also retains volume-only minutes. Check [TencentMinutePoint.hasPrice]
  /// before plotting a price or drawing a segment through a minute.
  final List<LinePoint> timeline;

  final TencentOrderBook? orderBook;
  final TencentSnapshot? snapshot;

  /// One verified US after-hours quote, separate from the regular timeline.
  final TencentExtendedQuote? extendedQuote;
  final TencentSymbolIssue? issue;

  /// Includes a pre-open session even when it has no plottable points.
  final DateTime? sessionDate;
}

/// Preserve each bar's precision and explicitly reported corporate actions.
class TencentCandle extends CandleData {
  const TencentCandle({
    required super.time,
    required super.open,
    required super.high,
    required super.low,
    required super.close,
    required super.volume,
    required this.closeDecimals,
    this.priceDecimals = 0,
    this.isAdjusted = false,
    this.split,
    this.distribution,
    this.trailingCash,
    this.dailySnapshot,
    this.quoteTime,
  });

  final int closeDecimals;
  final int priceDecimals;
  final bool isAdjusted;

  /// A split, consolidation, or explicit bonus issue changing the share base.
  final ({DateTime date, String text})? split;

  /// Daily quote attached to the last unadjusted US or UK bar. Its volume is for
  /// the session even on a weekly/monthly chart. Keep both feeds intact.
  final TencentSnapshot? dailySnapshot;

  /// Exchange-local time from this response's matching, same-day quote.
  /// The bar date alone cannot order multiple updates within one session.
  final DateTime? quoteTime;

  /// A cash distribution dated to this daily bar. It is descriptive only
  /// and does not cause a split adjustment or an indicator reset.
  final String? distribution;

  /// Cash per share verified against a full year of mainland daily events.
  /// Only present on the newest bar, independent of chart adjustments.
  final ({String symbol, double amount})? trailingCash;

  static final _usdDistribution = RegExp(r'^每股分配([0-9]+(?:\.[0-9]+)?)美元$');
  // Hong Kong's FHcontent can also describe subscription rights. Require
  // an explicit positive dividend, leaving currency and conversion as quoted.
  static final _hkDistribution =
      RegExp(r'^[^;；]*?息\s*([0-9]+(?:\.[0-9]+)?)(?:人民币|港元|美元|元)(?:[;；，,]|$)');

  static String? _readDistribution(Object? details, DateTime day,
      {required bool hongKong}) {
    if (details is! Map || details['FHcontent'] is! String) return null;
    final text = (details['FHcontent'] as String).trim();
    final match =
        (hongKong ? _hkDistribution : _usdDistribution).firstMatch(text);
    if (match == null || _parseTencentDate(details['cqr']) != day) return null;
    final amount = double.tryParse(match[1]!);
    return amount != null && amount.isFinite && amount > 0 ? text : null;
  }

  // Hong Kong bonus shares and capitalisation issues can accompany a cash
  // dividend in FHcontent. A subscription right is not a bonus issue.
  static final _hkBonus = RegExp(r'(?:^|[;；])\s*(?:(?:红股|送股|转增)\s*[:：]\s*)?'
      r'每\s*(\d+(?:\.\d+)?)\s*股\s*(送|转增)\s*(\d+(?:\.\d+)?)\s*股\s*(?=[;；]|$)');

  static ({DateTime date, String text})? _readSplit(
      Object? details, DateTime periodEnd,
      {required bool hongKong, required bool daily}) {
    if (details is! Map) return null;
    final date = _parseTencentDate(details['cqr']);
    if (date == null || date.isAfter(periodEnd)) return null;
    final text = details['hgcgContent'];
    if (text is String && (text.contains('合') || text.contains('拆'))) {
      return (date: date, text: text.trim());
    }
    final terms = details['FHcontent'];
    if (!hongKong || terms is! String || (daily && date != periodEnd)) {
      return null;
    }
    final issues = <String>{};
    for (final issue in _hkBonus.allMatches(terms)) {
      if (_parsePositive(issue[1]) != null &&
          _parsePositive(issue[3]) != null) {
        issues.add('每${issue[1]}股${issue[2]}${issue[3]}股');
      }
    }
    return issues.isEmpty ? null : (date: date, text: issues.join('、'));
  }
}

/// Return CNY per share, never a value back-calculated from a rounded yield.
/// Recheck the current quote because the daily and minute feeds can update
/// independently, including during a symbol or trading-day change.
double? tencentDividendTtm(
    String symbol, TencentSnapshot? quote, List<CandleData> daily) {
  final last = daily.lastOrNull;
  if (last is! TencentCandle || quote == null) return null;
  final cash = last.trailingCash;
  final stamp = quote.time;
  if (cash == null ||
      cash.symbol != symbol ||
      (symbol != 'sh${quote.code}' && symbol != 'sz${quote.code}') ||
      last.time != DateTime(stamp.year, stamp.month, stamp.day) ||
      !_matchesDividendYield(cash.amount, quote)) {
    return null;
  }
  return cash.amount;
}

bool _matchesDividendYield(double cash, TencentSnapshot quote) {
  final price = quote.last;
  final rate = quote.dividendYieldTtmPercent;
  return !quote.isInactive &&
      quote.status != 'D' &&
      quote.status != 'S' &&
      price != null &&
      price.isFinite &&
      price > 0 &&
      rate != null &&
      rate > 0 &&
      (cash / price * 100 - rate).abs() <= .00500001;
}

final _cashOnly = RegExp(r'^10派([0-9]+(?:\.[0-9]+)?)元$');

// Use explicit cash actions only. A split, a rights issue or a mixed
// distribution would require a different per-share basis. Do not let a
// malformed row disappear in the candle parser and understate dividends.
({String symbol, double amount})? _trailingCash(
    String symbol, TencentSnapshot quote, List rows) {
  final stamp = quote.time;
  final end = DateTime(stamp.year, stamp.month, stamp.day);
  final start = DateTime(
      end.year - 1, end.month, end.month == 2 && end.day == 29 ? 28 : end.day);
  DateTime? newer;
  double total = 0;
  for (final row in rows.reversed) {
    if (row is! List || row.length < 7 || row[6] is! Map) return null;
    final date = _parseTencentDate(row.first);
    if (date == null || (newer == null ? date != end : !date.isBefore(newer))) {
      return null;
    }
    if (!date.isAfter(start)) {
      final amount = total / 10;
      return _matchesDividendYield(amount, quote)
          ? (symbol: symbol, amount: amount)
          : null;
    }
    newer = date;
    final action = row[6] as Map;
    if (action.isEmpty) continue;
    final text = _cashOnly.firstMatch(action['FHcontent']?.toString() ?? '');
    final cash = _parsePositive(action['fh_sh']);
    if (text == null ||
        cash == null ||
        cash != _parsePositive(text[1]) ||
        _parseTencentDate(action['cqr']) != date ||
        action['hgcgContent'] != null) {
      return null;
    }
    total += cash;
  }
  return null; // The response did not cover the whole preceding year.
}

class TencentQuoteDataSource {
  TencentQuoteDataSource({
    http.Client? client,
    this.timeout = const Duration(seconds: 8),
    this.historyTimeout,
  })  : _client = client ?? http.Client(),
        _ownsClient = client == null;

  final http.Client _client;
  final bool _ownsClient;
  final Duration timeout;

  /// Optional deadline for candles, five-day series and trade pages. Leave
  /// unset to use [timeout] for all endpoints, including short snapshots.
  final Duration? historyTimeout;
  final _cancellations = <Completer<http.Response>>{};
  bool _closed = false;

  void close() {
    if (_closed) return;
    _closed = true;
    // The browser can finish a GET after its page is disposed. End the
    // wait (including its timeout) even for a shared, caller-owned client.
    for (final cancellation in _cancellations) {
      cancellation.completeError(StateError('Quote source closed'));
    }
    _cancellations.clear();
    if (_ownsClient) {
      _client.close();
    }
  }

  Future<List<LinePoint>> fetchMinuteLine(String symbol) async =>
      (await fetchMinuteQuote(symbol)).points;

  // Resolve the listing once for concurrent K lines and trades. Tencent's
  // trades endpoint can ignore a wrong venue and return another listing.
  final _usQuotes = <String, Future<TencentMinuteQuote>>{};
  final _usListings = <String, String>{};

  _BeijingAverages? _beijingAverages;

  /// Optionally use Eastmoney's reported average for Beijing stock minutes
  /// without Tencent turnover. Other quote fields remain Tencent values.
  Future<TencentMinuteQuote> fetchMinuteQuote(String symbol,
      {bool supplementBeijingAverage = false}) {
    if (supplementBeijingAverage && _beijingStock.hasMatch(symbol)) {
      return _fetchQuote(symbol)
          .then((quote) => _supplementBeijing(symbol, quote));
    }
    if (!symbol.startsWith('us')) return _fetchQuote(symbol);
    return _usQuotes.putIfAbsent(
        symbol,
        () => _fetchQuote(symbol).whenComplete(() {
              _usQuotes.remove(symbol);
            }));
  }

  Future<String?> _listing(String symbol) async {
    if (!_usListings.containsKey(symbol)) await fetchMinuteQuote(symbol);
    return _usListings[symbol];
  }

  Future<TencentMinuteQuote> fetchSnapshot(String symbol) =>
      _fetchQuote(symbol, snapshotOnly: true);

  Future<TencentMinuteQuote> _fetchQuote(String symbol,
      {bool snapshotOnly = false}) async {
    final market = TencentMarket.of(symbol);
    if (!market.hasHistory && _tickerLetter.hasMatch(symbol)) {
      return _fetchAlphanumericSnapshot(symbol, market);
    }
    final useUs = market.usesUsMinute && !snapshotOnly;
    final uri = Uri.https(
      useUs ? 'web.ifzq.gtimg.cn' : 'ifzq.gtimg.cn',
      useUs ? '/appstock/app/UsMinute/query' : '/appstock/app/minute/query',
      {'code': symbol},
    );
    final json = await _getJson(uri);
    final data = json['data'];
    final symbolData = data is Map ? data[symbol] : null;
    if (market == TencentMarket.us) {
      // A historic listing may have a valid code but no valid current price.
      final listing = _usListing(symbol, symbolData);
      final issue = _listingIssue(symbol, listing);
      if (issue != null) {
        _usListings.remove(symbol);
        return TencentMinuteQuote(points: const [], issue: issue);
      }
      _usListings[symbol] = listing!;
    }
    if (symbolData is! Map) return const TencentMinuteQuote(points: []);

    final inner = symbolData['data'];
    return _quote(symbol, _quoteFields(symbol, symbolData),
        [if (!snapshotOnly && market.hasHistory && inner is Map) inner],
        extended: useUs ? symbolData['pandata'] : null);
  }

  // The minute route rejects letter codes in Japan and Korea. The qt route
  // supplies the same quote array, including the English issuer name.
  Future<TencentMinuteQuote> _fetchAlphanumericSnapshot(
      String symbol, TencentMarket market) async {
    const missing =
        TencentMinuteQuote(points: [], issue: TencentSymbolIssue.notFound);
    if (normalizeTencentSymbol(symbol) != symbol) return missing;
    final japan = market == TencentMarket.japan;
    final venues = japan ? const ['T'] : const ['KS', 'KQ'];
    final code = symbol.substring(2);
    final json =
        await _getJson(Uri.https('qt.gtimg.cn', '/q=$symbol&fmt=json'));
    final fields = json[symbol];
    if (fields is! List ||
        fields.length < 35 ||
        fields[0] != (japan ? '351' : '352') ||
        !venues.any((venue) => fields[2] == '$code.$venue')) {
      return missing;
    }
    if (_parseMarketTimestamp(fields[30]) == null) {
      throw const FormatException('Invalid quote timestamp');
    }
    // qt declares GBK. Only display names from its ASCII subset, preferring
    // the English name over a local name when both are provided.
    for (final index in const [46, 1]) {
      if (index >= fields.length) continue;
      final name = fields[index];
      if (name is String && name.isNotEmpty && _asciiName.hasMatch(name)) {
        fields[1] = name;
        return _quote(symbol, fields, const []);
      }
    }
    fields[1] = fields[2];
    return _quote(symbol, fields, const []);
  }

  Future<List<LinePoint>> fetchFiveDayLine(String symbol) async =>
      (await fetchFiveDayQuote(symbol)).points;

  Future<TencentMinuteQuote> fetchFiveDayQuote(String symbol) async {
    if (!TencentMarket.of(symbol).hasFiveDay) {
      return const TencentMinuteQuote(points: []);
    }
    final uri = Uri.https(
      'web.ifzq.gtimg.cn',
      symbol.startsWith('us')
          ? '/appstock/app/dayus/query'
          : '/appstock/app/day/query',
      {'code': symbol},
    );
    final json = await _getJson(uri, deadline: historyTimeout);
    final data = json['data'];
    final symbolData = data is Map ? data[symbol] : null;
    if (symbol.startsWith('us')) {
      final issue = _listingIssue(symbol, _usListing(symbol, symbolData));
      if (issue != null) {
        return TencentMinuteQuote(points: const [], issue: issue);
      }
    }
    if (symbolData is! Map) return const TencentMinuteQuote(points: []);
    final daily = symbolData['data'];

    return _quote(symbol, _quoteFields(symbol, symbolData),
        daily is List ? daily.whereType<Map>() : const [],
        extended: symbolData['pandata']);
  }

  Future<List<CandleData>> fetchKline(
    String symbol, {
    required String period,
    required int count,
  }) async {
    if (!TencentMarket.of(symbol).hasHistory) return const [];
    if (symbol.startsWith('us')) {
      final listing = await _listing(symbol);
      if (listing == null) return const [];
      symbol = listing;
    }
    // Tencent Finance serves all three adjusted periods with CORS enabled.
    // The legacy fqkline route can return an HTML 501 without CORS headers.
    final uri = Uri.https(
      'proxy.finance.qq.com',
      '/ifzqgtimg/appstock/app/newfqkline/get',
      {'param': '$symbol,$period,,,$count,qfq'},
    );
    final json = await _getJson(uri, deadline: historyTimeout);
    final data = json['data'];
    if (data is! Map) return const [];
    final symbolData = data[symbol];
    if (symbolData is! Map) return const [];

    if (symbol.startsWith('us') && _usListing(symbol, symbolData) != symbol) {
      return const [];
    }
    final qfqKey = 'qfq$period';
    final rawList = symbolData[qfqKey] ?? symbolData[period];
    if (rawList is! List) return const [];
    final isAdjusted = symbolData[qfqKey] != null;
    final isIndex = isTencentOverseasIndex(symbol);
    final hongKong = symbol.startsWith('hk');
    final readDistribution =
        (hongKong || symbol.startsWith('us')) && period == 'day' && !isAdjusted;
    final keepDailyQuote =
        TencentMarket.of(symbol).usesUsMinute && !isIndex && !isAdjusted;

    final fields = _quoteFields(symbol, symbolData);
    final trackTime = hongKong ||
        symbol.startsWith('sh') ||
        symbol.startsWith('sz') ||
        symbol.startsWith('bj');
    final attached =
        trackTime || keepDailyQuote ? _readSnapshot(fields, symbol) : null;
    final stamp = trackTime &&
            attached != null &&
            !attached.isInactive &&
            attached.status != 'S' &&
            attached.status != 'D' &&
            attached.code == symbol.substring(2)
        ? attached.time
        : null;
    final out = <CandleData>[];
    for (final row in rawList) {
      if (row is! List || row.length < 5) continue;

      final date = DateTime.tryParse(row[0].toString());
      final open = _toDouble(row[1]);
      final close = _toDouble(row[2]);
      final high = _toDouble(row[3]);
      final low = _toDouble(row[4]);
      final volume = row.length > 5 ? _nonNegativeCounter(row[5]) : null;

      // A single non-finite close poisons all subsequent moving averages.
      // Adjusted history can legitimately include zero and negative prices.
      if (date == null ||
          open == null ||
          !open.isFinite ||
          close == null ||
          !close.isFinite ||
          high == null ||
          !high.isFinite ||
          low == null ||
          !low.isFinite) {
        continue;
      }

      final closeDecimals = _priceDecimals(row[2], 0);
      var decimals = closeDecimals;
      for (final column in const [1, 3, 4]) {
        decimals = _priceDecimals(row[column], decimals);
      }
      final action = !isIndex && row.length > 6 ? row[6] : null;
      out.add(
        TencentCandle(
          time: date,
          closeDecimals: closeDecimals,
          priceDecimals: decimals,
          isAdjusted: isAdjusted,
          quoteTime: identical(row, rawList.last) &&
                  stamp != null &&
                  stamp.year == date.year &&
                  stamp.month == date.month &&
                  stamp.day == date.day &&
                  (stamp.hour != 0 || stamp.minute != 0 || stamp.second != 0)
              ? stamp
              : null,
          dailySnapshot:
              keepDailyQuote && identical(row, rawList.last) ? attached : null,
          trailingCash: period == 'day' &&
                  identical(row, rawList.last) &&
                  stamp != null &&
                  (attached?.dividendYieldTtmPercent ?? 0) > 0
              ? _trailingCash(symbol, attached!, rawList)
              : null,
          split: TencentCandle._readSplit(action, date,
              hongKong: hongKong, daily: period == 'day'),
          distribution: readDistribution
              ? TencentCandle._readDistribution(action, date,
                  hongKong: hongKong)
              : null,
          open: open,
          high: high,
          low: low,
          close: close,
          volume: volume,
        ),
      );
    }

    return out;
  }

  // Only explicitly verified dual counters can share capital actions.
  // Never infer related securities from a code prefix or a price change.
  static const _actionCounters = {'hk81211': 'hk01211'};

  static bool needsCounterHistory(String symbol) =>
      _actionCounters.containsKey(symbol);

  /// One page of confirmed US or Hong Kong corporate actions before [before].
  /// Tencent may fill the page with sessions earlier than [from]. Return
  /// the actual coverage so a longer chart can reuse those events. A paired
  /// counter must also cover [requiredSession] on the latest page.
  Future<({DateTime first, Map<DateTime, String> splits})> fetchOlderSplits(
      String symbol, DateTime from, DateTime before,
      {DateTime? requiredSession}) async {
    final hongKong = _hongKongCode.hasMatch(symbol);
    if ((!symbol.startsWith('us') && !hongKong) ||
        isTencentOverseasIndex(symbol) ||
        !from.isBefore(before)) {
      throw ArgumentError('Expected a US or HK listing and an earlier date');
    }
    final listing = hongKong ? symbol : await _listing(symbol);
    if (listing == null) throw const FormatException('Unknown US listing');
    // The API includes its end date. Use calendar days even across DST.
    final start = DateTime.utc(from.year, from.month, from.day);
    final end = DateTime.utc(before.year, before.month, before.day - 1);
    final count = (end.difference(start).inDays + 1).clamp(1, 640);
    String label(DateTime d) => d.toIso8601String().substring(0, 10);
    final counter = _actionCounters[listing];
    final range = 'day,${label(start)},${label(end)},$count,qfq';
    final page = await _actionPage(listing, range, before,
        hongKong: hongKong, paired: counter != null);
    if (counter == null) return (first: page.first, splits: page.splits);

    // The RMB daily record can omit a bonus issue. Join only on actual
    // trading dates, preserving the RMB counter's own actions and quotes.
    final peer =
        await _actionPage(counter, range, before, hongKong: true, paired: true);
    final first = page.first.isAfter(peer.first) ? page.first : peer.first;
    if ((requiredSession != null &&
            (!page.dates.contains(requiredSession) ||
                !peer.dates.contains(requiredSession))) ||
        page.dates.any(
            (date) => !date.isBefore(first) && !peer.dates.contains(date))) {
      throw const FormatException('Incomplete dual-counter history');
    }
    for (final event in peer.splits.entries) {
      if (page.dates.contains(event.key)) {
        page.splits.putIfAbsent(event.key, () => event.value);
      }
    }
    return (first: first, splits: page.splits);
  }

  Future<({DateTime first, Set<DateTime> dates, Map<DateTime, String> splits})>
      _actionPage(String listing, String range, DateTime before,
          {required bool hongKong, required bool paired}) async {
    final json = await _getJson(Uri.https(
      'proxy.finance.qq.com',
      '/ifzqgtimg/appstock/app/newfqkline/get',
      {'param': '$listing,$range'},
    ));
    final data = json['data'];
    final quote = data is Map ? data[listing] : null;
    final fields = _quoteFields(listing, quote);
    if (quote is! Map ||
        (hongKong
            ? fields is! List ||
                fields.length < 3 ||
                'hk${fields[2]}' != listing
            : _usListing(listing, quote) != listing)) {
      throw const FormatException('Unexpected listing in daily history');
    }
    if (paired) {
      final rmb = _actionCounters.containsKey(listing);
      if (fields is! List ||
          fields.length <= 75 ||
          fields[0] != '100' ||
          fields[1] != (rmb ? '比亚迪股份-R' : '比亚迪股份') ||
          fields[75] != (rmb ? 'CNY' : 'HKD') ||
          quote['qfqday'] != null) {
        throw const FormatException('Unexpected Hong Kong counter');
      }
    }
    final rows = quote['qfqday'] ?? quote['day'];
    if (rows is! List || rows.isEmpty) {
      throw const FormatException('Missing daily history');
    }
    final dates = <DateTime>{};
    final splits = <DateTime, String>{};
    DateTime? first;
    for (final row in rows) {
      final date =
          row is List && row.isNotEmpty ? _parseTencentDate(row[0]) : null;
      if (date == null || !date.isBefore(before)) {
        throw const FormatException('Unexpected date in daily history');
      }
      if (first == null || date.isBefore(first)) first = date;
      if (paired && (row.length < 6 || !dates.add(date))) {
        throw const FormatException('Invalid dual-counter session');
      }
      if (row.length <= 6) continue;
      final split = TencentCandle._readSplit(row[6], date,
          hongKong: hongKong, daily: true);
      if (split != null && (!paired || date == split.date)) {
        splits[split.date] = split.text;
      }
    }
    return (first: first!, dates: dates, splits: splits);
  }

  Future<Map<String, dynamic>> _getJson(Uri uri, {Duration? deadline}) async {
    if (_closed) throw StateError('Quote source closed');
    final cancellation = Completer<http.Response>();
    _cancellations.add(cancellation);
    final http.Response response;
    try {
      response = await Future.any([_client.get(uri), cancellation.future])
          .timeout(deadline ?? timeout);
    } finally {
      _cancellations.remove(cancellation);
    }
    if (response.statusCode != 200) {
      throw Exception('HTTP ${response.statusCode}');
    }
    final decoded = _decodeJsonOrJsonp(response.body.trim());
    if (decoded is! Map<String, dynamic>) {
      throw Exception('Invalid response');
    }
    // Tencent also reports application errors in successful HTTP responses.
    final code = decoded['code'];
    if (decoded.containsKey('code') && code != 0 && code != '0') {
      throw FormatException('Tencent quote request failed (code $code)');
    }
    return decoded;
  }
}

final _tickerLetter = RegExp('[A-Z]');
final _asciiName = RegExp(r'^[ -~]+$');

Object? _quoteFields(String symbol, Object? data) {
  final qt = data is Map ? data['qt'] : null;
  final fields = qt is Map ? qt[symbol] : null;
  // A quote attached under the correct key can belong to another listing.
  // Discard its prices, range and depth together. The independently keyed
  // chart series is still useful. US venues and index aliases have separate
  // checks, and Japanese and Korean codes include a venue suffix.
  if (fields is List &&
      fields.length > 2 &&
      ((symbol.length == 8 && _domesticCode.hasMatch(symbol)) ||
          _hongKongCode.hasMatch(symbol))) {
    final code = fields[2]?.toString().trim() ?? '';
    if (code.isNotEmpty && code != symbol.substring(2)) return null;
  }
  return fields;
}

String? _usListing(String symbol, Object? data) {
  final fields = _quoteFields(symbol, data);
  if (fields is! List || fields.length < 3) return null;
  // A request with an erroneous venue may still resolve to an index.
  // Return its bare identity so _listingIssue can reject that suffix.
  final index = _usIndex.firstMatch(symbol.replaceFirst(_usVenue, ''));
  if (index != null && fields[2] == '.${index[1]}') return index[0];
  if (isTencentUsIndex(symbol)) return null;
  final listing = 'us${fields[2]}';
  return _usVenue.hasMatch(listing) ? listing : null;
}

TencentSymbolIssue? _listingIssue(String symbol, String? listing) {
  // An empty quote cannot establish which exchange a symbol trades on.
  if (listing == null) return TencentSymbolIssue.notFound;
  final ticker = listing.replaceFirst(_usVenue, '');
  if (listing == symbol || ticker == symbol) return null;
  return symbol.replaceFirst(_usVenue, '') == ticker
      ? TencentSymbolIssue.wrongVenue
      : TencentSymbolIssue.notFound;
}

TencentMinuteQuote _quote(String symbol, Object? fields, Iterable<Map> days,
    {Object? extended}) {
  if ((isTencentHkIndex(symbol) || isTencentUkIndex(symbol)) &&
      fields is List &&
      fields.length >= 3 &&
      fields[2] != symbol.substring(2)) {
    return const TencentMinuteQuote(
        points: [], issue: TencentSymbolIssue.notFound);
  }
  final snapshot = _readSnapshot(fields, symbol);
  final range = _snapshotRange(fields);
  final market = TencentMarket.of(symbol);
  final domestic =
      market == TencentMarket.mainland || market == TencentMarket.beijing;
  final inactive = snapshot?.isInactive == true ||
      (market == TencentMarket.mainland &&
          (snapshot?.status == 'D' || snapshot?.status == 'S'));
  final timeline = <LinePoint>[];
  DateTime? sessionDate;
  for (final day in days) {
    final lines = day['data'];
    if (lines is! List || lines.isEmpty) continue;
    final date = _parseTencentDate(day['date']);
    if (date == null) continue;
    if (sessionDate == null || date.isAfter(sessionDate)) sessionDate = date;
    timeline.addAll(_parseMinutePoints(symbol, date, lines, range,
        inactive: inactive,
        sessionPreviousClose: domestic ? _parsePositive(day['prec']) : null));
  }
  timeline.sort((a, b) => a.time.compareTo(b.time));
  final points = timeline.any((p) => p.value == 0)
      ? timeline.where((p) => p.value > 0).toList()
      : timeline;
  return TencentMinuteQuote(
    points: points,
    timeline: timeline,
    sessionDate: sessionDate,
    snapshot: snapshot,
    extendedQuote: _readExtendedQuote(symbol, extended, snapshot, sessionDate),
    orderBook: _parseOrderBook(fields, tencentPriceDecimals(symbol),
        omitZeroVolume: symbol.startsWith('hk'),
        includeDepth: !isTencentOverseasIndex(symbol)),
  );
}

dynamic _decodeJsonOrJsonp(String body) {
  try {
    return jsonDecode(body);
  } catch (_) {
    final eq = body.indexOf('=');
    final start = eq >= 0 ? eq + 1 : 0;
    final end = body.endsWith(';') ? body.length - 1 : body.length;
    final payload = body.substring(start, end).trim();
    return jsonDecode(payload);
  }
}

typedef _SnapshotRange = ({DateTime time, double high, double low});

_SnapshotRange? _snapshotRange(Object? fields) {
  if (fields is! List || fields.length < 35) return null;
  final time = _parseMarketTimestamp(fields[30]);
  final high = _parsePositive(fields[33]);
  final low = _parsePositive(fields[34]);
  if (time == null || high == null || low == null || high < low) return null;
  return (time: time, high: high, low: low);
}

List<LinePoint> _parseMinutePoints(
  String symbol,
  DateTime date,
  List lines,
  _SnapshotRange? range, {
  required bool inactive,
  required double? sessionPreviousClose,
}) {
  final code = normalizeTencentSymbol(symbol);
  final market = TencentMarket.of(code);
  final hkIndex = isTencentHkIndex(code);
  final rows = <DateTime,
      ({double price, int decimals, double? volume, double? turnover})>{};
  final whitespace = RegExp(r'\s+');
  for (final line in lines) {
    if (line is! String) continue;
    final fields = line.trim().split(whitespace);
    if (fields.length < 2) continue;

    final time = _atMinute(date, fields[0]);
    final price = _toDouble(fields[1]);
    if (time == null || price == null || !price.isFinite || price < 0) {
      continue;
    }
    final minute = time.hour * 60 + time.minute;
    if (market == TencentMarket.us && (minute < 570 || minute > 960)) {
      continue;
    }
    if (market == TencentMarket.uk && (minute < 480 || minute > 990)) {
      continue;
    }
    // For HK indices column 3 is rounded to whole ten-thousand HKD. Use
    // the unscaled turnover in column 4 for both minutes and five days.
    final turnover = fields.length > 3 ? _nonNegativeCounter(fields[3]) : null;
    final volume = hkIndex
        ? turnover
        : fields.length > 2
            ? _nonNegativeCounter(fields[2])
            : null;
    // US minute prices can round to zero. Keep the cumulative counter,
    // including a zero baseline before the first execution of that day.
    if (price == 0 && (market != TencentMarket.us || volume == null)) {
      continue;
    }
    // Tencent nodes can use different pre-open times for the same ticker.
    if (!market.usesUsMinute &&
        minute < 570 &&
        volume == 0 &&
        (turnover ?? 0) == 0) {
      continue;
    }
    rows[time] = (
      price: price,
      decimals: _priceDecimals(fields[1], 0),
      volume: volume,
      turnover: turnover,
    );
  }

  // A suspended listing can repeat its last price all day. Keep regular
  // zero-volume sessions and each inactive listing's actual trading history.
  if (market == TencentMarket.us &&
      !rows.values.any((r) => (r.volume ?? 0) > 0)) {
    rows.removeWhere((_, r) => r.price == 0);
  }
  if (rows.isEmpty) return const [];
  if (inactive) {
    final firstPrice = rows.values.first.price;
    if (rows.values.every((r) =>
        r.volume == 0 && (r.turnover ?? 0) == 0 && r.price == firstPrice)) {
      return const [];
    }
  }

  // Tencent counts STAR shares individually, government, policy bank and
  // convertible bonds in tens, and other mainland stocks and funds in hundreds.
  final volumeInShares = code.startsWith('sh688') || code.startsWith('sh689');
  final unitsPerCounter =
      volumeInShares || market == TencentMarket.hongKong || market.usesUsMinute
          ? 1
          : (_isTenUnitBond(code) ? 10 : 100);
  final isIndex = isTencentMainlandIndex(code) || isTencentOverseasIndex(code);
  // Repo turnover reflects principal, not the quoted rate. Its ratio to
  // volume cannot give a price line, even on days without a snapshot.
  final canAverage = !isIndex && !isTencentBondRepo(code);
  final isShanghaiBShare = code.startsWith('sh900');
  final result = <LinePoint>[];
  final times = rows.keys.toList()..sort();
  // A constant quote can be a reference just like a moving quote. Require
  // both counters on HK stocks. US and UK minutes supply only shares.
  final hongKong = market == TencentMarket.hongKong && !hkIndex;
  final quotesOnly = hongKong
      ? rows.values.every((r) => r.volume == 0 && r.turnover == 0)
      : market.usesUsMinute &&
          rows.values.every((r) => r.volume == 0 && (r.turnover ?? 0) == 0);
  var beforeFirstTrade = !isIndex &&
      (quotesOnly || rows.values.any((row) => (row.volume ?? 0) > 0));
  var untradedMove = false;
  DateTime? previousTime;
  double? previousVolume;
  for (final time in times) {
    final row = rows[time]!;
    if (row.volume != 0 ||
        (row.turnover ?? 0) != 0 ||
        (hongKong && row.turnover == null)) {
      beforeFirstTrade = false;
    }
    final opening = previousTime == null &&
        (market == TencentMarket.uk
            ? time.hour == 8 && time.minute == 0
            : time.hour == 9 && time.minute == 30);
    if (previousTime == null ||
        !isConsecutiveTradingMinute(previousTime, time, market)) {
      // An incomplete interval gives no exact minute increment.
      previousVolume = opening ? 0 : null;
    }
    var volume = _minuteIncrement(row.volume, previousVolume);
    if (hkIndex && volume != null) {
      // Subtracting large cumulative amounts can leave floating-point
      // residue beyond the feed's thousandths of a Hong Kong dollar.
      volume = (volume * 1000).roundToDouble() / 1000;
    }
    if (hongKong) {
      // Once a quote changes on unchanged counters it remains a reference
      // until the next trade, counter correction or gap in coverage.
      final previous = rows[previousTime];
      untradedMove = previous != null &&
          volume == 0 &&
          (row.volume ?? 0) > 0 &&
          row.turnover != null &&
          row.turnover == previous.turnover &&
          (untradedMove || row.price != previous.price);
    }
    final average = !canAverage || row.price == 0
        ? null
        : _averageTradePrice(row.volume, row.turnover, unitsPerCounter);
    // A snapshot cannot bound another session or later trades.
    final outsideRange = average != null &&
        range != null &&
        time.year == range.time.year &&
        time.month == range.time.month &&
        time.day == range.time.day &&
        !time.isAfter(range.time) &&
        (average < range.low - 1e-9 || average > range.high + 1e-9);
    // For Shanghai B shares the feed may round turnover to a whole unit.
    // Below 1,000 shares that can move the mean by over half a 0.001 tick.
    final imprecise = isShanghaiBShare &&
        average != null &&
        row.volume! * unitsPerCounter < 1000 &&
        row.turnover == row.turnover!.roundToDouble() &&
        (average - row.price).abs() > 0.0005;
    final withheld = outsideRange || imprecise;
    result.add(TencentMinutePoint(
      time: time,
      value: row.price,
      sessionPreviousClose: sessionPreviousClose,
      lateBondClose: isTencentLateBond(code),
      priceDecimals: row.decimals,
      volume: volumeInShares && volume != null ? volume / 100 : volume,
      cumulativeVolume: row.volume,
      cumulativeTurnover: row.turnover,
      isReference: (beforeFirstTrade || untradedMove) && row.price > 0,
      volumeRevised: previousVolume != null &&
          row.volume != null &&
          row.volume! < previousVolume,
      averagePrice: withheld ? null : average,
      averagePriceWithheld: withheld,
    ));
    previousTime = time;
    previousVolume = row.volume;
  }
  return result;
}

bool isConsecutiveTradingMinute(
    DateTime previous, DateTime current, TencentMarket market) {
  if (previous.year != current.year ||
      previous.month != current.month ||
      previous.day != current.day) {
    return false;
  }
  final before = previous.hour * 60 + previous.minute;
  final after = current.hour * 60 + current.minute;
  if (after == before + 1) return true;
  if (market.usesUsMinute) return false;
  if (market == TencentMarket.hongKong) {
    return (before == 12 * 60 && after == 13 * 60) ||
        ((before == 15 * 60 + 59 || before == 16 * 60) &&
            after >= 16 * 60 + 8 &&
            after <= 16 * 60 + 10);
  }
  return (before == 11 * 60 + 30 && after == 13 * 60) ||
      (before == 15 * 60 && after == 15 * 60 + 6);
}

double? _nonNegativeCounter(Object? field) {
  final value = _toDouble(field);
  return value != null && value.isFinite && value >= 0 ? value : null;
}

double? _minuteIncrement(double? cumulative, double? previous) {
  if (cumulative == null || previous == null || cumulative < previous) {
    return null;
  }
  return cumulative - previous;
}

double? _averageTradePrice(
  double? cumulativeVolume,
  double? cumulativeTurnover,
  int unitsPerCounter,
) {
  if (cumulativeVolume == null ||
      cumulativeVolume <= 0 ||
      cumulativeTurnover == null ||
      cumulativeTurnover <= 0) {
    return null;
  }
  final average = cumulativeTurnover / cumulativeVolume / unitsPerCounter;
  return average.isFinite && average > 0 ? average : null;
}

DateTime? _parseTencentDate(Object? value) {
  final ymd = _toYmdDigits(value?.toString() ?? '');
  if (ymd.length != 8) return null;
  final y = int.tryParse(ymd.substring(0, 4));
  final m = int.tryParse(ymd.substring(4, 6));
  final d = int.tryParse(ymd.substring(6, 8));
  if (y == null || m == null || d == null) return null;
  final date = DateTime(y, m, d);
  return date.year == y && date.month == m && date.day == d ? date : null;
}

DateTime? _atMinute(DateTime date, String hhmm) {
  if (hhmm.length != 4) return null;
  final hh = int.tryParse(hhmm.substring(0, 2));
  final mm = int.tryParse(hhmm.substring(2, 4));
  if (hh == null || mm == null || hh < 0 || hh >= 24 || mm < 0 || mm >= 60) {
    return null;
  }
  return DateTime(date.year, date.month, date.day, hh, mm);
}

double? _toDouble(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '');
}

String _toYmdDigits(String value) => value.replaceAll(RegExp(r'[^0-9]'), '');
