part of 'tencent_quote_data_source.dart';

/// Feed capabilities observed for individual securities on these endpoints.
/// A lone quote from the minute route is not a minute-by-minute price path.
enum TencentMarket {
  mainland('沪深'),
  beijing('北交所'),
  hongKong('港股'),
  us('美股'),
  uk('英股'),
  japan('日股'),
  korea('韩股');

  const TencentMarket(this.label);
  final String label;

  bool get hasHistory => this != japan && this != korea;
  bool get hasFiveDay => hasHistory && this != uk;
  bool get usesUsMinute => this == us || this == uk;
  bool get hasTrades => this == mainland || this == beijing || this == us;

  /// Exchange wall time. The closing print can include corrections.
  bool inContinuousSession(DateTime time) {
    if (!usesUsMinute) return false;
    final close = exchangeCloseMinute(name, time);
    final minute = time.hour * 60 + time.minute;
    return close != null &&
        minute >= (this == us ? 570 : 480) &&
        minute < close;
  }

  static TencentMarket of(String symbol) =>
      switch (symbol.length >= 2 ? symbol.substring(0, 2) : '') {
        'bj' => beijing,
        'hk' => hongKong,
        'us' => us,
        'uk' => uk,
        'jp' => japan,
        'kr' => korea,
        _ => mainland,
      };
}

final _domesticCode = RegExp(r'^(sh|sz|bj)?[0-9]{6}$');
final _hongKongCode = RegExp(r'^hk[0-9]{1,5}$');
// Limit the alphabetic route to indices with a verified counter format.
const _hkIndices = {
  'hkHSI',
  'hkHSTECH',
  'hkHSCEI',
  'hkHSCCI',
  'hkHSF',
  'hkHSU',
  'hkHSP',
  'hkHSC',
  'hkVHSI',
};
bool isTencentHkIndex(String symbol) => _hkIndices.contains(symbol);

// The UK snapshot identifies these as ZS-FT. UsMinute does not carry the
// corresponding snapshot, so identify them before either response arrives.
const _ukIndices = {'ukUKX', 'ukMCX', 'ukAXX'};
bool isTencentUkIndex(String symbol) => _ukIndices.contains(symbol);

// These series report index levels without meaningful volume. Preserve
// the original counters in the model, including explicit zeroes.
bool hasTencentVolume(String symbol) =>
    symbol != 'hkVHSI' &&
    symbol != 'usNBI' &&
    symbol != 'us.NBI' &&
    !isTencentUkIndex(symbol);

final _alphabeticCode =
    RegExp(r'^(us|uk)[a-z0-9]{1,10}(?:\.[a-z0-9]{1,5}){0,2}$');
final _usPreferredCode =
    RegExp(r'^us[a-z0-9]{1,10}-[a-z0-9]{1,5}(?:\.[a-z0-9]{1,5})?$');
final _tokyoCode = RegExp(r'^jp[0-9][0-9a-z][0-9][0-9a-z]$');
final _seoulCode = RegExp(r'^kr[0-9]{5}[0-9a-z]$');
final _usVenue = RegExp(r'\.(OQ|N|AM|PS|PK|OB|O)$');
// Tencent identifies these indices by a leading dot, not a stock exchange.
final _usIndex = RegExp(r'^us\.?(DJI|INX|IXIC|NDX|NBI)$');
bool isTencentUsIndex(String symbol) => _usIndex.hasMatch(symbol);

// The short symbol must resolve to the same exchange-qualified ticker
// as the quote. Preserve share classes such as BRK.B.
bool matchesUsStock(String symbol, String code) =>
    symbol.startsWith('us') &&
    !isTencentUsIndex(symbol) &&
    _usVenue.hasMatch(code) &&
    _listingIssue(symbol, 'us$code') == null;

bool isTencentOverseasIndex(String symbol) =>
    isTencentHkIndex(symbol) ||
    isTencentUsIndex(symbol) ||
    isTencentUkIndex(symbol);

final _symbolWhitespace = RegExp(r'\s+');
const _bse50Code = '899050';
// Only these verified short UK tickers require a trailing full stop.
const _ukDottedShares = {
  'ukav',
  'ukba',
  'ukbp',
  'ukjd',
  'ukng',
  'ukrr',
  'uksn',
  'uktw',
  'ukuu',
};

// Tencent quotes these bonds per 100 yuan of face value and counts lots
// of ten. Bond ETFs and repos use different counters.
const _shBondPrefixes = {
  '009', '010', '019', '020', // Treasuries
  '018', // Policy banks
  '110', '111', '113', '118', // Convertibles
};
const _szBondPrefixes = {
  '100', '101', '102', '103', '110', // Treasuries
  '108', // Discount treasuries and policy banks
  '123', '124', '127', '128', // Convertibles
};

bool _isTenUnitBond(String code) {
  if (code.length != 8) return false;
  final prefix = code.substring(2, 5);
  if (code.startsWith('sh')) return _shBondPrefixes.contains(prefix);
  if (!code.startsWith('sz') || !_szBondPrefixes.contains(prefix)) return false;
  // Shenzhen reserves 101650–101699 for distribution.
  final number = int.parse(code.substring(2));
  return number < 101650 || number > 101699;
}

bool isTencentBondRepo(String code) =>
    code.startsWith('sh204') || code.startsWith('sz1318');

String normalizeTencentSymbol(String input) {
  final cleaned = input.toLowerCase().replaceAll(_symbolWhitespace, '');
  if (cleaned.startsWith('us.')) {
    final index =
        _usIndex.firstMatch('us${cleaned.substring(2).toUpperCase()}');
    return index == null ? '' : 'us${index[1]}';
  }
  if (_hongKongCode.hasMatch(cleaned)) {
    return 'hk${cleaned.substring(2).padLeft(5, '0')}';
  }
  if (cleaned.startsWith('hk')) {
    final index = 'hk${cleaned.substring(2).toUpperCase()}';
    return isTencentHkIndex(index) ? index : '';
  }
  if (_ukDottedShares.contains(cleaned)) {
    return 'uk${cleaned.substring(2).toUpperCase()}.';
  }
  if (_alphabeticCode.hasMatch(cleaned) ||
      _usPreferredCode.hasMatch(cleaned) ||
      _tokyoCode.hasMatch(cleaned) ||
      _seoulCode.hasMatch(cleaned) ||
      (cleaned.endsWith('.') &&
          cleaned.startsWith('uk') &&
          _alphabeticCode.hasMatch(cleaned.substring(0, cleaned.length - 1)))) {
    return cleaned.substring(0, 2) + cleaned.substring(2).toUpperCase();
  }
  final match = _domesticCode.firstMatch(cleaned);
  if (match == null) return '';
  if (match[1] != null) return cleaned;
  if (cleaned.startsWith('920') || cleaned == _bse50Code) return 'bj$cleaned';
  final shanghai = cleaned.startsWith('5') ||
      cleaned.startsWith('6') ||
      cleaned.startsWith('204') ||
      cleaned.startsWith('900') ||
      // Bare 110xxx retains the Shanghai convertible default. Shenzhen
      // discount treasuries in the overlapping range need explicit sz.
      _shBondPrefixes.contains(cleaned.substring(0, 3));
  return shanghai ? 'sh$cleaned' : 'sz$cleaned';
}

class TencentSnapshot {
  const TencentSnapshot({
    required this.name,
    required this.code,
    required this.last,
    required this.time,
    required this.currency,
    required this.decimals,
    this.previousCloseDecimals,
    this.fundValue,
    required this.delayed,
    this.status = '',
    this.statusLabel,
    this.change,
    this.changePercent,
    this.open,
    this.high,
    this.low,
    this.volume,
    this.marketCap,
    this.floatMarketCap,
    this.turnoverAmount,
    this.peRatio,
    this.peTtm,
    this.volumeRatio,
    this.turnoverPercent,
    this.amplitudePercent,
    this.limitUp,
    this.limitDown,
    this.outerVolume,
    this.innerVolume,
    this.priceToBook,
    this.totalShares,
    this.floatShares,
    this.averagePrice,
    this.staticPe,
    this.dynamicPe,
    this.afterHoursVolume,
    this.afterHoursAmount,
    this.bidAskImbalancePercent,
    this.dividendYieldTtmPercent,
    this.high52Week,
    this.low52Week,
  });

  final String name;
  final String code;
  // The listing and volume can still be known when the latest price is a
  // placeholder or a US quote is rounded to zero at the feed's precision.
  final double? last;
  final DateTime time;
  final String currency;
  final int decimals;
  // The range and change can have more digits than the prior close.
  final int? previousCloseDecimals;

  /// Published intraday indicative value and premium, when both match
  /// this ETF, timestamp and last traded price.
  final ({double iopv, double premium})? fundValue;
  final bool delayed;
  final String status;
  final String? statusLabel;
  bool get isInactive => statusLabel != null;
  final double? change;
  final double? changePercent;
  final double? open;
  final double? high;
  final double? low;
  // HK indices report turnover in ten-thousand HKD in qt[6], unlike the
  // unscaled HKD used by their candles and minute series.
  final double? volume;

  /// Currency units, not hundreds of millions. Mainland A shares use CNY,
  /// and London quotes in GBX retain pence throughout.
  final double? marketCap;
  final double? floatMarketCap;
  final double? turnoverAmount;

  /// Reported price/earnings multiple. Only [peTtm] confirms trailing earnings.
  final double? peRatio;
  final double? peTtm;
  final double? volumeRatio;

  /// Percentage points, so 0.41 represents 0.41%.
  final double? turnoverPercent;
  final double? amplitudePercent;

  final double? limitUp;
  final double? limitDown;
  final double? averagePrice;
  final double? priceToBook;
  final double? staticPe;
  final double? dynamicPe;

  /// Share counts, independent of the lot size used for trading.
  final double? totalShares;
  final double? floatShares;

  /// Same unit as [volume]. Active buying and selling follow Tencent's
  /// classifications and may differ from a reconstruction from recent prints.
  final double? outerVolume;
  final double? innerVolume;
  final double? afterHoursVolume;
  final double? afterHoursAmount;
  final double? bidAskImbalancePercent;

  /// Reported trailing cash dividend yield, in percentage points.
  final double? dividendYieldTtmPercent;

  /// Provider-reported 52-week range in the listing's price units.
  final double? high52Week;
  final double? low52Week;
}

// Interpret the feed flag within its own market. A zero-volume quote or a
// pre-open timestamp alone is also normal on an active listing.
String? _statusLabel(TencentMarket market, String status, String code) =>
    switch ((market, status)) {
      (TencentMarket.beijing, 'C') when !code.startsWith('920') => '旧代码',
      (TencentMarket.hongKong || TencentMarket.uk, 'S') => '暂停交易',
      (TencentMarket.uk, 'D' || 'C') => '历史报价',
      (
        TencentMarket.beijing || TencentMarket.hongKong || TencentMarket.us,
        'D' || 'C' || 'S'
      ) =>
        '历史报价',
      _ => null,
    };

// An exchange prefix alone cannot establish the quote's currency.
String? _bShareCurrency(List fields, String symbol, String code) {
  if (fields.length <= 82 || fields[61] != 'GP-B') return null;
  if (symbol == 'sh$code' && code.startsWith('900') && fields[82] == 'USD') {
    return 'USD';
  }
  if (symbol == 'sz$code' && code.startsWith('200') && fields[82] == 'HKD') {
    return 'HKD';
  }
  return null;
}

({double iopv, double premium})? _fundValue(
    List fields, String symbol, double? last) {
  if (last == null ||
      fields.length < 79 ||
      fields[61] != 'ETF' ||
      (symbol != 'sh${fields[2]}' && symbol != 'sz${fields[2]}')) {
    return null;
  }
  final iopv = _parsePositive(fields[78]);
  final premium = _toDouble(fields[77]);
  if (iopv == null || !iopv.isFinite || premium == null || !premium.isFinite) {
    return null;
  }
  // Both prices and the percentage may be independently rounded. Reject
  // a different counter or a stale value instead of estimating missing IOPV.
  if (((last / iopv - 1) * 100 - premium).abs() > .0051 + .005 / iopv) {
    return null;
  }
  return (iopv: iopv, premium: premium);
}

// Tencent uses different layouts for mainland, Hong Kong and US/UK quotes.
// Read only matching listings and instruments. In particular, slot 49 is a
// 52-week low outside mainland China, not the relative volume.
class _SnapshotMetrics {
  double? marketCap, floatMarketCap, turnoverAmount, peRatio, peTtm;
  double? volumeRatio, turnoverPercent, amplitudePercent;
  double? limitUp, limitDown, averagePrice, priceToBook, staticPe, dynamicPe;
  double? totalShares, floatShares, outerVolume, innerVolume;
  double? afterHoursVolume, afterHoursAmount, bidAskImbalancePercent;
  double? dividendYieldTtmPercent;
  double? high52Week, low52Week;

  _SnapshotMetrics(List fields, String symbol, String code,
      TencentMarket market, double? last, double? volume, String? inactive) {
    if (last == null ||
        inactive != null ||
        const ['D', 'S'].contains(fields.elementAtOrNull(40))) {
      return;
    }
    Object? at(int index) => fields.elementAtOrNull(index);
    double? multiple(int index) {
      final value = _extendedNumber(at(index));
      return value != 0 ? value : null;
    }

    double? positive(int index) {
      final value = multiple(index);
      return value != null && value > 0 ? value : null;
    }

    double? counter(int index) {
      final value = _extendedNumber(at(index));
      return value != null && value >= 0 ? value : null;
    }

    final domestic =
        market == TencentMarket.mainland || market == TencentMarket.beijing;
    final hk = market == TencentMarket.hongKong;
    final us = market == TencentMarket.us;
    final uk = market == TencentMarket.uk;
    final index =
        isTencentMainlandIndex(symbol) || isTencentOverseasIndex(symbol);
    if (us && !index) {
      if (!matchesUsStock(symbol, code)) return;
    } else if (us && index) {
      if (code != '.${symbol.substring(2).replaceFirst(".", "")}') return;
    } else if (symbol.length < 3 || symbol.substring(2) != code) {
      return;
    }

    final high = positive(33), low = positive(34), previous = positive(4);
    final range = counter(43);
    if (high != null &&
        low != null &&
        previous != null &&
        high >= low &&
        range != null &&
        ((high - low) / previous * 100 - range).abs() <= .0051) {
      amplitudePercent = range;
    }
    final type = at(domestic
        ? 61
        : hk
            ? 63
            : 56);
    if (type is! String) return;
    final bShare = _bShareCurrency(fields, symbol, code) != null;
    final stock = !index &&
        (domestic
            ? type == 'GP-A' ||
                type == 'GP-A-KCB' ||
                type == 'GP-A-CYB' ||
                bShare ||
                (market == TencentMarket.beijing && type == 'GP')
            : type == 'GP');
    final fund = !index &&
        (domestic
            ? type == 'ETF'
            : hk
                ? type == 'GP-FUND'
                : us && type == 'GP-ETF');
    final bond = domestic && type.startsWith('ZQ-') && _isTenUnitBond(symbol);
    if (!stock && !fund && !bond && !(index && type == 'ZS')) return;
    if (domestic) {
      if (!bShare && at(82) != 'CNY') return;
    } else if (hk) {
      if (!const ['HKD', 'CNY', 'USD'].contains(at(75))) return;
    } else if (us) {
      if (at(35) != 'USD' || index) return;
    } else if (!uk ||
        !const ['GBX', 'GBP', 'USD', 'EUR'].contains(at(35)) ||
        index) {
      return;
    }

    if (!domestic && !index) {
      // These same slots hold the lower price limit and relative volume
      // on mainland quotes. Only take a consistent pair from this listing.
      final upper = positive(48), lower = positive(49);
      if (upper != null &&
          lower != null &&
          upper > lower &&
          lower <= last &&
          last <= upper &&
          (high == null || high <= upper) &&
          (low == null || low >= lower)) {
        high52Week = upper;
        low52Week = lower;
      }
    }
    if (stock || (domestic && index)) peRatio = multiple(39);
    if (stock) {
      priceToBook = multiple(domestic
          ? 46
          : hk
              ? 58
              : 51);
      if (domestic && !bShare) {
        peTtm = peRatio;
        dynamicPe = multiple(52);
        staticPe = multiple(53);
        // Same slot carries unrelated counters outside Shanghai/Shenzhen.
        if (market == TencentMarket.mainland) {
          dividendYieldTtmPercent = counter(64);
        }
      }
    }
    if (stock || fund || (domestic && index)) {
      final (totalSlot, floatSlot) = domestic
          ? (73, 72)
          : hk
              ? (69, 70)
              : (62, 63);
      final total = positive(totalSlot);
      final circulating = uk ? null : positive(floatSlot);

      double? capital(int position, double? shares) {
        final reported = positive(position);
        if (reported == null) return null;
        final amount = reported * 100000000;
        if (!amount.isFinite) return null;
        // Stock caps are rounded in 100 million local currency units.
        // Index constituents do not all trade at the index level.
        if (!index &&
            shares != null &&
            (amount - last * shares).abs() > 500001) {
          return null;
        }
        return amount.roundToDouble();
      }

      marketCap = capital(45, total);
      if (!uk) floatMarketCap = capital(44, circulating);
      if (marketCap != null &&
          floatMarketCap != null &&
          floatMarketCap! > marketCap!) {
        marketCap = floatMarketCap = null;
      }
      if (stock) {
        if (marketCap != null &&
            total != null &&
            total == total.truncateToDouble()) {
          totalShares = total;
        }
        if (floatMarketCap != null &&
            circulating != null &&
            circulating == circulating.truncateToDouble() &&
            (totalShares == null || circulating <= totalShares!)) {
          floatShares = circulating;
        }
      }
    }
    if (domestic && !index) {
      final upper = positive(47), lower = positive(48);
      if (upper != null &&
          lower != null &&
          previous != null &&
          lower < previous &&
          upper > previous &&
          lower <= last &&
          upper >= last &&
          (high == null || high <= upper) &&
          (low == null || low >= lower)) {
        limitUp = upper;
        limitDown = lower;
      }
      final imbalance = _extendedNumber(at(74));
      if (imbalance != null && imbalance.abs() <= 100) {
        bidAskImbalancePercent = imbalance;
      }
    }
    if (volume == null ||
        !volume.isFinite ||
        volume < 0 ||
        !hasTencentVolume(symbol)) {
      return;
    }
    if (domestic || (hk && !index)) volumeRatio = positive(domestic ? 49 : 50);
    if (!hk || !index) turnoverPercent = counter(hk ? 59 : 38);
    if (counter(36) != volume) return;
    final amount = counter(37);
    if (domestic && !index && volume > 0) {
      final outer = counter(7), inner = counter(8);
      if (outer != null &&
          inner != null &&
          outer <= volume &&
          inner <= volume &&
          (outer + inner - volume).abs() <= 1 &&
          outer + inner > 0) {
        outerVolume = outer;
        innerVolume = inner;
      }
      final price = positive(51);
      if (price != null &&
          high != null &&
          low != null &&
          price >= low &&
          price <= high) {
        averagePrice = price;
      }
      // Post-close fixed-price counters are separate from regular turnover.
      final late = positive(59), lateAmount = positive(58);
      final units = type == 'GP-A-KCB' ? 1 : 100;
      if (market == TencentMarket.mainland &&
          !bond &&
          !bShare &&
          late != null &&
          lateAmount != null &&
          (lateAmount * 10000 - late * units * last).abs() <= .51) {
        afterHoursAmount = (lateAmount * 10000).roundToDouble();
        afterHoursVolume = late;
      }
    }
    if (domestic) {
      // [35] is last/volume/amount in currency units. [57] and [37]
      // report ten-thousands at different precision, even for bonds.
      final parts = at(35)?.toString().split('/');
      if (parts == null ||
          parts.length != 3 ||
          _parsePositive(parts[0]) != last ||
          _extendedNumber(parts[1]) != volume) {
        return;
      }
      final exact = _extendedNumber(parts[2]);
      final precise = counter(57);
      if (exact == null ||
          exact < 0 ||
          (volume == 0) != (exact == 0) ||
          (precise != null && (precise * 10000 - exact).abs() > .51) ||
          (amount != null && (amount * 10000 - exact).abs() > 5000.01)) {
        return;
      }
      turnoverAmount = exact;
    } else if (hk && index) {
      // The index's volume counter is itself turnover in ten-thousand HKD.
      final exact = volume * 10000;
      if (at(75) == 'HKD' &&
          amount != null &&
          (volume - amount).abs() <= .00051 &&
          exact.isFinite) {
        turnoverAmount = exact;
      }
    } else if (amount != null) {
      if (volume == 0 && amount == 0) {
        turnoverAmount = 0;
      } else if (volume > 0 &&
          high != null &&
          low != null &&
          amount / volume >= low - .005 &&
          amount / volume <= high + .005) {
        turnoverAmount = amount;
        // Use unscaled amount and shares from this same quote, preserving
        // precision beyond the provider's displayed average. Never borrow a
        // volume from another session (e.g. a US after-hours quote).
        final average = amount / volume;
        final reported = positive(hk ? 73 : 67);
        if (reported != null &&
            average >= low &&
            average <= high &&
            (average - reported).abs() <= (hk ? .00051 : .0051)) {
          averagePrice = average;
        }
      }
    }
  }
}

TencentSnapshot? _readSnapshot(Object? fields, String symbol) {
  if (fields is! List || fields.length < 35) return null;
  final last = _parsePositive(fields[3]);
  final time = _parseMarketTimestamp(fields[30]);
  final code = fields[2]?.toString().trim() ?? '';
  if (time == null || code.isEmpty) return null;
  final market = TencentMarket.of(symbol);
  final status = fields.length > 40 ? fields[40]?.toString().trim() ?? '' : '';
  final bShareCurrency = market == TencentMarket.mainland
      ? _bShareCurrency(fields, symbol, code)
      : null;
  final label = switch ((bShareCurrency, status)) {
    (String(), 'D') => '历史报价',
    (String(), 'S') => '暂停交易',
    _ => _statusLabel(market, status, code),
  };
  final volume = _toDouble(fields[6]);
  if (last == null &&
      label == null &&
      !_unpricedUsVolume(market, fields[3], volume)) {
    return null;
  }
  final currency = switch (market) {
    TencentMarket.hongKong => fields.length > 75 ? fields[75] : null,
    TencentMarket.us ||
    TencentMarket.uk =>
      fields.length > 35 ? fields[35] : null,
    TencentMarket.japan => 'JPY',
    TencentMarket.korea => 'KRW',
    TencentMarket.beijing => 'CNY',
    TencentMarket.mainland => bShareCurrency,
  };
  final change = last == null ? null : _toDouble(fields[31]);
  // A traded US quote can round to zero even when the upstream percentage
  // has a direction. Do not treat a placeholder zero as a confirmed flat day.
  final rate = _toDouble(fields[32]);
  final changePercent = rate != null &&
          rate.isFinite &&
          (last != null || (label == null && rate >= -100 && rate != 0))
      ? rate
      : null;
  // A whole-yen last price can coexist with half-yen open, previous close,
  // range or change. Determine precision from the source strings, before math.
  var decimals = tencentPriceDecimals(symbol);
  if (last != null || label == null) {
    for (final i in const [3, 4, 5, 31, 33, 34]) {
      decimals = _priceDecimals(fields[i], decimals);
    }
  }
  final metrics =
      _SnapshotMetrics(fields, symbol, code, market, last, volume, label);
  return TencentSnapshot(
    marketCap: metrics.marketCap,
    floatMarketCap: metrics.floatMarketCap,
    turnoverAmount: metrics.turnoverAmount,
    peRatio: metrics.peRatio,
    peTtm: metrics.peTtm,
    volumeRatio: metrics.volumeRatio,
    turnoverPercent: metrics.turnoverPercent,
    amplitudePercent: metrics.amplitudePercent,
    limitUp: metrics.limitUp,
    limitDown: metrics.limitDown,
    outerVolume: metrics.outerVolume,
    innerVolume: metrics.innerVolume,
    priceToBook: metrics.priceToBook,
    totalShares: metrics.totalShares,
    floatShares: metrics.floatShares,
    averagePrice: metrics.averagePrice,
    staticPe: metrics.staticPe,
    dynamicPe: metrics.dynamicPe,
    afterHoursVolume: metrics.afterHoursVolume,
    afterHoursAmount: metrics.afterHoursAmount,
    bidAskImbalancePercent: metrics.bidAskImbalancePercent,
    dividendYieldTtmPercent: metrics.dividendYieldTtmPercent,
    high52Week: metrics.high52Week,
    low52Week: metrics.low52Week,
    name: fields[1]?.toString().trim() ?? '',
    code: code,
    last: last,
    time: time,
    currency: currency?.toString() ?? '',
    delayed: fields[0] == 'delay',
    decimals: decimals,
    fundValue: _fundValue(fields, symbol, last),
    previousCloseDecimals:
        _parsePositive(fields[4]) == null ? null : _priceDecimals(fields[4], 0),
    status: status,
    statusLabel: label,
    change: change != null && change.isFinite ? change : null,
    changePercent: changePercent,
    open: _parsePositive(fields[5]),
    high: _parsePositive(fields[33]),
    low: _parsePositive(fields[34]),
    volume: volume != null && volume.isFinite && volume >= 0 ? volume : null,
  );
}

// US feeds can return 0.000 even for a nonzero execution. Do not infer a
// price from rounded turnover, or accept an empty or malformed price field.
bool _unpricedUsVolume(TencentMarket market, Object? price, double? volume) =>
    market == TencentMarket.us &&
    volume != null &&
    volume.isFinite &&
    volume > 0 &&
    _toDouble(price) == 0;
