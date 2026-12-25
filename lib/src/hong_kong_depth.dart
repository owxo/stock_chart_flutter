/// One aggregated HK price level. Live providers supply a share count, never
/// a lot count. A copied, rounded 万 label has no exact share count.
final class HongKongDepthLevel {
  const HongKongDepthLevel(this.price, int quantity, {this.orders})
      : shares = quantity,
        roundedLabel = null;

  const HongKongDepthLevel.rounded(this.price, String label)
      : shares = null,
        roundedLabel = label,
        orders = null;

  final double price;
  final int? shares;
  final int? orders;
  final String? roundedLabel;

  String get quantityText => roundedLabel ?? shares.toString();
}

/// Aggregates already classified by the source. Keep rounded, published
/// percentages independent of rounded volume (in ten thousand shares).
typedef HongKongTradeBand = ({
  String name,
  double buyWan,
  double sellWan,
  int buyPercent,
  int sellPercent,
});

/// A complete best-first ten-price-level HK stock snapshot. Replace this
/// value when a licensed feed publishes new data. No credentials are needed
/// by the chart. All DateTimes are instants, displayed in Hong Kong time.
final class HongKongDepth {
  HongKongDepth({
    required this.symbol,
    required this.source,
    required this.receivedAt,
    required List<HongKongDepthLevel> bids,
    required List<HongKongDepthLevel> asks,
    this.quoteTime,
    this.previousClose,
    this.isSample = false,
    List<(String, double, String)> sampleRows = const [],
    List<HongKongTradeBand> tradeBands = const [],
    this.bandDescription,
  })  : bids = List.unmodifiable(bids),
        sampleRows = List.unmodifiable(sampleRows),
        asks = List.unmodifiable(asks),
        tradeBands = List.unmodifiable(tradeBands) {
    if (!RegExp(r'^hk[0-9]{5}$').hasMatch(symbol) ||
        source.trim().isEmpty ||
        (previousClose != null &&
            (!previousClose!.isFinite || previousClose! <= 0))) {
      throw ArgumentError('Invalid Hong Kong depth identity or reference');
    }
    void check(List<HongKongDepthLevel> entries, bool buying) {
      if (entries.length != 10) {
        throw ArgumentError('Expected ten price levels');
      }
      for (final (index, level) in entries.indexed) {
        final price = level.price;
        final label = level.roundedLabel;
        if (!price.isFinite ||
            price <= 0 ||
            !(price * 1000).isFinite ||
            (price * 1000 - (price * 1000).round()).abs() > 1e-6 ||
            (index > 0 &&
                (buying
                    ? price >= entries[index - 1].price
                    : price <= entries[index - 1].price)) ||
            (level.orders != null && level.orders! <= 0) ||
            (label == null
                ? (level.shares ?? 0) <= 0
                : !isSample ||
                    !RegExp(r'^[1-9][0-9]*([.][0-9]+)?万$').hasMatch(label))) {
          throw ArgumentError('Invalid or out-of-order price level');
        }
      }
    }

    check(this.bids, true);
    check(this.asks, false);
    if (this.sampleRows.isNotEmpty && !isSample) {
      throw ArgumentError('Offline rows require a marked sample');
    }
    if (this.tradeBands.isNotEmpty) {
      if ((bandDescription ?? '').trim().isEmpty ||
          this.tradeBands.length > 4 ||
          this.tradeBands.any((band) =>
              band.name.isEmpty ||
              !band.buyWan.isFinite ||
              band.buyWan < 0 ||
              !band.sellWan.isFinite ||
              band.sellWan < 0 ||
              band.buyPercent < 0 ||
              band.buyPercent > 100 ||
              band.sellPercent < 0 ||
              band.sellPercent > 100)) {
        throw ArgumentError(
            'Trade groups must include a source definition and valid values');
      }
    }
  }

  final String symbol;
  final String source;
  final DateTime receivedAt;
  final DateTime? quoteTime;
  final double? previousClose;
  final bool isSample;

  /// Only visible rows transcribed from the same offline source, in display
  /// order: clock text, price, quantity text. Repeated minutes are preserved.
  final List<(String, double, String)> sampleRows;
  final List<HongKongDepthLevel> bids, asks;
  final List<HongKongTradeBand> tradeBands;
  final String? bandDescription;

  /// Parses the data object of a licensed Longbridge depth pull or push.
  /// https://open.longbridge.com/docs/quote/pull/depth
  /// Depth has no exchange timestamp, so label receipt time as such.
  /// Reject incomplete/Level 1 books rather than filling missing positions.
  static HongKongDepth? tryLongbridge(Object? data,
      {required DateTime receivedAt}) {
    if (data is! Map) return null;
    final match =
        RegExp(r'^([0-9]{1,5})[.]HK$').firstMatch('${data['symbol']}');
    if (match == null) return null;
    List<HongKongDepthLevel>? levels(Object? entries) {
      if (entries is! List || entries.length != 10) return null;
      final result = <HongKongDepthLevel>[];
      for (final row in entries) {
        if (row is! Map || row['position'] != result.length + 1) return null;
        final price = double.tryParse('${row['price']}');
        final volume = int.tryParse('${row['volume']}');
        final orders = int.tryParse('${row['order_num']}');
        if (price == null || volume == null || orders == null) return null;
        result.add(HongKongDepthLevel(price, volume, orders: orders));
      }
      return result;
    }

    final bids = levels(data['bid']), asks = levels(data['ask']);
    if (bids == null || asks == null) return null;
    try {
      return HongKongDepth(
          symbol: "hk${match[1]!.padLeft(5, '0')}",
          source: '长桥',
          receivedAt: receivedAt,
          bids: bids,
          asks: asks);
    } on ArgumentError {
      return null;
    }
  }
}
