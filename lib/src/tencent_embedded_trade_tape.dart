part of 'tencent_stock_chart_page.dart';

// Only publish one symbol and session per route. The chart already polls
// quotes and trades; opening the tape must not start a second polling loop.
typedef _TapeFrame = ({
  ChartStrings tr,
  TencentTradeBatch batch,
  String name,
  String code,
  String price,
  String change,
  Color color,
  double? previous,
  Widget? plot,
});

extension _EmbeddedTapeLink on _TencentStockChartPageState {
  Widget _tradeTapeLink(TencentTradeBatch batch, double? previous) {
    final active = _hasNewTrades ? _currentTrades! : batch;
    final symbol = _symbol;
    final snapshot = _snapshot;
    final last = active.trades.first;
    final price = snapshot?.last ?? (last.hasPrice ? last.price : null);
    final rate = snapshot?.changePercent;
    final data = _visibleIntraday;
    final source = _quoteDataSource;
    return _TapeLink(
      key: ValueKey((symbol, batch.date)),
      unit: _tradeUnit,
      frame: (
        tr: _tr,
        batch: active,
        name: snapshot?.name ?? '',
        code: snapshot?.code ?? symbol,
        price: snapshot?.last != null ? _quotePrice(price) : last.priceText,
        change: rate == null ? '' : _signedPercent(rate),
        color: price == null ? _marketLabel : _quoteInk(price, previous),
        previous: previous,
        plot: data.isEmpty
            ? null
            : IgnorePointer(child: _linePlot(data, previous)),
      ),
      fetch: (cursor) =>
          source.fetchTrades(symbol, limit: 100, throughSequence: cursor),
    );
  }
}

class _TapeLink extends StatefulWidget {
  const _TapeLink(
      {super.key,
      required this.unit,
      required this.frame,
      required this.fetch});
  final String unit;
  final _TapeFrame frame;
  final Future<TencentTradeBatch> Function(int cursor) fetch;

  @override
  State<_TapeLink> createState() => _TapeLinkState();
}

class _TapeLinkState extends State<_TapeLink> {
  final _updates = StreamController<_TapeFrame>.broadcast();

  @override
  void didUpdateWidget(_TapeLink oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_updates.hasListener) _updates.add(widget.frame);
  }

  @override
  void dispose() {
    _updates.close();
    super.dispose();
  }

  void _open() {
    final initial = widget;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => Directionality(
          textDirection: initial.frame.tr.direction,
          child: _TradeTape(link: initial, updates: _updates.stream)),
    ));
  }

  @override
  Widget build(BuildContext context) => SizedBox(
      height: 20,
      child: InkWell(
        onTap: _open,
        child: Center(
            child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(widget.frame.tr('查看逐笔明细'),
                        style:
                            const TextStyle(fontSize: 13, color: _marketLabel)),
                    const Icon(Icons.chevron_right,
                        size: 16, color: _marketLabel),
                  ],
                ))),
      ));
}

class _TradeTape extends StatefulWidget {
  const _TradeTape({required this.link, required this.updates});
  final _TapeLink link;
  final Stream<_TapeFrame> updates;
  @override
  State<_TradeTape> createState() => _TradeTapeState();
}

class _TradeTapeState extends State<_TradeTape> {
  static const _rowHeight = 40.0;
  final _scroll = ScrollController();
  late final StreamSubscription<_TapeFrame> _subscription;
  late _TapeFrame _latest, _frame;
  ChartStrings get _tr => _latest.tr;
  late TencentTradeBatch _batch;
  bool _paused = false, _showPlot = false, _loading = false, _failed = false;
  bool _ended = false;
  String? _selection;

  @override
  void initState() {
    super.initState();
    _latest = _frame = widget.link.frame;
    _batch = _frame.batch;
    _subscription = widget.updates.listen((frame) {
      final languageChanged = _tr != frame.tr;
      _latest = frame;
      if (!_paused || languageChanged) {
        setState(() {
          if (!_paused) _follow(frame);
        });
      }
    }, onDone: () {
      if (mounted) setState(() => _ended = _paused = true);
    });
  }

  void _follow(_TapeFrame frame) {
    final incoming = frame.batch;
    if (incoming.hasNewTradesSince(_batch)) {
      try {
        _batch = incoming.appendOlder(_batch);
      } on FormatException {
        // The feed can jump ahead while paused. Never splice a gap.
        _batch = incoming;
      }
    } else if (incoming.trades.length > _batch.trades.length &&
        !_batch.hasNewTradesSince(incoming)) {
      _batch = incoming;
    }
    _frame = frame;
    _paused = false;
    _failed = false;
    _selection = null;
  }

  @override
  void dispose() {
    _subscription.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _toggleRefresh() {
    if (_paused) {
      _scroll.jumpTo(0);
      setState(() => _follow(_latest));
    } else {
      setState(() => _paused = true);
    }
  }

  // Keep the route's history and reading position independent of the compact
  // panel. Share the provider's strict cursor and overlap validation.
  Future<void> _older() async {
    final prior = _batch;
    final cursor = prior.nextSequence;
    if (_loading || cursor == null) return;
    setState(() {
      _paused = true;
      _loading = true;
      _failed = false;
    });
    try {
      var page = await widget.link.fetch(cursor);
      if (!mounted) return;
      final wider = prior.widerOverlapCursor(page);
      if (wider != null) page = await widget.link.fetch(wider);
      if (!mounted) return;
      final merged = prior.appendOlder(page);
      setState(() => _batch = merged);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _locate() async {
    final minutes =
        _batch.trades.map((t) => t.time.substring(0, 5)).toSet().toList();
    final wasPaused = _paused;
    setState(() => _paused = true);
    final chosen = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      builder: (_) => Directionality(
          textDirection: _tr.direction,
          child:
              _TradeMinutePicker(tr: _tr, minutes: minutes, date: _batch.date)),
    );
    if (!mounted) return;
    if (chosen == null) {
      if (!wasPaused && !_ended) setState(() => _follow(_latest));
      return;
    }
    final index =
        _batch.trades.indexWhere((trade) => trade.time.startsWith(chosen));
    if (index < 0 || !_scroll.hasClients) return;
    setState(() => _selection = chosen);
    _scroll.jumpTo(min(index * _rowHeight, _scroll.position.maxScrollExtent));
  }

  Widget _quoteBar({required bool canPlot}) {
    return SizedBox(
        height: 44,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            Expanded(
                flex: 5,
                child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text.rich(TextSpan(children: [
                      if (_frame.name.isNotEmpty)
                        TextSpan(
                            text: '${_frame.name}  ',
                            style: const TextStyle(
                                fontSize: 17, color: _marketInk)),
                      TextSpan(
                          text: _frame.code,
                          style: const TextStyle(
                              fontSize: 14, color: _marketLabel)),
                    ])))),
            Expanded(
                flex: 5,
                child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('${_frame.price}   ${_frame.change}',
                        style: _panelNumber.copyWith(
                            fontSize: 16, color: _frame.color)))),
            if (canPlot)
              InkWell(
                  onTap: () => setState(() => _showPlot = !_showPlot),
                  child: SizedBox(
                    height: 44,
                    child: Row(children: [
                      Text(_tr('分时'),
                          style: const TextStyle(
                              fontSize: 14, color: _marketLabel)),
                      Icon(
                          _showPlot
                              ? Icons.keyboard_arrow_up
                              : Icons.keyboard_arrow_down,
                          color: _marketLabel),
                    ]),
                  )),
          ]),
        ));
  }

  Widget _row(TencentTrade? trade) {
    final header = trade == null;
    final (label, color) = _tradeStyle(trade?.side ?? TencentTradeSide.unknown);
    final side = _tr(label);
    Widget cell(String text, Color ink, {bool left = false}) => FittedBox(
          fit: BoxFit.scaleDown,
          alignment: left ? Alignment.centerLeft : Alignment.centerRight,
          child: Text(text,
              style: header || text == side
                  ? TextStyle(color: header ? _marketLabel : ink, fontSize: 14)
                  : _panelNumber.copyWith(color: ink, fontSize: 16)),
        );
    return Container(
      height: _rowHeight,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: _selection != null && trade?.time.startsWith(_selection!) == true
            ? const Color(0xFFFFF4ED)
            : Colors.white,
        border: const Border(
            bottom: BorderSide(width: .5, color: Color(0xFFE8E8E8))),
      ),
      child: Row(children: [
        Expanded(
            flex: 27,
            child: header
                ? InkWell(
                    onTap: _locate,
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_tr('成交时间'),
                                style: const TextStyle(
                                    color: _marketLabel, fontSize: 14)),
                            const Icon(Icons.arrow_drop_down,
                                size: 16, color: _marketLabel)
                          ],
                        )))
                : cell(trade.time, _marketLabel, left: true)),
        const SizedBox(width: 6),
        Expanded(
            flex: 21,
            child: cell(
                trade?.priceText ?? _tr('成交价'),
                trade?.hasPrice == true
                    ? _quoteInk(trade!.price, _frame.previous)
                    : _marketInk,
                left: true)),
        const SizedBox(width: 4),
        Expanded(
            flex: 27,
            child: cell(
                header
                    ? _tr('成交量（{0}）', [_tr(widget.link.unit)])
                    : trade.isBelowOneLot
                        ? _tr('<1手')
                        : _formatPanelVolume(trade.volume),
                _marketInk)),
        const SizedBox(width: 6),
        Expanded(flex: 22, child: cell(header ? _tr('方向') : side, color)),
      ]),
    );
  }

  Widget _footer() {
    if (_loading) return Center(child: Text(_tr('正在加载明细…')));
    if (_batch.nextSequence == null || _ended) {
      return Center(
          child: Text(_tr('已到记录末尾'),
              style: const TextStyle(fontSize: 12, color: _marketLabel)));
    }
    return TextButton(
        onPressed: _older, child: Text(_tr(_failed ? '重试' : '加载更多')));
  }

  @override
  Widget build(BuildContext context) {
    final rows = _batch.trades;
    final date = _batch.date;
    final status = _ended
        ? _tr(' · 已停止更新')
        : _paused
            ? _tr(' · 已暂停')
            : '';
    final summary = _tr('{0}  {1} 条{2}',
        [date == null ? '' : _dateLabel(date), rows.length, status]);
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(_tr('逐笔明细'), style: const TextStyle(fontSize: 19)),
        centerTitle: true,
        toolbarHeight: 44,
        backgroundColor: const Color(0xFFEF3037),
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(child: LayoutBuilder(builder: (context, box) {
        final plot = _frame.plot;
        final plotHeight = min(204.0, box.maxHeight - 208);
        return Column(children: [
          _quoteBar(canPlot: plot != null && plotHeight >= 100),
          if (_showPlot && plot != null && plotHeight >= 100)
            SizedBox(
                height: plotHeight,
                child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                    // Rebuild the paused plot's labels with its frozen data.
                    child: KeyedSubtree(key: ValueKey(_tr), child: plot))),
          Container(
              height: 44,
              color: const Color(0xFFF5F5F5),
              padding: const EdgeInsets.only(left: 16, right: 6),
              child: Row(children: [
                Text(_tr('腾讯分笔'),
                    style: const TextStyle(fontSize: 16, color: _marketInk)),
                const SizedBox(width: 8),
                Expanded(
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(summary,
                            style: const TextStyle(
                                fontSize: 12, color: _marketLabel)))),
                IconButton(
                  tooltip: _tr(_paused ? '恢复刷新' : '暂停刷新'),
                  onPressed: _loading || _ended ? null : _toggleRefresh,
                  icon: Icon(
                      _paused
                          ? Icons.play_circle_outline
                          : Icons.pause_circle_outline,
                      color: _balanceRed),
                ),
              ])),
          _row(null),
          Expanded(
              child: NotificationListener<ScrollUpdateNotification>(
            onNotification: (notice) {
              if (!_paused && notice.metrics.pixels > 0) {
                setState(() => _paused = true);
              }
              return false;
            },
            child: ListView.builder(
              key: const ValueKey('trade-tape'),
              controller: _scroll,
              padding: EdgeInsets.zero,
              itemExtent: _rowHeight,
              itemCount: rows.length + 1,
              itemBuilder: (_, i) =>
                  i == rows.length ? _footer() : _row(rows[i]),
            ),
          )),
        ]);
      })),
    );
  }
}

// One wheel of actual HH:mm values excludes lunch and all unloaded minutes.
class _TradeMinutePicker extends StatefulWidget {
  const _TradeMinutePicker(
      {required this.tr, required this.minutes, required this.date});
  final ChartStrings tr;
  final List<String> minutes;
  final DateTime? date;
  @override
  State<_TradeMinutePicker> createState() => _TradeMinutePickerState();
}

class _TradeMinutePickerState extends State<_TradeMinutePicker> {
  int _index = 0;
  @override
  Widget build(BuildContext context) => SafeArea(
      top: false,
      child: SizedBox(
        height: 250,
        child: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(widget.tr('取消'))),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(widget.tr('定位至'),
                    style: const TextStyle(fontSize: 16, color: _marketInk)),
              ),
            ),
            TextButton(
                onPressed: () => Navigator.pop(context, widget.minutes[_index]),
                child: Text(widget.tr('确定'))),
          ]),
          if (widget.date != null)
            Text(widget.tr('{0} · 已加载的成交时间', [_dateLabel(widget.date!)]),
                style: const TextStyle(color: _marketLabel, fontSize: 12)),
          Expanded(
              child: ListWheelScrollView.useDelegate(
            itemExtent: 44,
            physics: const FixedExtentScrollPhysics(),
            onSelectedItemChanged: (i) => setState(() => _index = i),
            childDelegate: ListWheelChildBuilderDelegate(
              childCount: widget.minutes.length,
              builder: (_, i) => Center(
                  child: Text(widget.minutes[i],
                      style: _panelNumber.copyWith(
                          fontSize: 22,
                          color: _index == i
                              ? _marketInk
                              : const Color(0xFFAAAAAA)))),
            ),
          )),
        ]),
      ));
}
