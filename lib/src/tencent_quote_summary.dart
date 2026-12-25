part of 'tencent_stock_chart_page.dart';

extension _QuoteSummary on _TencentStockChartPageState {
  static const _ink = Color(0xFF162A43);
  static const _muted = Color(0xFF637286);
  static const _blue = Color(0xFF2254A5);
  static const _digits = [FontFeature.tabularFigures()];

  String _quotePrice(double? price) {
    if (price == null) return '—';
    final minimum = tencentPriceDecimals(_symbol);
    final text = price.toStringAsFixed(_priceDecimals);
    if (_priceDecimals <= minimum) return text;
    final dot = text.indexOf('.');
    if (dot < 0) return text;
    var end = text.length;
    while (end > dot + 1 + minimum && text[end - 1] == '0') {
      end--;
    }
    return text.substring(0, end == dot + 1 ? dot : end);
  }

  String? _referenceLabel(TencentSnapshot? quote) {
    if (quote == null) return null;
    if (quote.isInactive) return quote.statusLabel;
    // A stale UK opening placeholder may lack a status flag altogether.
    // Do not infer a suspension, or suppress a current zero-volume quote.
    if (_isUkStock &&
        quote.volume == 0 &&
        quote.open == null &&
        quote.high == null &&
        quote.low == null &&
        _historyNotice(quote.time) != null) {
      return '历史报价';
    }
    return null;
  }

  String _signedPercent(double rate) => rate == 0
      ? '0.00%'
      : '${rate > 0 ? '+' : ''}${rate.toStringAsFixed(_percentDigits(rate))}%';

  ({String percent, String detail, Color color}) _change(
      TencentSnapshot? quote) {
    final prior = _orderBook?.previousClose;
    final last = quote?.last;
    if (quote == null || _referenceLabel(quote) != null) {
      return (percent: '', detail: '', color: _ink);
    }
    if (last == null) {
      final rate = quote.changePercent;
      if (rate == null) return (percent: '', detail: '', color: _ink);
      final percent = _signedPercent(rate);
      return (
        percent: percent,
        detail: percent,
        color: _priceColor(rate.sign, 0)
      );
    }
    if (prior == null || prior <= 0) {
      return (percent: '', detail: '', color: _priceColor(last, null));
    }
    // Tencent may calculate the percentage before rounding both prices and
    // the absolute change. Preserve its direction without inferring a price.
    final delta = quote.change ?? (last - prior);
    final rate = quote.changePercent ?? (delta / prior * 100);
    final percent = _signedPercent(rate);
    final amount = delta == 0 && rate != 0
        ? '涨跌额精度不足'
        : '${delta > 0 ? '+' : ''}${_quotePrice(delta == 0 ? 0 : delta)}';
    final direction = rate != 0 ? rate : delta;
    return (
      percent: percent,
      detail: '$amount   $percent',
      color: _priceColor(direction.sign, 0),
    );
  }

  String _marketLabel(TencentSnapshot? quote) => [
        if (_market == TencentMarket.mainland)
          _symbol.startsWith('sh') ? '沪B' : '深B'
        else if (_isHkIndex)
          '港股指数'
        else if (isTencentUsIndex(_symbol))
          '美股指数'
        else if (isTencentUkIndex(_symbol))
          '英国指数'
        else
          _market.label,
        if (_referenceLabel(quote) case final label?)
          label
        else if (quote?.delayed == true ||
            (_market == TencentMarket.us && !isTencentUsIndex(_symbol)))
          '延迟',
      ].join(' · ');

  String _priceUnit(TencentSnapshot quote) =>
      isTencentOverseasIndex(_symbol) ? '点' : quote.currency;

  String? _priceNotice(TencentSnapshot quote) {
    if (_referenceLabel(quote) != null) return '暂无现价';
    return quote.last == null ? '报价精度不足' : null;
  }

  // Leave room for the range caption even with five-digit index levels.
  Widget _rangeValue(double price) => Flexible(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(_quotePrice(price),
              style: const TextStyle(color: _muted, fontSize: 12)),
        ),
      );

  Widget _buildMarketStrip() {
    final q = _snapshot;
    final last = q?.last;
    final change = _change(q);
    return Material(
      color: Colors.white,
      child: InkWell(
        // A new session's first trade can precede its quote. Keep the
        // close control usable while the previous snapshot is cleared.
        onTap: q == null && !_overviewOpen ? null : _toggleOverview,
        child: SizedBox(
            height: 40,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(children: [
                Text(_marketLabel(q),
                    style: const TextStyle(
                        fontSize: 12,
                        color: _blue,
                        fontWeight: FontWeight.w600)),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(q == null || q.name.isEmpty ? _symbol : q.name,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                      style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: _ink)),
                ),
                if (q != null) ...[
                  const SizedBox(width: 6),
                  Flexible(
                      flex: last == null ? 1 : 2,
                      fit: FlexFit.tight,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                                _priceNotice(q) ??
                                    '${_quotePrice(last)} ${_priceUnit(q)}   ${change.percent}',
                                style: TextStyle(
                                    color: change.color,
                                    fontFeatures: _digits,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600)),
                            if (last == null && change.percent.isNotEmpty)
                              Text(change.percent,
                                  style: TextStyle(
                                      color: change.color,
                                      fontFeatures: _digits,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600))
                            else if (_zeroVolumeReference(q.time, q.volume))
                              const Text('零成交参考价',
                                  style: TextStyle(fontSize: 11, color: _blue))
                            else if (_hkClosingReference != null)
                              const Text('收盘参考价',
                                  style: TextStyle(fontSize: 11, color: _blue))
                            else if (_usCloseNotice(_intradayLine) != null)
                              const Text('分时末价与快照不同',
                                  style: TextStyle(fontSize: 11, color: _blue))
                            else if (_distributionNotice != null)
                              const Text('当日除息',
                                  style: TextStyle(fontSize: 11, color: _blue))
                            else if (_ukQuoteUnits.length > 1)
                              const Text('计价单位有差异',
                                  style: TextStyle(fontSize: 11, color: _blue))
                            else if (_otherUkPrices.containsKey(_Feed.snapshot))
                              const Text('同一时点报价有差异',
                                  style: TextStyle(fontSize: 11, color: _blue))
                            else if (_ukDayNotice != null)
                              const Text('当日报价与日K不同',
                                  style: TextStyle(fontSize: 11, color: _blue))
                            else if (_ukPriorLabel case final label?)
                              Text(label,
                                  style: const TextStyle(
                                      fontSize: 11, color: _blue)),
                          ],
                        ),
                      )),
                ],
                if (q != null || _overviewOpen)
                  Icon(_overviewOpen ? Icons.expand_less : Icons.expand_more,
                      semanticLabel: _overviewOpen ? '收起行情' : '行情概览',
                      size: 20,
                      color: _muted),
              ]),
            )),
      ),
    );
  }

  Widget _buildQuoteOverview() {
    final quote = _snapshot;
    if (quote == null) {
      // Snapshot-only markets use the page's loading, empty or error state.
      // Only an open overview can be waiting across a session change.
      if (!_overviewOpen || _failed.contains(_visibleFeed)) {
        return const SizedBox.shrink();
      }
      return const Center(child: Text('等待本交易日报价'));
    }
    final prior = _orderBook?.previousClose;
    final last = quote.last;
    final reference = _referenceLabel(quote) != null;
    final priceNotice = _priceNotice(quote);
    final change = _change(quote);
    final unit = _candleVolumeUnit;
    final volume = quote.volume;
    final bounds = _conflictingVolumes;
    final volumeText = bounds != null
        ? '${_formatPanelVolume(bounds.low)} – ${_formatPanelVolume(bounds.high)}'
        : volume == null
            ? '—'
            : _formatPanelVolume(volume);
    final low = quote.low;
    final high = quote.high;
    // A dated single-session quote still has a valid open and prior close.
    // Its age alone does not establish that the listing is inactive.
    final historical =
        !_market.hasHistory && _historyNotice(quote.time) != null;
    final time =
        quote.time.toIso8601String().substring(0, 19).replaceFirst('T', ' ');
    final values = <(String, String)>[
      if (reference) ...[
        if (last != null) ('历史参考价', _quotePrice(last)),
      ] else ...[
        (historical ? '当日开盘' : '今开', _quotePrice(quote.open)),
        (historical ? '前收盘' : '昨收', _quotePrice(prior)),
        ('最高', _quotePrice(high)),
        ('最低', _quotePrice(low)),
        if (_showVolume) ...[
          if (_isHkIndex)
            ('成交额（万港元）', volume?.toStringAsFixed(4) ?? '—')
          else
            ('成交量（$unit）', volumeText),
        ],
      ],
      ('计价单位', _priceUnit(quote).isEmpty ? '—' : _priceUnit(quote)),
      if (!reference) ...[
        for (final level in _orderBook?.buys ?? const <TencentOrderLevel>[])
          (
            '买${level.level} · 价 / 量',
            '${level.priceText}  /  ${_formatPanelVolume(level.volume)}'
          ),
        for (final level in _orderBook?.sells ?? const <TencentOrderLevel>[])
          (
            '卖${level.level} · 价 / 量',
            '${level.priceText}  /  ${_formatPanelVolume(level.volume)}'
          ),
      ],
    ];
    return ColoredBox(
      color: const Color(0xFFF5F7FA),
      child: SingleChildScrollView(
        key: ValueKey(_symbol),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        child: Center(
            child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('${_marketLabel(quote)}  ·  ${quote.code}',
                        style: const TextStyle(
                            color: _blue,
                            fontWeight: FontWeight.w600,
                            fontSize: 13)),
                    const SizedBox(height: 6),
                    Text(quote.name,
                        style: const TextStyle(
                            color: _ink,
                            fontSize: 20,
                            fontWeight: FontWeight.w600)),
                    const SizedBox(height: 12),
                    Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 10,
                        children: [
                          Text(priceNotice ?? _quotePrice(last),
                              style: TextStyle(
                                  fontSize: priceNotice != null ? 20 : 34,
                                  fontWeight: FontWeight.w600,
                                  color: change.color,
                                  fontFeatures: _digits)),
                          if (change.detail.isNotEmpty)
                            Text(change.detail,
                                style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: change.color,
                                    fontFeatures: _digits)),
                        ]),
                    if (historical)
                      Text('历史快照 · 截至 $time',
                          style: const TextStyle(
                              color: _blue,
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                              fontFeatures: _digits))
                    else
                      Text('${reference ? '快照时间' : '行情时间'}  $time',
                          style: const TextStyle(
                              color: _muted,
                              fontSize: 12,
                              fontFeatures: _digits)),
                    if (_market == TencentMarket.hongKong &&
                        !reference &&
                        last != null &&
                        low != null &&
                        high != null &&
                        low <= high &&
                        (last < low || last > high)) ...[
                      const SizedBox(height: 8),
                      const Text('现价超出快照区间，已保留原始报价。',
                          style: TextStyle(fontSize: 12, color: _blue)),
                    ],
                    if (_ukQuoteUnits.length > 1) ...[
                      const SizedBox(height: 8),
                      Text(
                          '本次查询收到 ${_ukQuoteUnits.join('、')} 等不同计价单位，'
                          '按当前快照原值展示，未做换算。',
                          style: const TextStyle(fontSize: 12, color: _blue)),
                    ],
                    for (final notice in [
                      if (!_market.hasHistory)
                        historical ? '腾讯原始时间，未注明时区。' : '腾讯原始时间，未注明时区。行情可能延迟。',
                      if (_zeroVolumeReference(quote.time, volume))
                        '当日成交量为零，价格和涨跌幅仅供参考。',
                      _hkClosingReference,
                      _usCloseNotice(_intradayLine),
                      _distributionNotice,
                      if (_outsideQuoteRange(
                          _intradayLine.whereType<TencentMinutePoint>()))
                        '部分分时价超出快照区间，已保留原始报价。',
                      if (_isUkStock) ...[
                        if (_otherUkPrices[_Feed.snapshot] case final other?)
                          '同一时间和成交量下快照价格不同，保留首次报价 '
                              '${_quotePrice(last)}，另报 ${_quotePrice(other)} ${quote.currency}。',
                        _ukDayNotice,
                        _ukPriorNotice,
                        _ukMinuteNotice,
                        _ukClosingMoveNotice,
                      ],
                    ])
                      if (notice != null)
                        Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(notice,
                                style: const TextStyle(
                                    fontSize: 12, color: _blue))),
                    if (!reference &&
                        last != null &&
                        low != null &&
                        high != null &&
                        high > low &&
                        last >= low &&
                        last <= high) ...[
                      const SizedBox(height: 24),
                      Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _rangeValue(low),
                            const Text('日内区间',
                                style: TextStyle(color: _muted, fontSize: 12)),
                            _rangeValue(high),
                          ]),
                      SizedBox(
                          height: 20,
                          child: Stack(alignment: Alignment.center, children: [
                            Container(
                                height: 5,
                                decoration: BoxDecoration(
                                    color: const Color(0xFFE1E8F2),
                                    borderRadius: BorderRadius.circular(3))),
                            Align(
                                alignment: Alignment(
                                    2 * (last - low) / (high - low) - 1, 0),
                                child: Container(
                                    width: 12,
                                    height: 12,
                                    decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: change.color,
                                        border: Border.all(
                                            color: Colors.white, width: 1.5)))),
                          ])),
                    ],
                    const SizedBox(height: 16),
                    const Divider(height: 1, color: Color(0xFFE3E9F0)),
                    LayoutBuilder(builder: (context, box) {
                      final cols = box.maxWidth >= 486 ? 3 : 2;
                      return Wrap(children: [
                        for (final (title, value) in values)
                          SizedBox(
                              width: box.maxWidth / cols,
                              child: Padding(
                                padding:
                                    const EdgeInsets.only(top: 16, right: 8),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(title,
                                          style: const TextStyle(
                                              color: _muted, fontSize: 12)),
                                      const SizedBox(height: 4),
                                      FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(value,
                                              style: const TextStyle(
                                                  fontSize: 16,
                                                  color: _ink,
                                                  fontFeatures: _digits,
                                                  fontWeight:
                                                      FontWeight.w600))),
                                    ]),
                              )),
                      ]);
                    }),
                    if (bounds != null && !reference) ...[
                      const SizedBox(height: 16),
                      const Text('同一行情时间的成交量有差异，显示已收到的最小值和最大值。',
                          style: TextStyle(fontSize: 12, color: _blue)),
                    ],
                    if (!_market.hasHistory) ...[
                      const SizedBox(height: 24),
                      const Text('腾讯仅返回单日报价，暂无分时走势和历史 K 线。',
                          style: TextStyle(fontSize: 12, color: _muted)),
                    ],
                  ],
                )),
          ),
        )),
      ),
    );
  }
}
