part of 'tencent_stock_chart_page.dart';

// Present the same chart and data in the overlay. Rotate only the chart
// surface so a host app's device orientation preferences remain untouched.
extension _ChartOverlay on _TencentStockChartPageState {
  Widget _inWideFrame(Widget body, double width, double height) {
    final surface =
        Material(key: _surfaceKey, color: Colors.white, child: body);
    return OverlayPortal(
      controller: _wide,
      overlayChildBuilder: (context) => Positioned.fill(
        child: Material(
          color: Colors.white,
          child: SafeArea(child: LayoutBuilder(builder: (context, box) {
            final rotate = box.maxWidth < box.maxHeight;
            final padding =
                MediaQueryData.fromView(View.of(context)).viewPadding;
            // In portrait the notch becomes a side inset. Balance the other
            // side and leave a small touch margin under the period controls.
            final trailing =
                rotate ? max(0.0, padding.top - padding.bottom) : 0.0;
            final bottom = rotate ? min(21.0, padding.bottom) : 0.0;
            return RotatedBox(
              quarterTurns: rotate ? 1 : 0,
              child: Padding(
                padding: EdgeInsets.only(right: trailing, bottom: bottom),
                child: LayoutBuilder(builder: (context, bounds) {
                  final size = bounds.biggest;
                  // Menus and indicator sheets opened inside the chart use
                  // this overlay's local coordinates, including after rotation.
                  return MediaQuery(
                    data: MediaQuery.of(context).copyWith(size: size),
                    child: Navigator(
                      pages: [
                        MaterialPage<void>(
                            child: Material(
                          color: Colors.white,
                          child: _wideLayout(size, surface),
                        )),
                      ],
                      onDidRemovePage: (_) {},
                    ),
                  );
                }),
              ),
            );
          })),
        ),
      ),
      child: SizedBox(
          width: width,
          height: height +
              (_showQuoteHeader ? StockQuoteHeader.heightWithSeparator : 0),
          child: _wide.isShowing ? null : _withQuoteHeader(surface)),
    );
  }

  Widget _plotControls(Widget plot, {bool depth = false}) {
    if (!_embedded) return plot;
    final visible = depth && _enabled(_ChartOption.depth);
    return LayoutBuilder(builder: (context, box) {
      if (box.maxHeight < 150 || box.maxWidth < 170) return plot;
      return Stack(fit: StackFit.expand, children: [
        plot,
        if (!_wide.isShowing)
          Positioned(
              right: 3,
              bottom: 3,
              child: IconButton(
                tooltip: _tr('横屏查看'),
                padding: EdgeInsets.zero,
                constraints:
                    const BoxConstraints.tightFor(width: 34, height: 34),
                onPressed: _openWide,
                icon: const CircleAvatar(
                    radius: 12,
                    backgroundColor: Color(0xecececec),
                    child:
                        Icon(Icons.fullscreen, size: 19, color: _marketLabel)),
              )),
        if (depth)
          Positioned(
            right: 0,
            top: box.maxHeight * (_twoStudies ? .42 : .54) - 20,
            child: Semantics(
                button: true,
                label: visible ? _tr('收起右栏') : _tr('展开右栏'),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _toggleChartOption(_ChartOption.depth),
                  child: Container(
                      alignment: Alignment.centerRight,
                      width: 24,
                      height: 40,
                      child: Container(
                        decoration: const BoxDecoration(
                            color: Color(0xcce9e9e9),
                            borderRadius: BorderRadius.horizontal(
                                left: Radius.circular(3))),
                        height: 32,
                        width: 15,
                        child: Icon(
                            visible ? Icons.arrow_right : Icons.arrow_left,
                            size: 15,
                            color: _marketLabel),
                      )),
                )),
          ),
      ]);
    });
  }
}

extension _WideQuotes on _TencentStockChartPageState {
  Widget _wideLayout(Size size, Widget chart) {
    final canList = size.width >= 640 && size.height >= 260;
    final showList = canList && _wideListVisible;
    final quote = _snapshot;
    final name = quote == null || quote.name.isEmpty ? _symbol : quote.name;
    final code = quote?.code ?? _symbol;
    final change = _change(quote);
    final previous = _orderBook?.previousClose;
    final last = quote?.last;
    final price =
        quote == null ? '—' : _priceNotice(quote) ?? _quotePrice(last);
    final ink = last == null || _referenceLabel(quote) != null
        ? _marketInk
        : _quoteInk(last, previous);
    final height = size.height >= 270 ? 45.0 : 36.0;
    final toggle = IconButton(
      tooltip: showList ? _tr('收起列表') : _tr('展开列表'),
      color: _marketLabel,
      onPressed: () => _updateControls(() => _wideListVisible = !showList),
      icon: Icon(showList ? Icons.menu_open : Icons.menu, size: 21),
    );
    Widget pair(String above, String below,
            {bool numeric = false, bool compact = false}) =>
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: numeric ? Alignment.centerRight : Alignment.centerLeft,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment:
                numeric ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              Text(above,
                  style: numeric
                      ? _panelNumber.copyWith(
                          color: ink, fontSize: compact ? 15 : 21)
                      : const TextStyle(color: _marketInk, fontSize: 15)),
              if (below.isNotEmpty)
                Text(below,
                    style: numeric
                        ? _panelNumber.copyWith(
                            color: ink, fontSize: compact ? 12 : 14)
                        : const TextStyle(
                            color: Color(0xFF888888), fontSize: 13)),
            ],
          ),
        );
    return Row(children: [
      if (showList) ...[
        SizedBox(
          width: min(145.0, size.width * .2),
          child: Column(children: [
            SizedBox(
                height: height,
                child: Row(children: [
                  toggle,
                  Expanded(
                      child: Center(
                          child: Text(_tr('当前列表'),
                              style: const TextStyle(
                                  color: _marketInk, fontSize: 14)))),
                ])),
            const Divider(height: 1, thickness: .5, color: Color(0xFFE8E8E8)),
            ColoredBox(
              color: const Color(0xFFF7F7F7),
              child: InkWell(
                onTap: () => _selectWidePeriod(_Feed.minute),
                child: SizedBox(
                  height: 55,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(children: [
                      Expanded(flex: 3, child: pair(name, code)),
                      const SizedBox(width: 4),
                      Expanded(
                          flex: 2,
                          child: pair(
                              change.percent.replaceFirst('+', ''), price,
                              numeric: true, compact: true)),
                    ]),
                  ),
                ),
              ),
            ),
          ]),
        ),
        const VerticalDivider(
            width: .5, thickness: .5, color: Color(0xFFE8E8E8)),
      ],
      Expanded(
          child: Column(children: [
        SizedBox(
            height: height,
            child: Row(children: [
              if (canList && !showList) toggle,
              const SizedBox(width: 7),
              Expanded(flex: 4, child: pair(name, code)),
              Expanded(
                  flex: 3,
                  child: pair(price, change.detail.replaceAll('+', ''),
                      numeric: true)),
              if (size.width >= 470) ...[
                const SizedBox(width: 12),
                Expanded(flex: 10, child: _wideQuoteFields(quote, previous)),
              ],
              const SizedBox(width: 8),
              IconButton(
                tooltip: _tr('退出全屏'),
                onPressed: _closeWide,
                icon: const Icon(Icons.screen_rotation_outlined,
                    color: _marketLabel, size: 21),
              ),
            ])),
        Expanded(child: CandlestickWideScope(child: chart)),
        SizedBox(height: size.height >= 270 ? 40 : 32, child: _widePeriods()),
      ])),
    ]);
  }

  Widget _wideQuoteFields(TencentSnapshot? quote, double? previous) {
    final point = _visibleIntraday.lastOrNull;
    final minute = point is TencentMinutePoint &&
            quote != null &&
            DateUtils.isSameDay(point.time, quote.time)
        ? point
        : null;
    String amount(double? number) {
      if (number == null) return '—';
      if (_tr.isCjk && number >= 1e8) {
        return '${(number / 1e8).toStringAsFixed(2)}${_tr('亿')}';
      }
      return _formatVolumeCompact(number, _tr);
    }

    Widget item(String label, double? value, {bool total = false}) => Expanded(
          child: Row(children: [
            Text(_tr(label),
                style: const TextStyle(color: _marketLabel, fontSize: 14)),
            const SizedBox(width: 3),
            Expanded(
                child: FittedBox(
              alignment: Alignment.centerRight,
              fit: BoxFit.scaleDown,
              child: Text(total ? amount(value) : _quotePrice(value),
                  style: _panelNumber.copyWith(
                      color: total || value == null
                          ? _marketInk
                          : _quoteInk(value, previous))),
            )),
            const SizedBox(width: 9),
          ]),
        );
    return FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox(
          width: _lotReadout ? 286 : 192,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              item('高', quote?.high),
              item('开', quote?.open),
              if (_lotReadout) item('量', minute?.cumulativeVolume, total: true),
            ]),
            Row(children: [
              item('低', quote?.low),
              item('昨', previous),
              if (_lotReadout)
                item('额', minute?.cumulativeTurnover, total: true),
            ]),
          ]),
        ));
  }

  void _selectWidePeriod(_Feed period, {int? minutes}) {
    final index = _tabs.indexWhere((entry) => entry.feed == period);
    if (index < 0) return;
    _updateControls(() {
      _minutePeriod = minutes;
      _intradayFocusIndex = _fiveDayFocusIndex = null;
    });
    if (minutes == null) _tabController.animateTo(index);
  }

  Widget _widePeriods() {
    final active = _visibleFeed;
    final candles =
        _TencentStockChartPageState._periodCounts.containsKey(active);
    final bar =
        candles && _minutePeriod == null ? _candles(active).lastOrNull : null;
    final options = _chartOptions(bar is TencentCandle ? bar.quoteTime : null);
    Widget choice(String label, _Feed period, {int? minutes}) {
      final selected = minutes == null
          ? _minutePeriod == null && period == active
          : _minutePeriod == minutes;
      return Semantics(
          button: true,
          selected: selected,
          child: InkWell(
            onTap: () => _selectWidePeriod(period, minutes: minutes),
            child: SizedBox(
              width: minutes == 120 ? 58 : 52,
              child: Stack(alignment: Alignment.center, children: [
                FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(label,
                        style: TextStyle(
                            fontSize: 15,
                            color: selected ? _marketInk : _marketLabel,
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.normal))),
                if (selected)
                  Positioned(
                      bottom: 3,
                      child: Container(
                          width: 12,
                          height: 3,
                          decoration: BoxDecoration(
                              color: const Color(0xFFFF2838),
                              borderRadius: BorderRadius.circular(2)))),
              ]),
            ),
          ));
    }

    return Row(children: [
      Expanded(
          child: ListView(
        padding: EdgeInsets.zero,
        scrollDirection: Axis.horizontal,
        children: [
          for (final period in [
            _Feed.minute,
            _Feed.fiveDay,
            _Feed.day,
            _Feed.week,
            _Feed.month
          ])
            for (final tab in _tabs.where((entry) => entry.feed == period))
              choice(_tr(tab.label), period),
          if (supportsTencentMinuteCandles(_symbol))
            for (final minutes in const [120, 60, 30, 15, 5, 1])
              choice(_tr('{0}分', [minutes]), _Feed.minute, minutes: minutes),
        ],
      )),
      IconButton(
        tooltip: _tr('刷新行情'),
        icon: const Icon(Icons.refresh, size: 18, color: _marketLabel),
        onPressed: !_hasSymbol
            ? null
            : () {
                if (_minutePeriod != null) {
                  _updateControls(() => _minuteRefresh++);
                } else if (candles) {
                  _loadCandles(active);
                } else {
                  _refreshIntradayOnly();
                }
              },
      ),
      if (options.isNotEmpty)
        SizedBox(width: 40, child: _settingsButton(options)),
    ]);
  }

  Widget _wideIntraday(
      List<LinePoint> data, List<_OrderLevelRow> book, double? previous) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(3.5, 0, 8, 0),
      child: LayoutBuilder(builder: (context, constraints) {
        final depth = _showRightPanel && _enabled(_ChartOption.depth);
        return Row(children: [
          Expanded(
              child: Column(children: [
            if (constraints.maxHeight >= 100)
              SizedBox(
                  height: 30,
                  child: Center(
                      child: _intradayLegend(
                          data, previous, _intradayFocusIndex))),
            Expanded(
                child: _plotControls(_linePlot(data, previous),
                    depth: _showRightPanel)),
          ])),
          if (depth) ...[
            const SizedBox(width: 3),
            Container(
              margin: const EdgeInsets.only(top: 4),
              width: min(118, constraints.maxWidth * .32),
              decoration: BoxDecoration(
                  border: Border.all(
                      color:
                          _TencentStockChartPageState._embeddedTheme.gridColor,
                      width: .5)),
              child: _wideMarket(book, previous),
            ),
          ],
        ]);
      }),
    );
  }

  Widget _wideMarket(List<_OrderLevelRow> book, double? previous) {
    final expanded = _intradayDetailsExpanded;
    final selected = expanded
        ? 1
        : _intradayRightTab == 0
            ? 0
            : 2;
    final batch = _currentTrades;
    final details = _tradeDetailsBatch ?? batch;
    final trades = batch?.trades ?? const <TencentTrade>[];
    final wide = book.any((level) => level.priceText.length >= 8) ||
        trades.take(4).any((trade) => trade.priceText.length >= 8);
    Widget tab(int index, String label) => Expanded(
            child: InkWell(
          onTap: () {
            if (expanded != (index == 1)) _toggleTradeDetails();
            if (index != 1) _setIntradayRightTab(index == 0 ? 0 : 1);
          },
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 1.5, vertical: 3),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected == index
                  ? const Color(0xFFFFF5F4)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(2),
            ),
            child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(label,
                    style: TextStyle(
                        color: selected == index
                            ? const Color(0xFFF93C31)
                            : _marketLabel,
                        fontWeight: selected == index
                            ? FontWeight.w600
                            : FontWeight.normal,
                        fontSize: 13))),
          ),
        ));
    return Column(children: [
      SizedBox(
          height: 25,
          child: Row(children: [
            tab(0, _tr('五档')),
            tab(1, _tr('明细')),
            tab(2, _tr('成交')),
          ])),
      if (expanded && _hasNewTrades)
        InkWell(
            onTap: _jumpToLatestTrades,
            child: Text(_tr('回到最新'),
                style: const TextStyle(color: _bidRed, fontSize: 12))),
      Expanded(child: LayoutBuilder(builder: (context, box) {
        if (expanded) {
          return _buildExpandedTrades(
              details?.trades ?? const [], details?.date,
              referencePrice: previous,
              widePrice: wide,
              isLoading: _isLoadingTradeDetails,
              hasMore: _hasMoreTradeDetails,
              loadFailed: _tradeDetailsLoadFailed);
        }
        if (selected == 0 && book.isEmpty) return _buildPanelEmpty('暂无五档数据');
        if (selected == 2 && trades.isEmpty) return _buildPanelEmpty('暂无成交数据');
        return ListView(
          primary: false,
          padding: EdgeInsets.zero,
          key: ValueKey(selected),
          children: selected == 0
              ? _depthRows(book, book, previous, wide,
                  ((box.maxHeight - 6) / 10).clamp(20.0, 32.0))
              : [_recentStats(trades, box.maxHeight)],
        );
      })),
    ]);
  }
}
