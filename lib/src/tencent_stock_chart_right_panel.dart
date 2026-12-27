part of 'tencent_stock_chart_page.dart';

// Stop at the loaded page boundary. A bouncing list can still be returning
// from overscroll when an older page arrives and moves that boundary.
class _TradeListPhysics extends ClampingScrollPhysics {
  const _TradeListPhysics(this.readingOffset, {super.parent});

  final double Function() readingOffset;

  @override
  _TradeListPhysics applyTo(ScrollPhysics? ancestor) =>
      _TradeListPhysics(readingOffset, parent: buildParent(ancestor));

  @override
  double adjustPositionForNewDimensions({
    required ScrollMetrics oldPosition,
    required ScrollMetrics newPosition,
    required bool isScrolling,
    required double velocity,
  }) {
    // A larger viewport may temporarily clamp the last visible row. Layout
    // corrections leave the controller's remembered reading offset intact.
    final target = readingOffset();
    if (!isScrolling &&
        newPosition.viewportDimension < oldPosition.viewportDimension &&
        target > newPosition.pixels) {
      return target
          .clamp(newPosition.minScrollExtent, newPosition.maxScrollExtent)
          .toDouble();
    }
    return super.adjustPositionForNewDimensions(
      oldPosition: oldPosition,
      newPosition: newPosition,
      isScrolling: isScrolling,
      velocity: velocity,
    );
  }
}

extension _TencentStockChartRightPanel on _TencentStockChartPageState {
  static const _panelTheme = _TencentStockChartPageState._chartTheme;

  Widget _buildIntradayRightPanel({
    required List<_OrderLevelRow> orderBook,
    required List<TencentTrade> trades,
    required double? referencePrice,
    required List<TencentTrade> detailsTrades,
    required DateTime? detailsDate,
    required bool isLoadingDetails,
    required bool hasMoreDetails,
    required bool detailsLoadFailed,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Give long prices room without shrinking the volume column for
        // ordinary listings. Keep headers and rows on the same grid.
        final widePrice = constraints.maxWidth < 180 &&
            (orderBook.any((level) => level.priceText.length >= 8) ||
                trades.take(4).any((trade) => trade.priceText.length >= 8) ||
                (detailsTrades.firstOrNull?.priceText.length ?? 0) >= 8);
        if (_embedded) {
          return _embeddedMarketPanel(
            constraints.maxHeight,
            orderBook,
            trades,
            referencePrice,
            widePrice: widePrice,
            details: _intradayDetailsExpanded
                ? KeyedSubtree(
                    key: ValueKey(detailsDate),
                    child: _buildExpandedTrades(
                      detailsTrades,
                      detailsDate,
                      widePrice: widePrice,
                      referencePrice: referencePrice,
                      isLoading: isLoadingDetails,
                      hasMore: hasMoreDetails,
                      loadFailed: detailsLoadFailed,
                    ),
                  )
                : null,
          );
        }
        if (_intradayDetailsExpanded) {
          final toggle = _buildDetailsToggle(expanded: true);
          if (constraints.maxHeight < 40) return toggle;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: toggle),
                  if (_hasNewTrades)
                    SizedBox(
                      height: 36,
                      child: TextButton(
                        onPressed: _jumpToLatestTrades,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          minimumSize: const Size(48, 36),
                        ),
                        child: Text(_tr('回到最新'),
                            style: const TextStyle(fontSize: 11)),
                      ),
                    ),
                ],
              ),
              Expanded(
                child: KeyedSubtree(
                  key: ValueKey(detailsDate),
                  child: _buildExpandedTrades(
                    detailsTrades,
                    detailsDate,
                    widePrice: widePrice,
                    isLoading: isLoadingDetails,
                    hasMore: hasMoreDetails,
                    loadFailed: detailsLoadFailed,
                  ),
                ),
              ),
            ],
          );
        }

        final content = _buildCompactMarketList(
          orderBook,
          trades,
          referencePrice,
          widePrice: widePrice,
        );
        if (constraints.maxHeight < 40) return content;

        return Column(
          children: [
            SizedBox(
              height: 32,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                      child: _buildPanelTab(
                          0, _market == TencentMarket.us ? '盘口' : '五档')),
                  Expanded(child: _buildPanelTab(1, '成交')),
                ],
              ),
            ),
            Expanded(child: content),
          ],
        );
      },
    );
  }

  Widget _buildPanelTab(int index, String label) {
    final selected = _intradayRightTab == index;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: () => _setIntradayRightTab(index),
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color:
                    selected ? _panelTheme.bullColor : const Color(0xFFE6EBF2),
                width: selected ? 2 : 1,
              ),
            ),
          ),
          child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                _tr(label),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color:
                      selected ? _panelTheme.bullColor : _panelTheme.textColor,
                ),
              )),
        ),
      ),
    );
  }

  Widget _buildCompactMarketList(
    List<_OrderLevelRow> orderBook,
    List<TencentTrade> trades,
    double? referencePrice, {
    required bool widePrice,
  }) {
    return ListView(
      key: PageStorageKey(('tencent-market', _symbol, _intradayRightTab)),
      padding: EdgeInsets.zero,
      children: [
        if (_intradayRightTab == 0)
          if (orderBook.isEmpty)
            SizedBox(
                height: 48,
                child: _buildPanelEmpty(
                    _market == TencentMarket.us ? '暂无盘口数据' : '暂无五档数据'))
          else ...[
            _buildMarketHeader('档位', widePrice: widePrice),
            for (final row in orderBook)
              if (row.quote case final quote?)
                _buildMarketRow(
                  row.label(_tr),
                  quote.priceText,
                  _formatPanelVolume(quote.volume),
                  widePrice: widePrice,
                  priceColor: _priceColor(quote.price, referencePrice),
                ),
          ],
        _buildDetailsToggle(expanded: false),
        if (trades.isEmpty)
          SizedBox(height: 42, child: _buildPanelEmpty('暂无成交数据'))
        else ...[
          _buildMarketHeader('时间', widePrice: widePrice),
          for (final row in trades.take(4))
            _buildTradeRow(row, widePrice: widePrice),
        ],
      ],
    );
  }

  Widget _buildDetailsToggle({required bool expanded}) {
    return Tooltip(
      message: _tr(expanded ? '收起成交明细' : '展开成交明细'),
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: _toggleTradeDetails,
          child: Container(
            alignment: Alignment.center,
            height: 36,
            decoration: const BoxDecoration(
              color: Color(0xFFF7F9FC),
              border: Border(bottom: BorderSide(color: Color(0xFFE6EBF2))),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _tr('明细'),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF394755),
                    ),
                  ),
                  const SizedBox(width: 3),
                  Icon(
                    expanded
                        ? Icons.keyboard_arrow_down_rounded
                        : Icons.keyboard_arrow_up_rounded,
                    size: 16,
                    color: _panelTheme.textColor,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildExpandedTrades(
    List<TencentTrade> trades,
    DateTime? tradeDate, {
    double? referencePrice,
    required bool widePrice,
    required bool isLoading,
    required bool hasMore,
    required bool loadFailed,
  }) {
    // Keep the same extent when a load/retry button changes into a progress
    // label, even if a fling has already reached the end of this page.
    final Widget? action;
    if (isLoading) {
      action = _buildPanelEmpty('正在加载明细…');
    } else if (loadFailed) {
      action = TextButton(onPressed: _loadTradeDetails, child: Text(_tr('重试')));
    } else if (hasMore) {
      action = TextButton(
        onPressed: _loadTradeDetails,
        child: Text(_tr('加载更多')),
      );
    } else {
      action = null;
    }
    final footer = action == null
        ? null
        : SizedBox(height: kMinInteractiveDimension, child: action);

    if (trades.isEmpty) {
      return footer == null
          ? _buildPanelEmpty('暂无成交数据')
          : Center(child: footer);
    }

    final notice =
        footer == null ? _tradeVolumeNotice(trades, tradeDate) : null;
    final headers = [
      if (notice != null)
        ColoredBox(
          color: const Color(0xFFFFF6E6),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
            child: Text(notice,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11, color: Color(0xFF895000))),
          ),
        ),
      if (!_embedded) _buildMarketHeader('时间', widePrice: widePrice),
    ];
    return ListView.builder(
      key: const ValueKey('tencent-expanded-trades'),
      controller: _tradeDetailsScroll,
      // Both modes keep the newest record at offset zero. Older pages
      // extend the opposite edge without changing the reading position.
      reverse: _embedded,
      physics: _TradeListPhysics(() => _tradeReadingOffset),
      padding: EdgeInsets.zero,
      itemCount: headers.length + trades.length + (footer == null ? 0 : 1),
      itemBuilder: (context, index) {
        if (_embedded) {
          if (index < trades.length) {
            return _embeddedTrade(trades[index], referencePrice, widePrice);
          }
          return footer ?? headers.single;
        }
        if (index < headers.length) return headers[index];
        final tradeIndex = index - headers.length;
        return tradeIndex < trades.length
            ? _buildTradeRow(trades[tradeIndex], widePrice: widePrice)
            : footer!;
      },
    );
  }

  // An intraday quote and the last print can be from different polls. Only
  // compare a complete tape with a matching end-of-session volume counter.
  String? _tradeVolumeNotice(List<TencentTrade> trades, DateTime? date) {
    if (_market != TencentMarket.us ||
        date == null ||
        _hasNewTrades ||
        _failed.contains(_Feed.trades) ||
        _failed.contains(_Feed.minute) ||
        trades.isEmpty ||
        trades.last.sequence != 0 ||
        trades.first.sequence != trades.length - 1) {
      return null;
    }
    final quote = _snapshot;
    final volume = quote?.volume;
    final close = _visibleIntraday.lastOrNull;
    if (quote == null ||
        quote.isInactive ||
        volume == null ||
        volume <= 0 ||
        !DateUtils.isSameDay(date, quote.time) ||
        close is! TencentMinutePoint ||
        !DateUtils.isSameDay(date, close.time) ||
        close.time.hour * 60 + close.time.minute !=
            exchangeCloseMinute('us', close.time) ||
        close.cumulativeVolume != volume) {
      return null;
    }
    var sum = 0.0;
    for (var i = 0; i < trades.length; i++) {
      if (trades[i].sequence != trades.length - i - 1) return null;
      sum += trades[i].volume;
    }
    if (sum == volume) return null;
    return _tr('成交量有差异\n明细合计 {0} 股\n快照总量 {1} 股',
        [_formatPanelVolume(sum), _formatPanelVolume(volume)]);
  }

  Widget _buildTradeRow(TencentTrade row, {required bool widePrice}) {
    final Color color;
    final String? direction;
    switch (row.side) {
      case TencentTradeSide.buy:
        color = _panelTheme.bullColor;
        direction = _tr('主动买入');
      case TencentTradeSide.sell:
        color = _panelTheme.bearColor;
        direction = _tr('主动卖出');
      case TencentTradeSide.neutral:
      case TencentTradeSide.unknown:
        color = const Color(0xFF394755);
        direction = null;
    }

    return Semantics(
      label: direction,
      hint: !row.hasPrice
          ? _tr('报价精度不足，成交价不可用')
          : row.isBelowOneLot
              ? _tr('成交量不足 1 手')
              : null,
      child: _buildMarketRow(
        row.time,
        row.priceText,
        row.isBelowOneLot ? _tr('<1手') : _formatPanelVolume(row.volume),
        widePrice: widePrice,
        priceColor: row.hasPrice ? color : _panelTheme.textColor,
        volumeColor: color,
      ),
    );
  }

  Widget _buildPanelEmpty(String message) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Text(
          _tr(message),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, color: _panelTheme.textColor),
        ),
      ),
    );
  }

  Widget _buildMarketHeader(String firstColumn, {required bool widePrice}) {
    final units = _tr(_market == TencentMarket.us ? '股' : '手');
    return ColoredBox(
      color: const Color(0xFFEFF2F6),
      child: _buildMarketRow(
        _tr(firstColumn),
        _tr('价格'),
        _tr(widePrice ? '{0}数' : '量（{0}）', [units]),
        widePrice: widePrice,
        priceColor: _panelTheme.textColor,
        volumeColor: _panelTheme.textColor,
        height: 23,
      ),
    );
  }

  Widget _buildMarketRow(
    String leading,
    String price,
    String volume, {
    required bool widePrice,
    required Color priceColor,
    Color volumeColor = const Color(0xFF394755),
    double? height,
  }) {
    Widget cell(
      String value,
      Alignment alignment,
      Color color, {
      FontWeight fontWeight = FontWeight.w400,
    }) {
      return FittedBox(
        fit: BoxFit.scaleDown,
        alignment: alignment,
        child: Text(
          value,
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
            fontSize: 11,
            color: color,
            fontWeight: fontWeight,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      );
    }

    return Container(
      height: height ?? 27,
      padding: EdgeInsets.symmetric(
        horizontal: widePrice ? 3 : 7,
        vertical: 3,
      ),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFEFF2F6))),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: widePrice ? 36 : 38,
            child: cell(leading, Alignment.centerLeft, _panelTheme.textColor),
          ),
          const SizedBox(width: 3),
          Expanded(
            flex: widePrice ? 45 : 34,
            child: cell(
              price,
              Alignment.centerRight,
              priceColor,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 3),
          Expanded(
            flex: widePrice ? 19 : 32,
            child: cell(volume, Alignment.centerRight, volumeColor),
          ),
        ],
      ),
    );
  }
}

String _formatPanelVolume(double volume) => volume == volume.truncateToDouble()
    ? volume.toStringAsFixed(0)
    : volume.toString();
