/// Optional figures for mainland stocks and convertible bonds. Values must
/// refer to the same listing and be public by the requested trading day.
class QuoteFundamentals {
  const QuoteFundamentals({
    this.convertibleBond,
    this.salesRatioTtm,
    this.bookValuePerShare,
    this.weightedRoePercent,
    this.earningsPerShareTtm,
    this.freeFloatShares,
    this.reportDate,
  });

  final ConvertibleBondInfo? convertibleBond;
  final double? salesRatioTtm;
  final double? bookValuePerShare;

  /// Weighted return on equity in percentage points.
  final double? weightedRoePercent;
  final double? earningsPerShareTtm;

  /// Freely traded shares, excluding long-term strategic holdings.
  final double? freeFloatShares;
  final DateTime? reportDate;
}

/// Public convertible bond terms plus individually validated quote fields.
/// Monetary amounts are in CNY. Premiums are expressed in percentage points.
class ConvertibleBondInfo {
  const ConvertibleBondInfo({
    required this.stockName,
    required this.stockCode,
    required this.market,
    this.rating,
    this.issueAmount,
    this.remainingAmount,
    this.conversionPrice,
    this.stockPrice,
    this.conversionValue,
    this.conversionPremiumPercent,
    this.straightBondValue,
    this.straightBondPremiumPercent,
    this.interestStart,
    this.maturity,
    this.conversionStart,
    this.termYears,
  });

  final String stockName;
  final String stockCode;
  final String market;
  final String? rating;

  /// Original amount issued in yuan, before conversions or redemption.
  final double? issueAmount;

  /// Outstanding principal in yuan, valued at par.
  final double? remainingAmount;
  final double? conversionPrice;
  final double? stockPrice;
  final double? conversionValue;
  final double? conversionPremiumPercent;
  final double? straightBondValue;
  final double? straightBondPremiumPercent;
  final DateTime? interestStart;
  final DateTime? maturity;
  final DateTime? conversionStart;
  final int? termYears;
}

/// Called when the mainland stock or convertible bond quote panel opens.
typedef QuoteFundamentalsLoader = Future<QuoteFundamentals?> Function(
    String symbol, DateTime tradingDay, double last);
