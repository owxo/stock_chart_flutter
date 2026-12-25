part of 'tencent_stock_chart_page.dart';

typedef _QuoteField = ({String label, String value, num? direction});

_QuoteField _field(String label, String value, [num? direction]) =>
    (label: label, value: value, direction: direction);

String _fixedQuote(double? value, {bool percent = false}) =>
    value == null || !value.isFinite
        ? '--'
        : '${value.toStringAsFixed(2)}${percent ? '%' : ''}';

extension _QuoteHeader on _TencentStockChartPageState {
  String _compactQuote(double? value) {
    if (value == null || !value.isFinite) return '--';
    if (_tr.compactThousands(value) case final text?) return text;
    for (final (unit, suffix) in const [(1e12, '万亿'), (1e8, '亿'), (1e4, '万')]) {
      if (value < unit) continue;
      final scaled = value / unit;
      final digits = scaled >= 1000 ? 1 : 2;
      final scale = digits == 1 ? 10 : 100;
      final rounded = (scaled * scale).roundToDouble() / scale;
      return '${rounded.toStringAsFixed(digits)}${_tr(suffix)}';
    }
    return value.toStringAsFixed(value == value.truncateToDouble() ? 0 : 2);
  }

  bool get _showQuoteHeader =>
      widget.showQuoteHeader && _hasSymbol && _symbolIssue == null;

  // The detail panel covers the chart without replacing it. The selected
  // period, zoom and scroll position survive both opening and closing it.
  Widget _withQuoteHeader(Widget body) {
    if (!_showQuoteHeader) return body;
    final quote = _snapshot;
    final status = _referenceLabel(quote) ??
        (_market == TencentMarket.mainland &&
                const ['D', 'S'].contains(quote?.status)
            ? '历史报价'
            : null);
    final current = status == null ? quote : null;
    final prior = current != null && _orderBook?.quoteTime == current.time
        ? _orderBook?.previousClose
        : null;
    final delta = current?.change ??
        (current?.last != null && prior != null
            ? current!.last! - prior
            : null);
    final rate = current?.changePercent ??
        (delta != null && prior != null ? delta / prior * 100 : null);
    final open = _quoteDetailsOpen && current != null;
    void toggle() => _updateControls(() => _quoteDetailsOpen = !open);

    return Column(children: [
      Semantics(
        label: _tr(open ? '收起行情数据' : '报价'),
        child: Directionality(
            textDirection: TextDirection.ltr,
            child: StockQuoteHeader(
              price: status == null ? _headerPrice(current?.last) : _tr(status),
              change: delta == 0 && rate != null && rate != 0
                  ? '--'
                  : _headerPrice(delta),
              percent: _fixedQuote(rate, percent: true),
              direction: rate == null || rate == 0 ? delta : rate,
              fields: _headerFields(current, prior),
              onTap: current == null ? null : toggle,
            )),
      ),
      Expanded(
          child: Stack(fit: StackFit.expand, children: [
        Column(children: [StockQuoteHeader.separator, Expanded(child: body)]),
        if (open) ...[
          ModalBarrier(
              color: const Color(0x7f000000),
              onDismiss: toggle,
              semanticsLabel: _tr('收起行情数据')),
          Align(
              alignment: Alignment.topCenter,
              child: _quoteDetails(current, prior)),
        ],
      ])),
    ]);
  }

  String _headerPrice(double? price) {
    if (price == null || !price.isFinite) return '--';
    final precision = _isHkIndex
        ? 2
        : _usesStockMinute
            ? max(3, _priceDecimals)
            : _priceDecimals;
    return (price == 0 ? 0.0 : price).toStringAsFixed(precision);
  }

  List<_QuoteField> _headerFields(TencentSnapshot? quote, double? prior) {
    _QuoteField field(String label, String value, [num? direction]) =>
        _field(_tr(label), value, direction);
    _QuoteField price(String label, double? value) => field(
        label,
        _headerPrice(value),
        value != null && prior != null ? value - prior : null);
    final high = price('高', quote?.high);
    final low = price('低', quote?.low);
    final open = price('开', quote?.open);
    final volume = field(
        '量',
        _compactQuote(
            _isHkIndex || !hasTencentVolume(_symbol) ? null : quote?.volume));
    final amount = field('额', _compactQuote(quote?.turnoverAmount));
    final turnover =
        field('换', _fixedQuote(quote?.turnoverPercent, percent: true));
    final amplitude =
        field('振幅', _fixedQuote(quote?.amplitudePercent, percent: true));
    final cap = field('市值', _compactQuote(quote?.marketCap));
    final previous = field('昨收', _headerPrice(prior));
    if (isTencentOverseasIndex(_symbol) && !_isHkIndex) {
      return [high, low, open, volume];
    }
    if (isTencentMainlandIndex(_symbol) ||
        _isHkIndex ||
        isTencentBond(_symbol) ||
        isTencentBondRepo(_symbol)) {
      return [
        high,
        low,
        open,
        _isHkIndex ? amplitude : turnover,
        volume,
        amount
      ];
    }
    if (!_market.hasHistory) {
      return [high, low, open, previous, volume, amplitude];
    }
    if (_symbol.startsWith('sh5') ||
        _symbol.startsWith('sz15') ||
        _symbol.startsWith('sz16') ||
        _symbol.startsWith('sz18')) {
      final premium = quote?.fundValue?.premium;
      return [
        high,
        low,
        open,
        cap,
        field('溢价', _fixedQuote(premium, percent: true), premium),
        amplitude,
        volume,
        turnover,
        amount
      ];
    }
    final ratio = quote?.volumeRatio;
    return [
      high,
      low,
      open,
      if (_usesStockMinute) ...[
        previous,
        cap
      ] else ...[
        cap,
        field('流通', _compactQuote(quote?.floatMarketCap))
      ],
      field(quote?.peTtm == null ? '市盈' : '市盈TTM',
          _fixedQuote(quote?.peTtm ?? quote?.peRatio)),
      field('量比', _fixedQuote(ratio), ratio == null ? null : ratio - 1),
      turnover,
      amount,
    ];
  }
}
