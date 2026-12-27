part of 'tencent_stock_chart_page.dart';

const _depthTotalHeight = 30.0;
const _bidRed = Color(0xFFFF0000);
const _askGreen = Color(0xFF009900);
const _marketInk = Color(0xFF323232);
const _marketLabel = Color(0xFF666666);
const _missingInk = Color(0xFF999999);
const _balanceRed = Color(0xFFE73030);
// DIN Alternate is available as a system font on iOS. Keep scale-down
// fitting for wider fallback digits and instruments with long prices.
const _panelNumber = TextStyle(
  fontFamily: 'DIN Alternate',
  fontWeight: FontWeight.w700,
  fontSize: 14,
  letterSpacing: .6,
  height: 1.1,
  color: _marketInk,
  fontFeatures: [FontFeature.tabularFigures()],
);

extension _EmbeddedMarketPanel on _TencentStockChartPageState {
  String get _tradeUnit => _lotReadout ? '手' : '股';

  Widget _embeddedMarketPanel(
    double height,
    List<_OrderLevelRow> book,
    List<TencentTrade> trades,
    double? referencePrice, {
    required bool widePrice,
    required Widget? details,
  }) {
    if (_minutePanelMarket) {
      final snapshot = widget.hongKongDepth;
      Widget regular(double available) =>
          _minuteQuotePanel(available, book, referencePrice, widePrice);
      if (snapshot != null && snapshot.symbol == _symbol && height >= 155) {
        return _HongKongBook(
            key: ValueKey((_symbol, snapshot.source, snapshot.isSample)),
            tr: _tr,
            snapshot: snapshot,
            height: height,
            regular: regular);
      }
      return regular(height);
    }
    final bond = isTencentBond(_symbol);
    final us = _market == TencentMarket.us;
    final expanded = details != null;
    final showTabs = !bond &&
        height >= 82 &&
        (!expanded || book.isNotEmpty || trades.isNotEmpty);
    final tabHeight = showTabs ? (expanded ? 22.5 : 25.0) : 0.0;
    final toggleHeight = min(expanded ? 19.0 : 25.0, height);
    final bodyHeight = height - tabHeight - toggleHeight;
    // Bonds have no trade tab in portrait, even after viewing trades in landscape.
    final depth = bond || _intradayRightTab == 0;
    final preview = bodyHeight >= 20 ? trades.firstOrNull : null;
    final previewHeight = preview == null ? min(30.0, bodyHeight / 3) : 20.0;
    final available = bodyHeight - previewHeight;
    const minimumRowHeight = 21.0;
    const separator = 6.0;
    final gap = book.isNotEmpty && book.first.isBid != book.last.isBid
        ? separator
        : 0.0;
    final totals = !bond &&
        depth &&
        book.length == 10 &&
        _lotReadout &&
        available >=
            minimumRowHeight * book.length + gap + 2 * _depthTotalHeight;
    final rowsHeight = available - gap - (totals ? 2 * _depthTotalHeight : 0);
    final bookTab = us ? '明细' : '五档';
    final best = (expanded || us) && depth && bodyHeight >= 90
        ? book.where((row) => row.level == 1).toList()
        : const <_OrderLevelRow>[];
    final tape = _tradeDetailsBatch;
    final showTape = !bond &&
        expanded &&
        _market.hasTrades &&
        bodyHeight >= 90 &&
        tape != null &&
        tape.trades.isNotEmpty;

    Widget tab(int index, String name) {
      final active = _intradayRightTab == index;
      return Expanded(
          child: Semantics(
        selected: active,
        button: true,
        child: InkWell(
          onTap: () {
            if (us ? (index == 0) != expanded : expanded) _toggleTradeDetails();
            _setIntradayRightTab(index);
          },
          child: Container(
            margin: EdgeInsets.fromLTRB(3, 2, 3, expanded ? 1.5 : 4),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: active ? const Color(0xFFFFF5F4) : Colors.transparent,
              borderRadius: BorderRadius.circular(2),
            ),
            child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  _tr(name),
                  style: TextStyle(
                    color: active ? const Color(0xFFF93C31) : _marketLabel,
                    fontWeight: active ? FontWeight.w600 : FontWeight.normal,
                    fontSize: 13,
                  ),
                )),
          ),
        ),
      ));
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (showTabs)
        SizedBox(
            height: tabHeight,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [tab(0, bookTab), tab(1, '成交')],
            )),
      if (us) ...[
        if (best.isNotEmpty)
          ..._depthRows(best, book, referencePrice, widePrice, 23,
              separatorHeight: 2),
        if (depth && _hasNewTrades && bodyHeight >= 90)
          InkWell(
              onTap: _jumpToLatestTrades,
              child: Center(
                  child: Text(_tr('回到最新'),
                      style: const TextStyle(fontSize: 12, color: _bidRed)))),
        Expanded(
            child: depth
                ? details ?? _usPrints(trades, referencePrice, widePrice)
                : trades.isEmpty
                    ? _buildPanelEmpty('暂无成交数据')
                    : ListView(
                        primary: false,
                        padding: EdgeInsets.zero,
                        children: [
                            _recentStats(trades, height - tabHeight),
                          ])),
      ] else ...[
        if (!expanded)
          Expanded(
              child: ListView(
            key: PageStorageKey(('tencent-market', _symbol, depth)),
            primary: false,
            padding: EdgeInsets.zero,
            children: [
              if (depth && book.isEmpty)
                SizedBox(height: available, child: _buildPanelEmpty('暂无五档数据'))
              else if (depth)
                ..._depthRows(book, book, referencePrice, widePrice,
                    max(minimumRowHeight, rowsHeight / book.length),
                    separatorHeight: separator, totals: totals)
              else if (trades.isNotEmpty)
                _recentStats(trades, available)
            ],
          ))
        else if (!depth && trades.isNotEmpty && bodyHeight >= 150)
          _recentStats(trades, 88, summaryOnly: true)
        else if (best.isNotEmpty)
          ..._depthRows(best, book, referencePrice, widePrice, 23,
              separatorHeight: 2),
        SizedBox(
          height: toggleHeight,
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
                child: Tooltip(
              message: _tr(expanded ? '收起成交明细' : '展开成交明细'),
              child: InkWell(
                onTap: _toggleTradeDetails,
                child: Container(
                  margin: EdgeInsets.fromLTRB(
                      3, expanded ? 1 : 5, 3, expanded ? 0 : 2),
                  color: const Color(0xFFF5F5F5),
                  alignment: Alignment.center,
                  child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_tr('明细'),
                              style: const TextStyle(
                                  fontSize: 13, color: _marketLabel)),
                          const SizedBox(width: 2),
                          Icon(
                              expanded
                                  ? Icons.arrow_drop_down
                                  : Icons.arrow_drop_up,
                              size: 17,
                              color: _marketLabel),
                        ],
                      )),
                ),
              ),
            )),
            if (expanded && _hasNewTrades)
              Expanded(
                  child: InkWell(
                      onTap: _jumpToLatestTrades,
                      child: Center(
                          child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(_tr('回到最新'),
                                  style: const TextStyle(
                                      fontSize: 11, color: _bidRed)))))),
          ]),
        ),
        if (expanded)
          Expanded(child: LayoutBuilder(builder: (context, constraints) {
            final height = constraints.maxHeight;
            // At rest, show only whole 20 pt prints above the newest trade.
            return Padding(
                padding: EdgeInsets.only(top: height < 80 ? 0 : height % 20),
                child: details);
          }))
        else if (preview == null)
          SizedBox(height: previewHeight, child: _buildPanelEmpty('暂无成交数据'))
        else
          _embeddedTrade(preview, referencePrice, widePrice),
        if (showTape) _tradeTapeLink(tape, referencePrice),
      ],
    ]);
  }

  Widget _usPrints(List<TencentTrade> trades, double? reference, bool wide) {
    if (trades.isEmpty) return _buildPanelEmpty('暂无成交数据');
    // The first page is already being polled. Ask for history only when
    // the user requests it, retaining the feed's exchange-local clock.
    final more = _currentTrades?.nextSequence != null;
    return ListView.builder(
      primary: false,
      reverse: true,
      padding: EdgeInsets.zero,
      itemCount: trades.length + (more ? 1 : 0),
      itemBuilder: (_, i) => i < trades.length
          ? _embeddedTrade(trades[i], reference, wide)
          : TextButton(
              onPressed: _toggleTradeDetails, child: Text(_tr('加载更多'))),
    );
  }

  // The HK and UK feeds have time-series quotes but no individual executions. Keep
  // native share increments, and identify indicative prices and missing lots.
  Widget _minuteQuotePanel(
      double height, List<_OrderLevelRow> book, double? reference, bool wide) {
    final points = _visibleIntraday
        .whereType<TencentMinutePoint>()
        .where((p) => p.hasPrice)
        .toList(growable: false);
    Widget minute(TencentMinutePoint point) {
      final clock = _formatClock(point.time.hour * 60 + point.time.minute);
      final price =
          point.value.toStringAsFixed(max(_priceDecimals, point.priceDecimals));
      final amount = point.volume;
      final size = point.isReference
          ? _tr('参考')
          : amount == null || point.volumeRevised
              ? '—'
              : _formatPanelVolume(amount);
      return _quoteLine(clock, price, size,
          wide: wide,
          height: 20,
          priceColor: point.isReference
              ? _marketLabel
              : _quoteInk(point.value, reference));
    }

    // Filter the list only. Reference prices, gaps and revisions do not
    // establish a zero-volume minute or a positive trade increment.
    bool measured(TencentMinutePoint p) => !p.isReference && !p.volumeRevised;
    final active =
        points.where((p) => measured(p) && (p.volume ?? 0) > 0).toList();
    final quiet = (book.isEmpty || _isUkStock) &&
        active.isNotEmpty &&
        points.length > 10 &&
        points
            .skip(points.length - 10)
            .every((p) => measured(p) && p.volume == 0);

    // Save explicit choices across quote updates, scoped to this chart,
    // symbol and trading day. Sparse books leave room for minutes by default.
    final storage = PageStorage.maybeOf(context);
    final key = (identityHashCode(this), _symbol, _session, 'minutePanel');
    var choice = storage?.readState(context, identifier: key) as ({
      bool? expanded,
      bool? active
    })?;
    return StatefulBuilder(builder: (context, update) {
      void choose({bool? expanded, bool? active}) => update(() {
            choice = (
              expanded: expanded ?? choice?.expanded,
              active: active ?? choice?.active
            );
            storage?.writeState(context, choice, identifier: key);
          });
      final expanded = book.isEmpty || (choice?.expanded ?? book.length <= 2);
      final canToggle = book.isNotEmpty && points.isNotEmpty && height >= 90;
      final onlyActive = height >= 64 && (choice?.active ?? quiet);
      void toggle() => choose(expanded: !expanded);
      final levels = canToggle && expanded && book.length > 2
          ? book.where((r) => r.level == 1).toList()
          : book;
      final rows = _depthRows(
          levels, book, reference, wide, expanded && canToggle ? 22 : 30,
          separatorHeight: 2);

      Widget title(String text, {bool button = false}) => SizedBox(
          height: 22,
          child: InkWell(
              onTap: button ? toggle : null,
              child: ColoredBox(
                  color: const Color(0xFFF5F5F5),
                  child: Center(
                      child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(_tr(text),
                          style: const TextStyle(
                              fontSize: 13, color: _marketLabel)),
                      if (button)
                        Icon(
                            expanded
                                ? Icons.arrow_drop_down
                                : Icons.arrow_drop_up,
                            size: 16,
                            color: _marketLabel),
                    ]),
                  )))));
      final depth = InkWell(
          onTap: canToggle ? toggle : null,
          child: Column(mainAxisSize: MainAxisSize.min, children: rows));
      if (!canToggle && book.isNotEmpty) {
        return ListView(
            padding: EdgeInsets.zero,
            primary: false,
            children: [title('盘口（股）'), depth]);
      }
      if (!expanded) {
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                  child: ListView(
                      primary: false,
                      padding: EdgeInsets.zero,
                      children: [
                    title('盘口（股）'),
                    depth,
                  ])),
              title('分时明细', button: true),
              minute(points.last),
            ]);
      }

      Widget filter(bool positive) {
        final selected = onlyActive == positive;
        return Expanded(
            child: Semantics(
          selected: selected,
          button: true,
          child: InkWell(
            onTap: () => choose(active: positive),
            child: ColoredBox(
                color: selected
                    ? const Color(0xFFFFF0ED)
                    : const Color(0xFFF5F5F5),
                child: Center(
                    child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(_tr(positive ? '有量' : '全部'),
                      style: TextStyle(
                        fontSize: 11,
                        color: selected ? _balanceRed : _marketLabel,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.normal,
                      )),
                ))),
          ),
        ));
      }

      final visible = onlyActive ? active : points;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (canToggle && height >= 125) depth,
        if (height >= 64)
          SizedBox(
              height: 24,
              child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 2, child: title('分时明细', button: canToggle)),
                    filter(true),
                    filter(false),
                  ])),
        if (height >= 90)
          _quoteLine(_tr('时间'), _tr('价格'), _tr('量(股)'),
              wide: wide,
              height: 20,
              priceColor: _marketLabel,
              volumeColor: _marketLabel),
        Expanded(
            child: visible.isEmpty
                ? _buildPanelEmpty('暂无有量记录')
                : ListView.builder(
                    key: ValueKey((_symbol, _session, onlyActive)),
                    primary: false,
                    reverse: true,
                    padding: EdgeInsets.zero,
                    itemCount: visible.length,
                    itemBuilder: (_, i) =>
                        minute(visible[visible.length - 1 - i]))),
      ]);
    });
  }

  // Scale the best levels against the same ten-level book in both views.
  List<Widget> _depthRows(List<_OrderLevelRow> visible,
      List<_OrderLevelRow> book, double? reference, bool wide, double height,
      {bool totals = false, double separatorHeight = 6}) {
    double peak = 0;
    double? bids = 0, asks = 0;
    for (final level in book) {
      final volume = level.quote?.volume;
      if (volume != null) peak = max(peak, volume);
      // Each side needs all its quotes for a meaningful five-level total.
      if (level.isBid) {
        bids = bids == null || volume == null ? null : bids + volume;
      } else {
        asks = asks == null || volume == null ? null : asks + volume;
      }
    }
    String quantity(double? volume) =>
        volume == null ? '--' : _formatPanelVolume(volume);
    Widget sum(String title, double? volume, Color color) => Container(
        height: _depthTotalHeight,
        padding: const EdgeInsets.only(left: 2.5, right: 1.5),
        child: Row(children: [
          Expanded(
            child: FittedBox(
                alignment: Alignment.centerLeft,
                fit: BoxFit.scaleDown,
                child:
                    Text(title, style: TextStyle(color: color, fontSize: 13))),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: FittedBox(
              alignment: Alignment.centerRight,
              fit: BoxFit.scaleDown,
              child: Text(quantity(volume),
                  style: volume == null
                      ? _panelNumber.copyWith(color: _missingInk)
                      : _panelNumber),
            ),
          ),
        ]));
    final rows = <Widget>[
      if (totals) sum(_tr('五档卖量'), asks, _askGreen),
    ];
    for (final (index, level) in visible.indexed) {
      final bid = level.isBid;
      final quote = level.quote;
      if (bid && index > 0 && !visible[index - 1].isBid) {
        final bidShare = bids != null && asks != null && bids + asks > 0
            ? bids / (bids + asks)
            : null;
        rows.add(SizedBox(
            height: separatorHeight,
            child: Center(
              child: Semantics(
                label: _tr('委买 {0}{1}，委卖 {2}{1}',
                    [quantity(bids), _tr(_tradeUnit), quantity(asks)]),
                child: Container(
                  height: 2,
                  color: bidShare != null ? _askGreen : const Color(0xFFEAEAEA),
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: bidShare ?? 0,
                    heightFactor: 1,
                    child: const ColoredBox(color: _balanceRed),
                  ),
                ),
              ),
            )));
      }
      rows.add(_quoteLine(
        level.label(_tr),
        level.priceText,
        quantity(quote?.volume),
        wide: wide,
        height: height,
        priceColor:
            quote == null ? _missingInk : _quoteInk(quote.price, reference),
        volumeColor: quote == null ? _missingInk : _marketInk,
        depthColor: bid ? const Color(0xFFFAD6D6) : const Color(0xFFCCEBCC),
        fraction: quote != null && peak > 0 ? quote.volume / peak : 0,
      ));
    }
    if (totals) rows.add(sum(_tr('五档买量'), bids, _balanceRed));
    return rows;
  }

  Widget _embeddedTrade(TencentTrade trade, double? close, bool wide) {
    final volume =
        trade.isBelowOneLot ? _tr('<1手') : _formatPanelVolume(trade.volume);
    final (direction, color) = _tradeStyle(trade.side);
    final quantity = trade.isBelowOneLot
        ? volume
        : _tr(_lotReadout ? '{0}手' : '{0}股', [volume]);
    final price = trade.hasPrice ? trade.priceText : _tr('报价精度不足');
    return Tooltip(
      message: '${trade.time}  $price  ${_tr(direction)}  $quantity',
      triggerMode: TooltipTriggerMode.tap,
      child: _quoteLine(
        trade.time.substring(0, 5),
        trade.priceText,
        volume,
        wide: wide,
        height: 20,
        priceColor: trade.hasPrice ? _quoteInk(trade.price, close) : _marketInk,
        volumeColor: color,
      ),
    );
  }

  Widget _quoteLine(
    String label,
    String price,
    String volume, {
    required double height,
    required bool wide,
    required Color priceColor,
    Color volumeColor = _marketInk,
    Color? depthColor,
    double fraction = 0,
  }) {
    Widget cell(String text, Color color, {bool left = false}) => FittedBox(
          alignment: left ? Alignment.centerLeft : Alignment.centerRight,
          fit: BoxFit.scaleDown,
          child: Text(text,
              maxLines: 1,
              style: left && depthColor != null
                  ? TextStyle(fontSize: 13, letterSpacing: .8, color: color)
                  : _panelNumber.copyWith(
                      color: color, fontSize: left ? 13.5 : 14)),
        );
    final overseas = !_lotReadout;
    return Container(
      height: height,
      padding: EdgeInsets.only(
          left: 1.5, right: 1.5, top: depthColor == null ? 0 : 1),
      child: Row(children: [
        Expanded(
            flex: wide ? 25 : 31,
            child: cell(label, depthColor == null ? _marketInk : _marketLabel,
                left: true)),
        const SizedBox(width: 2),
        Expanded(
            flex: wide
                ? 52
                : overseas
                    ? 43
                    : 32,
            child: cell(price, priceColor)),
        const SizedBox(width: 2),
        Expanded(
            flex: wide
                ? 27
                : overseas
                    ? 30
                    : 41,
            child: Stack(
              alignment: Alignment.centerRight,
              children: [
                if (depthColor != null)
                  Positioned.fill(
                      right: 2.5,
                      left: 3.5,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: FractionallySizedBox(
                            widthFactor: fraction,
                            child: Container(height: 14, color: depthColor)),
                      )),
                cell(volume, volumeColor),
              ],
            )),
      ]),
    );
  }
}

Color _quoteInk(double price, double? close) =>
    close == null || (price - close).abs() < 1e-8
        ? _marketInk
        : price > close
            ? _bidRed
            : _askGreen;

(String, Color) _tradeStyle(TencentTradeSide side) => switch (side) {
      TencentTradeSide.buy => ('主动买', _bidRed),
      TencentTradeSide.sell => ('主动卖', _askGreen),
      TencentTradeSide.neutral => ('中性', const Color(0xFF65748C)),
      TencentTradeSide.unknown => ('未知', const Color(0xFFA0A0A0)),
    };

// The native Tencent panel and a supplier's book never share rows. Opening
// an offline capture is an explicit action, even when Tencent has no depth.
class _HongKongBook extends StatefulWidget {
  const _HongKongBook(
      {super.key,
      required this.tr,
      required this.snapshot,
      required this.height,
      required this.regular});
  final ChartStrings tr;
  final HongKongDepth snapshot;
  final double height;
  final Widget Function(double height) regular;
  @override
  State<_HongKongBook> createState() => _HongKongBookState();
}

class _HongKongBookState extends State<_HongKongBook> {
  ChartStrings get _tr => widget.tr;
  late HongKongDepth book = widget.snapshot;
  late bool showBook = !book.isSample;
  bool stats = false, details = false;

  @override
  void didUpdateWidget(_HongKongBook oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.snapshot;
    if (!next.isSample &&
        (next.receivedAt.isBefore(book.receivedAt) ||
            (book.quoteTime != null &&
                (next.quoteTime == null ||
                    next.quoteTime!.isBefore(book.quoteTime!))))) {
      return;
    }
    book = next;
    if (book.tradeBands.isEmpty) stats = false;
    if (book.sampleRows.isEmpty) details = false;
  }

  String _time(DateTime instant, {bool seconds = false}) => instant
      .toUtc()
      .add(const Duration(hours: 8))
      .toIso8601String()
      .substring(0, seconds ? 19 : 16)
      .replaceFirst('T', ' ');

  Widget _label(String text,
          {double size = 12, Color color = _marketLabel, bool bold = false}) =>
      FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(text,
              maxLines: 1,
              style: TextStyle(
                  fontSize: size,
                  color: color,
                  fontWeight: bold ? FontWeight.w600 : FontWeight.normal)));

  Widget _button(String text, VoidCallback action,
          {bool? selected, double height = 23}) =>
      Semantics(
          selected: selected,
          button: true,
          child: InkWell(
              onTap: action,
              child: Container(
                  height: height,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      color: selected == null
                          ? const Color(0xFFF5F5F5)
                          : selected
                              ? const Color(0xFFFFF3F1)
                              : Colors.white,
                      borderRadius: BorderRadius.circular(3)),
                  child: _label(text,
                      size: selected == null ? 12 : 13,
                      color: selected == true ? _balanceRed : _marketLabel,
                      bold: selected == true))));

  void _info() {
    final sample = book.isSample;
    final date = _time(book.receivedAt, seconds: !sample);
    final received = _tr(sample ? '采集时间　{0}（香港时间）' : '接收时间　{0}（香港时间）', [date]);
    final quoted = book.quoteTime == null
        ? _tr('未提供盘口报价时间')
        : _tr('报价时间　{0}（香港时间）', [_time(book.quoteTime!, seconds: true)]);
    final source = _tr(sample
        ? '这是 iPhone 12 上的手工记录，仅供界面对照。万股缩写沿用原图显示精度。样本明细只含截图中的可见行，同一分钟可有多条记录，零量保留原样。'
        : '盘口由宿主提供，请按其行情权限和时戳判断数据时效。');
    _statInfo(
        context,
        _tr,
        '${book.source} · ${book.symbol}',
        '$received\n$quoted\n\n'
            '${_tr('每侧十个价位，数量单位为股。')}$source\n\n'
            '${_tr('左图仍使用腾讯分时数据，两侧采集时间与统计口径可能不同。')}');
  }

  Widget _stamp() {
    final sample = book.isSample;
    final instant =
        sample ? book.receivedAt : book.quoteTime ?? book.receivedAt;
    return InkWell(
        onTap: _info,
        child: Container(
            height: 31,
            color: sample ? const Color(0xFFFFF6E7) : const Color(0xFFF3F6FA),
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child:
                Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Expanded(
                  child: _label(
                      _tr(
                          sample
                              ? '{0}样本 · 非实时'
                              : book.quoteTime == null
                                  ? '{0} · 接收时间'
                                  : '{0} · 报价时间',
                          [book.source]),
                      size: 10,
                      color: sample ? const Color(0xFF965314) : _marketLabel,
                      bold: true)),
              Expanded(
                  child: _label(
                      sample
                          ? _tr('{0} 采集', [_time(instant)])
                          : _time(instant, seconds: true),
                      size: 10)),
            ])));
  }

  Widget _line(String name, double price, String quantity, double height,
      {bool clock = false}) {
    Widget cell(String text, Color color, {bool left = false}) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: left ? Alignment.centerLeft : Alignment.centerRight,
        child: Text(text,
            maxLines: 1,
            style: left && !clock
                ? TextStyle(fontSize: 11.5, color: color)
                : _panelNumber.copyWith(
                    fontSize: clock ? 12.5 : 12,
                    letterSpacing: .2,
                    color: color)));
    return SizedBox(
        height: height,
        child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Row(children: [
              Expanded(
                  flex: clock ? 33 : 25,
                  child: cell(name, _marketLabel, left: true)),
              const SizedBox(width: 2),
              Expanded(
                  flex: 40,
                  child: cell(price.toStringAsFixed(3),
                      _quoteInk(price, book.previousClose))),
              const SizedBox(width: 2),
              Expanded(
                  flex: clock ? 31 : 39, child: cell(quantity, _marketInk)),
            ])));
  }

  Widget _levels(double height) {
    final count = details ? 1 : 10;
    // A history notice can take one line above the book. Fit all twenty
    // levels down to a 12 pt row, then let the list scroll.
    final row = max(12.0, (height - 3) / (2 * count));
    Widget level(int i, bool buy) {
      final item = (buy ? book.bids : book.asks)[i];
      final name = _tr(buy ? '买{0}' : '卖{0}', [i + 1]);
      return InkWell(
          onTap: book.sampleRows.isEmpty
              ? null
              : () => setState(() => details = !details),
          child: _line(name, item.price, item.quantityText, row));
    }

    return ListView(primary: false, padding: EdgeInsets.zero, children: [
      for (int i = count - 1; i >= 0; i--) level(i, false),
      const Divider(height: 3, thickness: .5, color: Color(0xFFDEDEDE)),
      for (int i = 0; i < count; i++) level(i, true),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final available = widget.height - 23;
    final sample = book.isSample;
    final hasRows = book.sampleRows.isNotEmpty;
    final hasStats = book.tradeBands.isNotEmpty;
    Widget tab(bool showStats) => Expanded(
            child: _button(_tr(showStats ? '成交' : '十档'), () {
          setState(() {
            stats = showStats;
            details = false;
          });
        }, selected: stats == showStats));
    if (!showBook) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: widget.regular(available)),
        _button(_tr(sample ? '查看十档样本' : '返回十档盘口'),
            () => setState(() => showBook = true)),
      ]);
    }
    final content = available - 31 - 23 - (hasRows ? 40 : 0);
    final index = book.sampleRows.length - 1;
    Widget record(int i) {
      final (clock, price, quantity) = book.sampleRows[index - i];
      return _line(clock, price, quantity, 18, clock: true);
    }

    Widget body(double height) => stats
        ? ListView(
            primary: false,
            padding: EdgeInsets.zero,
            children: [_providedStats(_tr, book, height, summaryOnly: details)])
        : _levels(height);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _stamp(),
      if (hasStats)
        Row(children: [tab(false), tab(true)])
      else
        SizedBox(
            height: 23, child: Center(child: _label(_tr('十档（股）'), bold: true))),
      if (!details)
        Expanded(child: body(content))
      else if (content >= 102)
        SizedBox(height: stats ? 80 : 45, child: body(stats ? 80 : 45)),
      if (hasRows) ...[
        _button(_tr(details ? '样本明细 ▾' : '样本明细 ▴'),
            () => setState(() => details = !details),
            height: 22),
        if (details)
          Expanded(
              child: ListView.builder(
                  primary: false,
                  reverse: true,
                  padding: EdgeInsets.zero,
                  itemCount: book.sampleRows.length,
                  itemBuilder: (_, i) => record(i)))
        else
          record(0),
      ],
      _button(
          _tr(sample ? '退出样本' : '查看分时明细'),
          () => setState(() {
                showBook = false;
                details = false;
                stats = false;
              })),
    ]);
  }
}
