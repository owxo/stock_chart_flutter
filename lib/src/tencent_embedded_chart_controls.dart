part of 'tencent_stock_chart_page.dart';

enum _ChartOption {
  volume,
  average,
  depth,
  quoteTime,
  afterHours,
  groupMinutes,
  fullscreen
}

extension _EmbeddedControls on _TencentStockChartPageState {
  Map<_ChartOption, String> _chartOptions(DateTime? stamp) {
    final active = _visibleFeed;
    final candle = _minutePeriod != null ||
        _TencentStockChartPageState._periodCounts.containsKey(active);
    return <_ChartOption, String>{
      if (hasTencentVolume(_symbol))
        _ChartOption.volume: _isHkIndex ? '成交额' : '成交量',
      if (!candle &&
          !isTencentMainlandIndex(_symbol) &&
          !isTencentOverseasIndex(_symbol))
        _ChartOption.average: '均价线',
      if (!candle && active == _Feed.minute && _regularMinutes != null)
        _ChartOption.afterHours:
            _market == TencentMarket.mainland ? '显示盘后时段' : '显示重复报价时段',
      if (_canGroupMinutes && active == _Feed.fiveDay)
        _ChartOption.groupMinutes: '常规时段五分钟汇总',
      if (!candle && active == _Feed.minute && _showRightPanel)
        _ChartOption.depth: _minutePanelMarket
            ? '盘口与分时明细'
            : _market == TencentMarket.us
                ? '明细与成交'
                : '五档与成交',
      if (stamp != null) _ChartOption.quoteTime: 'K线报价时间',
    };
  }

  Widget _settingsButton(Map<_ChartOption, String> options) =>
      PopupMenuButton<_ChartOption>(
        tooltip: _tr('图表设置'),
        position: PopupMenuPosition.under,
        itemBuilder: (_) => [
          for (final option in options.entries)
            CheckedPopupMenuItem(
              checked: !_hiddenOptions.contains(option.key),
              value: option.key,
              child: Text(_tr(option.value)),
            ),
          if (!_wide.isShowing)
            PopupMenuItem(
                value: _ChartOption.fullscreen, child: Text(_tr('横屏查看'))),
        ],
        onSelected: _toggleChartOption,
        child: const Center(
          child: CustomPaint(size: Size.square(18), painter: _SettingsGlyph()),
        ),
      );

  Widget _embeddedTabs(DateTime? stamp) {
    if (_wide.isShowing) return const SizedBox.shrink();
    final active = _visibleFeed;
    final candle = _minutePeriod != null ||
        _TencentStockChartPageState._periodCounts.containsKey(active);
    final lastTime = candle
        ? stamp
        : (active == _Feed.fiveDay ? _visibleFiveDay : _visibleIntraday)
            .lastOrNull
            ?.time;
    final options = _chartOptions(stamp);
    const label = TextStyle(
        fontSize: 14, color: _marketLabel, letterSpacing: 0, height: 1.2);
    final cjk = _tr.isCjk;
    // Leave a gap between longer words without shrinking every tab to fit
    // "Intraday". The CJK controls retain their equal widths.
    int periodFlex(_Feed feed) => cjk
        ? 58
        : switch (feed) {
            _Feed.minute || _Feed.month => 66,
            _Feed.week => 62,
            _Feed.fiveDay => 44,
            _ => 52,
          };

    Widget periodLabel(int i) {
      final selected = _minutePeriod == null && _tabController.index == i;
      final session = i == 0 && selected && _extendedQuote != null;
      final text = Text(_tr(session ? '盘中' : _tabs[i].label),
          style: selected
              ? label.copyWith(fontWeight: FontWeight.w700, color: _marketInk)
              : label.copyWith(letterSpacing: cjk ? .85 : 0));
      return session ? _usSessionMenu(text) : text;
    }

    return SizedBox(
      height: 36,
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < _tabs.length; i++)
          Expanded(
            flex: periodFlex(_tabs[i].feed),
            child: Semantics(
              selected: _minutePeriod == null && _tabController.index == i,
              button: true,
              child: InkWell(
                onTap: () {
                  if (_periodsOpen || _minutePeriod != null) {
                    _updateControls(() {
                      _periodsOpen = false;
                      _minutePeriod = null;
                    });
                  }
                  _tabController.animateTo(i);
                },
                child: Stack(alignment: Alignment.center, children: [
                  Padding(
                      padding: !cjk
                          ? const EdgeInsets.fromLTRB(4, 1.3, 4, 0)
                          : const EdgeInsets.only(top: 1.3),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: periodLabel(i),
                      )),
                  if (_minutePeriod == null && _tabController.index == i)
                    Positioned(
                      bottom: 0,
                      child: Container(
                        width: 12,
                        height: 3,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(2),
                          color: const Color(0xFFF93C31),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
          ),
        Expanded(
          flex: 58,
          child: supportsTencentMinuteCandles(_symbol)
              ? InkWell(
                  onTap: () =>
                      _updateControls(() => _periodsOpen = !_periodsOpen),
                  child: Stack(alignment: Alignment.center, children: [
                    FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Text(
                              _minutePeriod != null && !_periodsOpen
                                  ? _tr('{0}分', [_minutePeriod])
                                  : _tr('更多'),
                              style: _minutePeriod == null
                                  ? label
                                  : label.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: _marketInk)),
                          Icon(
                              _periodsOpen
                                  ? Icons.arrow_drop_up
                                  : Icons.arrow_drop_down,
                              size: 16,
                              color: _marketLabel)
                        ])),
                    if (_minutePeriod != null)
                      Positioned(
                          bottom: 0,
                          child: Container(
                              width: 12,
                              height: 3,
                              decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(2),
                                  color: const Color(0xfff93c31)))),
                  ]))
              : PopupMenuButton<_Feed>(
                  tooltip: _tr('行情信息与刷新'),
                  position: PopupMenuPosition.under,
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      enabled: false,
                      child: Text(lastTime == null
                          ? _tr('暂无报价时间')
                          : _tr(candle ? 'K线报价 {0}' : '分时截至 {0}', [
                              lastTime
                                  .toIso8601String()
                                  .substring(0, 19)
                                  .replaceFirst('T', ' ')
                            ])),
                    ),
                    PopupMenuItem(
                      enabled: _hasSymbol,
                      value: active,
                      child: Text(_tr('刷新行情')),
                    ),
                  ],
                  onSelected: (feed) {
                    if (feed != _visibleFeed || !_hasSymbol) return;
                    if (candle) {
                      _loadCandles(feed);
                    } else {
                      _refreshIntradayOnly();
                    }
                  },
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(children: [
                        Text(_tr('更多'), style: label),
                        const Icon(Icons.arrow_drop_down,
                            size: 16, color: _marketLabel),
                      ]),
                    ),
                  ),
                ),
        ),
        if (options.isNotEmpty)
          Expanded(
            flex: 40,
            child: _settingsButton(options),
          ),
      ]),
    );
  }
}

class _SettingsGlyph extends CustomPainter {
  const _SettingsGlyph();

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = _marketLabel
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 1.25;
    final center = size.center(Offset.zero);
    final hexagon = Path()
      ..addPolygon([
        for (var i = 0; i < 6; i++)
          center + Offset.fromDirection(i * pi / 3, size.shortestSide / 2 - .8),
      ], true);
    canvas.drawPath(hexagon, pen);
    canvas.drawCircle(center, 2.35, pen);
  }

  @override
  bool shouldRepaint(_SettingsGlyph oldDelegate) => false;
}
