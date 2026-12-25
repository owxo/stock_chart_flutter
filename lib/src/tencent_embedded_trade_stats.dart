part of 'tencent_stock_chart_page.dart';

const _buyBands = [
  Color(0xFFFF0000),
  Color(0xFFB50000),
  Color(0xFF8B0000),
  Color(0xFF630000)
];
const _sellBands = [
  Color(0xFF00ED00),
  Color(0xFF00B900),
  Color(0xFF009100),
  Color(0xFF006500)
];

typedef _StatRow = ({
  String name,
  String middle,
  String end,
  double weight,
  Color color,
  String detail
});

/// Only the panel uses these size groups. They are based on the volume of
/// one reported record, never on an inferred original order or its amount.
extension _TradeStatistics on _TencentStockChartPageState {
  Widget _recentStats(List<TencentTrade> trades, double height,
      {bool summaryOnly = false}) {
    final quote = _snapshot;
    final prior = _orderBook?.previousClose;
    final date = _currentTrades?.date;
    if (summaryOnly ||
        quote == null ||
        !canCompareDayPrints(_symbol, quote, prior, date)) {
      return _printStats(trades, height, summaryOnly: summaryOnly);
    }
    final symbol = _symbol;
    final amount = _orderBook?.matchedClosingAmount(quote);
    return _DailyPrintChoice(
      tr: _tr,
      key: ValueKey((
        symbol,
        date,
        quote.open,
        amount,
        quote.high,
        quote.low,
        quote.last,
        quote.volume,
        prior
      )),
      load: () => _quoteDataSource.fetchDayPrints(symbol,
          quote: quote, previousClose: prior!, session: date!),
      loadTencent: amount == null
          ? null
          : (cancelled, progress) => _quoteDataSource.fetchTencentDayPrints(
              symbol,
              quote: quote,
              previousClose: prior!,
              session: date!,
              closingAmount: amount,
              cancelled: cancelled,
              progress: progress),
      render: (day, offset) => _printStats(trades, height - offset, day: day),
    );
  }

  Widget _printStats(List<TencentTrade> trades, double height,
      {bool summaryOnly = false, DailyPrintSummary? day}) {
    final records = day?.rows ??
        [
          for (final t in trades)
            (
              time: t.time,
              side: t.side,
              volume: t.volume,
              isBelowOneLot: t.isBelowOneLot
            ),
        ];
    final unit = _tr(_tradeUnit);
    final scale = _lotReadout ? 1 : 100;
    final thresholds = [500 * scale, 100 * scale, 10 * scale, 0];
    final labels = [_tr('特大'), _tr('大单'), _tr('中单'), _tr('小单')];
    final counts = List.filled(4, 0);
    final totals = List.filled(4, 0.0);
    final incomplete = List.filled(4, false);
    final volumes = List.filled(8, 0.0);
    var included = 0;
    for (final t in records) {
      final index = t.side.index;
      counts[index]++;
      totals[index] += t.volume;
      if (t.isBelowOneLot) incomplete[index] = true;
      if ((t.side != TencentTradeSide.buy && t.side != TencentTradeSide.sell) ||
          t.isBelowOneLot ||
          t.volume <= 0) {
        continue;
      }
      final tier = thresholds.indexWhere((bound) => t.volume >= bound);
      volumes[(t.side == TencentTradeSide.buy ? 0 : 4) + tier] += t.volume;
      included++;
    }
    final total = volumes.fold<double>(0, (s, v) => s + v);
    final grouped = <_StatRow>[];
    if (total > 0) {
      for (final (i, v) in volumes.indexed) {
        final band = i % 4;
        final amount = _formatPanelVolume(v);
        final share = '${(v / total * 100).toStringAsFixed(1)}%';
        final range = band == 0
            ? _tr('≥{0}{1}', [thresholds[0], unit])
            : band == 3
                ? _tr('<{0}{1}', [thresholds[2], unit])
                : _tr('{0} 至不足 {1}{2}',
                    [thresholds[band], thresholds[band - 1], unit]);
        grouped.add((
          name: labels[band],
          middle: amount,
          end: share,
          weight: v,
          color: (i < 4 ? _buyBands : _sellBands)[band],
          detail: _tr('{0} · {1}（{2}）\n{3}{4} · {5}', [
            _tr(i < 4 ? '主动买' : '主动卖'),
            labels[band],
            range,
            amount,
            unit,
            share
          ])
        ));
      }
    }
    final directional = <_StatRow>[];
    for (final side in TencentTradeSide.values) {
      final (label, color) = _tradeStyle(side);
      final name = _tr(label);
      final i = side.index;
      final amount = incomplete[i] ? '—' : _formatPanelVolume(totals[i]);
      directional.add((
        name: name,
        middle: '${counts[i]}',
        end: amount,
        weight: counts[i].toDouble(),
        color: color,
        detail: _tr('{0} · {1} 笔\n{2}', [
          name,
          counts[i],
          incomplete[i]
              ? _tr('含不确定量，未合计')
              : _tr(_lotReadout ? '{0}手' : '{0}股', [amount])
        ])
      ));
    }
    final key = (identityHashCode(this), _symbol, _session, 'directionStats');
    final storage = PageStorage.maybeOf(context);
    var byDirection = storage?.readState(context, identifier: key) == true;
    return StatefulBuilder(builder: (context, update) {
      final directions = byDirection || grouped.isEmpty;
      Widget mode(String name, bool value) => Expanded(
          child: Semantics(
              selected: directions == value,
              button: true,
              child: InkWell(
                  onTap: () {
                    storage?.writeState(context, value, identifier: key);
                    update(() => byDirection = value);
                  },
                  child: ColoredBox(
                      color: directions == value
                          ? const Color(0xFFFFF2F0)
                          : const Color(0xFFF6F6F6),
                      child: Center(
                          child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(_tr(name),
                                  style: TextStyle(
                                      fontSize: 11,
                                      color: directions == value
                                          ? _balanceRed
                                          : _marketLabel))))))));
      final date = _currentTrades?.date;
      final String scope;
      if (day == null) {
        scope = _tr('腾讯近期 {0} 笔　{1}\n{2} 至 {3}\n', [
          trades.length,
          date == null ? '' : _dateLabel(date),
          trades.last.time,
          trades.first.time
        ]);
      } else {
        final fromTencent = day.tencentAmount != null;
        final checks = fromTencent
            ? _tr('腾讯分页交易日与收盘快照一致，序号连续至 0。成交额 {0} 元，与收盘快照逐元一致。总量差额限 0.1%。',
                [day.tencentAmount])
            : _tr(
                '东财仅提供时分秒。日期取自腾讯收盘快照，已核对市场、代码、昨收和最高价。总量差额限 0.5%。仅统计单次返回，无法排除缺笔。');
        final ranges = day.priceRanges;
        final range = ranges == null
            ? _tr('最高、最低价一致。')
            : _tr('分组末价范围 {0}，收盘快照范围 {1}。', [ranges.grouped, ranges.snapshot]);
        scope = _tr(
            '{0}　{1}\n{2} 至 {3} · {4} 条\n'
            '{5}开盘、收盘价一致。{6}'
            '分笔合计 {7} 手，与腾讯收盘快照相差 {8} 手。整手取整可能引入差异。'
            '排除开盘匹配前与收盘后的 {9} 条，{10} 条集合竞价记作未知方向。分组末价可能遗漏组内极值，不能反映每笔委托。下方明细仍为腾讯分笔。\n\n',
            [
              _tr(fromTencent ? '腾讯分组成交' : '东方财富分笔'),
              _dateLabel(day.date),
              records.first.time,
              records.last.time,
              records.length,
              checks,
              range,
              day.volume,
              day.difference,
              day.excluded,
              day.auction
            ]);
      }
      final explanation = directions
          ? _tr('{0}按分笔记录数计算占比。买卖方向来自原始标记，中性和未知单列。数量单位为{1}。不足一手或量不明确时该组总量留空。',
              [scope, unit])
          : _tr(
              '{0}仅统计方向为主动买或主动卖、成交量明确且大于零的 {1} 笔，共 {2} {3}。饼图及占比按这部分成交量计算。中性、未知、量不足等记录可在方向页查看。\n\n'
              '本图按每条分笔的数量分档。特大 ≥ {4} {3}，大单 ≥ {5} {3}，中单 ≥ {6} {3}，小单低于 {6} {3}，按从大到小首次匹配。一条分笔可合并多次成交。分档只反映已获取的记录。',
              [
                  scope,
                  included,
                  _formatPanelVolume(total),
                  unit,
                  thresholds[0],
                  thresholds[1],
                  thresholds[2]
                ]);
      return _StatsBlock(
          tr: _tr,
          height: height,
          summaryOnly: summaryOnly,
          rows: directions ? directional : grouped,
          title: day == null
              ? _tr('近期 {0} 笔', [trades.length])
              : _tr('{0} {1} 条', [_tr(day.label), records.length]),
          explanation: explanation,
          heading: directions ? _tr('笔数占比') : _tr('主动量占比（{0}）', [unit]),
          directions: directions,
          unit: unit,
          showSubLot: directions && incomplete.contains(true),
          controls: grouped.isEmpty
              ? null
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [mode('分档', false), mode('方向', true)]));
    });
  }
}

Widget _providedStats(ChartStrings tr, HongKongDepth depth, double height,
    {bool summaryOnly = false}) {
  final rows = <_StatRow>[];
  final bands = depth.tradeBands;
  for (final buy in [true, false]) {
    for (final (i, band) in bands.indexed) {
      final amount = buy ? band.buyWan : band.sellWan;
      final percent = buy ? band.buyPercent : band.sellPercent;
      rows.add((
        name: band.name,
        middle: amount.toStringAsFixed(2),
        end: '$percent%',
        weight: amount,
        color: (buy ? _buyBands : _sellBands)[4 - bands.length + i],
        detail: tr('{0} · {1}\n{2} 万股 · {3}%', [
          tr(buy ? '主动买' : '主动卖'),
          band.name,
          amount.toStringAsFixed(2),
          percent
        ])
      ));
    }
  }
  return _StatsBlock(
      tr: tr,
      summaryOnly: summaryOnly,
      height: height,
      rows: rows,
      title: tr('成交分档'),
      heading: tr('单位：万股'),
      explanation: tr('{0} · {1}\n表中占比沿用来源读数。饼图按各档显示的万股数绘制。',
          [depth.source, depth.bandDescription]));
}

void _statInfo(
    BuildContext context, ChartStrings tr, String title, String body) {
  showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      builder: (sheet) => Directionality(
          textDirection: tr.direction,
          child: SafeArea(
              child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Expanded(
                              child: Text(title,
                                  style: const TextStyle(
                                      color: _marketInk,
                                      fontSize: 17,
                                      fontWeight: FontWeight.w600))),
                          IconButton(
                              onPressed: () => Navigator.pop(sheet),
                              tooltip: tr('关闭'),
                              icon: const Icon(Icons.close))
                        ]),
                        Text(body,
                            style: const TextStyle(
                                fontSize: 14,
                                height: 1.65,
                                color: _marketLabel)),
                      ])))));
}

class _StatsBlock extends StatelessWidget {
  const _StatsBlock(
      {required this.tr,
      required this.rows,
      required this.title,
      required this.heading,
      required this.height,
      required this.explanation,
      this.controls,
      this.unit = '股',
      this.directions = false,
      this.summaryOnly = false,
      this.showSubLot = false});
  final ChartStrings tr;
  final List<_StatRow> rows;
  final String title, heading, unit, explanation;
  final Widget? controls;
  final double height;
  final bool directions, summaryOnly, showSubLot;

  @override
  Widget build(BuildContext context) {
    final minimum = controls == null ? 245.0 : 273.0;
    final size = summaryOnly ? height : max(minimum, height);
    final tableHeight = (size -
            105 -
            (controls == null ? 0 : 21) -
            (directions ? 19 : 0) -
            (showSubLot ? 16 : 0)) /
        rows.length;
    final pieRows = directions
        ? rows
        : [
            ...rows.take(rows.length ~/ 2),
            ...rows.skip(rows.length ~/ 2).toList().reversed
          ];
    Widget label(String name, Color color) => Flexible(
        child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(name,
                style: TextStyle(color: color, fontSize: 10, height: 1.2))));
    Widget row(String name, String middle, String end, [_StatRow? stat]) {
      Widget cell(String text, Alignment align) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: align,
              child: Text(text,
                  maxLines: 1,
                  style: TextStyle(
                      fontSize: stat == null ? 10 : 11,
                      color: stat == null ? _marketLabel : _marketInk,
                      fontFeatures: const [FontFeature.tabularFigures()]))));
      const rule = Color(0xFFC6C6C6);
      const divider = VerticalDivider(width: .5, thickness: .5, color: rule);
      return InkWell(
          onTap: stat == null
              ? null
              : () => _statInfo(
                  context, tr, title, '${stat.detail}\n\n$explanation'),
          child: Container(
              height: stat == null ? 19 : tableHeight,
              decoration: BoxDecoration(
                  border: Border(
                      left: BorderSide(
                          width: 3, color: stat?.color ?? Colors.transparent),
                      bottom: const BorderSide(width: .5, color: rule))),
              child: Row(children: [
                Expanded(
                    flex: directions ? 38 : 27,
                    child: cell(name, Alignment.center)),
                divider,
                Expanded(
                    flex: directions ? 23 : 44,
                    child: cell(middle, Alignment.centerRight)),
                divider,
                Expanded(
                    flex: directions ? 41 : 33,
                    child: cell(end, Alignment.centerRight))
              ])));
    }

    return SizedBox(
        height: size,
        child: Column(children: [
          InkWell(
              onTap: () => _statInfo(context, tr, title, explanation),
              child: Semantics(
                  label: tr('查看统计口径'),
                  button: true,
                  child: SizedBox(
                      height: summaryOnly ? size : 105,
                      child: Column(children: [
                        SizedBox(
                            height: 21,
                            child: Center(
                                child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(title,
                                              style: const TextStyle(
                                                  fontSize: 11,
                                                  color: _marketInk)),
                                          const SizedBox(width: 3),
                                          const Icon(Icons.info_outline,
                                              size: 12, color: _marketLabel),
                                        ])))),
                        Expanded(
                            child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceEvenly,
                                children: [
                              label(tr('主\n动\n卖'), _askGreen),
                              Flexible(
                                  flex: 4,
                                  child: AspectRatio(
                                      aspectRatio: 1,
                                      child: CustomPaint(
                                          key: const ValueKey('trade-pie'),
                                          painter: _TradePie(pieRows)))),
                              label(tr('主\n动\n买'), _bidRed),
                            ])),
                        if (!summaryOnly)
                          SizedBox(
                              height: 20,
                              child: Center(
                                  child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(heading,
                                          style: const TextStyle(
                                              fontSize: 10,
                                              color: _marketLabel))))),
                      ])))),
          if (!summaryOnly) ...[
            if (controls != null) SizedBox(height: 21, child: controls),
            if (directions) row(tr('方向'), tr('笔数'), tr('量（{0}）', [unit])),
            for (final entry in rows)
              row(entry.name, entry.middle, entry.end, entry),
            if (showSubLot)
              SizedBox(
                  height: 16,
                  child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(tr('含不确定量，未合计'),
                          style: const TextStyle(
                              fontSize: 10, color: _marketLabel)))),
          ],
        ]));
  }
}

class _TradePie extends CustomPainter {
  const _TradePie(this.rows);
  final List<_StatRow> rows;
  @override
  void paint(Canvas canvas, Size size) {
    final total = rows.fold<double>(0, (s, r) => s + r.weight);
    if (total <= 0 || !total.isFinite) return;
    final bounds = Rect.fromCircle(
        center: size.center(Offset.zero), radius: size.shortestSide / 2);
    double angle = -pi / 2;
    for (final row in rows) {
      if (row.weight <= 0) continue;
      final sweep = row.weight / total * 2 * pi;
      canvas.drawArc(bounds, angle, sweep, true, Paint()..color = row.color);
      angle += sweep;
    }
  }

  @override
  bool shouldRepaint(_TradePie old) =>
      old.rows.length != rows.length ||
      rows.indexed.any((e) =>
          e.$2.color != old.rows[e.$1].color ||
          e.$2.weight != old.rows[e.$1].weight);
}

// Isolate an explicitly requested comparison from the Tencent detail tape.
// The visible tab owns the request token so leaving it stops pagination.
class _DailyPrintChoice extends StatefulWidget {
  const _DailyPrintChoice(
      {required super.key,
      required this.tr,
      required this.load,
      required this.loadTencent,
      required this.render});
  final ChartStrings tr;
  final Future<DailyPrintSummary> Function() load;
  final Future<DailyPrintSummary> Function(
      bool Function() cancelled, void Function(int, int) progress)? loadTencent;
  final Widget Function(DailyPrintSummary?, double) render;
  @override
  State<_DailyPrintChoice> createState() => _DailyPrintChoiceState();
}

class _DailyPrintChoiceState extends State<_DailyPrintChoice> {
  final _cache = <bool, DailyPrintSummary>{};
  DailyPrintSummary? _day;
  bool _busy = false, _tencent = false;
  int _token = 0;
  String? _error;
  (int, int)? _progress;

  void _cancel() => setState(() {
        _token++;
        _busy = false;
        _progress = null;
      });

  Future<void> _switch(bool tencent) async {
    if (_busy) return;
    final token = ++_token;
    bool cancelled() => !mounted || token != _token;
    setState(() {
      _tencent = tencent;
      _day = _cache[tencent];
      _busy = _day == null;
      _error = null;
      _progress = null;
    });
    if (!_busy) return;
    try {
      final data = tencent
          ? await widget.loadTencent!(cancelled, (page, total) {
              if (!cancelled()) setState(() => _progress = (page, total));
            })
          : await widget.load();
      if (!cancelled()) setState(() => _day = _cache[tencent] = data);
    } catch (e) {
      if (!cancelled()) {
        setState(() => _error =
            e is FormatException && e.source == null && e.message.length <= 16
                ? e.message
                : tencent
                    ? '腾讯暂不可用'
                    : '东财暂不可用');
      }
    } finally {
      if (!cancelled()) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final day = _day;
    double offset = 0;
    Widget line(String text, {VoidCallback? tap, bool alert = false}) {
      final height = tap == null ? 16.0 : 23.0;
      offset += height;
      return SizedBox(
          height: height,
          child: InkWell(
              onTap: tap,
              child: ColoredBox(
                  color: alert
                      ? const Color(0xFFFFF0D6)
                      : tap != null
                          ? const Color(0xFFFFF2F0)
                          : Colors.white,
                  child: Center(
                      child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(text,
                              style: TextStyle(
                                  fontSize: tap == null ? 10 : 11,
                                  color: alert
                                      ? const Color(0xFF974C00)
                                      : tap != null
                                          ? _balanceRed
                                          : _marketLabel,
                                  fontWeight: tap != null || alert
                                      ? FontWeight.w600
                                      : FontWeight.normal)))))));
    }

    final tr = widget.tr;
    final hasTencent = widget.loadTencent != null;
    final progress = _progress;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (day != null) ...[
        line(tr('返回近期分笔'), tap: () => setState(() => _day = null)),
        line(
            '${_dateLabel(day.date)} · ${day.rows.first.time.substring(0, 5)}–${day.rows.last.time.substring(0, 5)}'),
        if (day.rangeNotice != null) line(tr(day.rangeNotice!), alert: true),
      ] else if (_busy) ...[
        line(!_tencent
            ? tr('核对当日分笔…')
            : progress == null
                ? tr('腾讯加载中…')
                : tr('腾讯 {0}/{1} 页', [progress.$1, progress.$2])),
        line(tr('取消加载'), tap: _cancel),
      ] else ...[
        if (hasTencent)
          line(tr(_error != null && _tencent ? '重试腾讯当日分笔' : '腾讯当日分笔'),
              tap: () => _switch(true)),
        line(
            tr(_error != null && !_tencent
                ? (hasTencent ? '重试东财当日分笔' : '重试当日分笔')
                : (hasTencent ? '东财当日分笔' : '当日分笔')),
            tap: () => _switch(false)),
        if (_error != null) line(tr(_error!), alert: true),
      ],
      widget.render(day, offset),
    ]);
  }
}
