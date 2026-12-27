import 'dart:math' as math;

import 'package:flutter/material.dart';
// ignore: implementation_imports
import 'package:stock_chart_flutter/src/stock_candlestick_chart.dart'
    show CandlestickChartWithPanes;
import 'package:stock_chart_flutter/stock_chart_flutter.dart';

import 'example_language.dart';
import 'futures_data.dart';
import 'futures_instrument.dart';

part 'futures_quote_header.dart';
part 'futures_intraday.dart';

const _colors = StockChartTheme(
  backgroundColor: Colors.white,
  gridColor: Color(0xffe8e8e8),
  textColor: Color(0xff666666),
  bullColor: Color(0xffc70100),
  bearColor: Color(0xff016701),
  crosshairColor: Color(0xff666666),
  lineColor: Colors.black,
  maColors: [
    Color(0xff505050),
    Color(0xff9901fd),
    Color(0xfffcb00a),
    Color(0xff08089b)
  ],
);

enum _Period {
  line('分时', 1),
  day('日K', 0),
  week('周K', 0),
  month('月K', 0),
  one('{0}分K', 1),
  five('{0}分K', 5),
  fifteen('{0}分K', 15),
  thirty('{0}分K', 30),
  hour('{0}分K', 60);

  const _Period(this.label, this.minutes);
  final String label;
  final int minutes;
  bool get aggregate => this == week || this == month;

  String title(ExampleLanguage tr) =>
      minutes == 0 || this == line ? tr(label) : tr(label, [minutes]);

  String legend(ExampleLanguage tr) => switch (this) {
        day => '日线',
        week => '周线',
        month => '月线',
        _ => tr('{0}分', [minutes]),
      };
}

// Futures quantities count contracts. In Japanese and Korean these have
// different names from equity trading lots.
String _contractUnit(ExampleLanguage tr) => switch (tr) {
      ExampleLanguage.ja => '枚',
      ExampleLanguage.ko => '계약',
      _ => tr('手'),
    };

Widget _note(String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 6),
      child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(text,
              style: const TextStyle(color: Color(0xff666666), fontSize: 12))),
    );

/// Example only. Switching the symbol disposes the client and selected bar,
/// including when one public data source has not yet answered.
class FuturesComparison extends StatelessWidget {
  const FuturesComparison({
    super.key,
    this.symbol = 'rb2705',
    this.showQuoteHeader = true,
    this.language = ExampleLanguage.zh,
  });
  final String symbol;
  final ExampleLanguage language;

  /// Show the price summary above the periods. The order book, source
  /// timestamps and feed errors remain available independently.
  final bool showQuoteHeader;
  @override
  Widget build(BuildContext context) {
    final instrument =
        Instrument.values.where((item) => item.symbol == symbol).firstOrNull;
    if (instrument == null) return Center(child: Text(language('暂不支持该品种')));
    return _InstrumentView(
        key: ValueKey(symbol),
        language: language,
        instrument: instrument,
        showQuoteHeader: showQuoteHeader);
  }
}

class _InstrumentView extends StatefulWidget {
  const _InstrumentView(
      {required super.key,
      required this.language,
      required this.instrument,
      required this.showQuoteHeader});
  final ExampleLanguage language;
  final Instrument instrument;
  final bool showQuoteHeader;
  @override
  State<_InstrumentView> createState() => _InstrumentViewState();
}

class _InstrumentViewState extends State<_InstrumentView> {
  Instrument get instrument => widget.instrument;
  ExampleLanguage get tr => widget.language;
  late final _feed = MarketFeed(instrument);
  _Period _period = _Period.line;
  late Future<FuturesQuote> _quote;
  late Future<List<MinutePrice>> _line;
  late Future<BarSeries> _bars;
  Future<BarSeries>? _daily;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _feed.close();
    super.dispose();
  }

  void _reload() {
    // Handle immediate errors before the first build. The builders below
    // listen to the original futures and expose each failure separately.
    if (instrument.domestic) _quote = _feed.snapshot()..ignore();
    if (!instrument.domestic || _period == _Period.line) {
      _line = _feed.intraday()..ignore();
    }
    _daily = null;
    if (_period != _Period.line) _loadCandles();
  }

  void _loadCandles() {
    final period = _period;
    if (period.minutes > 0) {
      _bars = _feed.history(period.minutes);
    } else {
      final days = _daily ??= _feed.history(0);
      _bars = period.aggregate
          ? days.then((s) => s.aggregate(monthly: period == _Period.month))
          : days;
    }
    _bars.ignore();
  }

  void _select(_Period p) {
    if (p == _period) return;
    setState(() {
      _period = p;
      if (p == _Period.line) {
        _line = _feed.intraday()..ignore();
      } else {
        _loadCandles();
      }
    });
  }

  Widget _result<T>(Future<T> future, String label, Widget Function(T) show,
      {bool header = false}) {
    return FutureBuilder<T>(
        key: ObjectKey(future),
        future: future,
        builder: (_, state) {
          final result = state.data;
          if (result != null) return show(result);
          return SizedBox(
              height: !header
                  ? 300
                  : widget.showQuoteHeader
                      ? 105
                      : 30,
              child: Center(
                  child: Text(
                      tr(state.hasError ? '{0}加载失败，请刷新' : '正在加载{0}…',
                          [tr(label)]),
                      textAlign: TextAlign.center)));
        });
  }

  Widget _renderBars(BarSeries series) {
    final data = series.bars;
    final dif = <double>[], dea = <double>[];
    var fast = data.first.close, slow = fast, signal = 0.0;
    for (var i = 0; i < data.length; i++) {
      final bar = data[i];
      if (series.resets.contains(i)) {
        fast = slow = bar.close;
        signal = 0;
      }
      fast += (bar.close - fast) * 2 / 13;
      slow += (bar.close - slow) * 2 / 27;
      dif.add(fast - slow);
      signal += (dif.last - signal) * 2 / 10;
      dea.add(signal);
    }
    final daily = _period.minutes == 0;
    final date = stamp(data.last.time, daily ? 10 : 16);
    final asOf = tr('{0}截至 {1}', [_period.title(tr), date]);
    final caption = _period.aggregate
        ? tr('按日线合成 · {0}', [asOf])
        : daily
            ? asOf
            : '$asOf · ${tr('末根按结束时间标注，可能未完结')}';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _note('${tr('新浪财经')} · $caption · ${tr('可能延迟')}'),
      if (series.skipped > 0)
        _note(tr('已略过 {0} 条异常日线{1}，指标从缺口后重算',
            [series.skipped, _period.aggregate ? tr('及受影响周期') : ''])),
      AspectRatio(
          aspectRatio: 390 / (instrument.domestic ? 490 : 430),
          child: CandlestickChartWithPanes(
            key: ValueKey(_period),
            locale: tr.locale,
            data: data,
            theme: _colors,
            embedded: true,
            firstIndicator: dif,
            secondIndicator: dea,
            indicatorLabel: 'MACD 12/26/9 · DIF / DEA',
            periodLabel: _period.legend(tr),
            minutePeriod: daily ? null : _period.minutes,
            priceDecimals: instrument.digits,
            volumeUnit: _contractUnit(tr),
            showVolume: instrument.domestic,
            resetIndices: series.resets,
          )),
    ]);
  }

  Widget _tabs() {
    final visible = !instrument.domestic
        ? const [_Period.line, _Period.day, _Period.week, _Period.month]
        : const [_Period.line, _Period.day, _Period.one, _Period.five];
    final activeExtra = !visible.contains(_period);
    Widget tab(String text, bool active) =>
        Stack(alignment: Alignment.center, fit: StackFit.expand, children: [
          Center(
              child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(text,
                      style: TextStyle(
                          fontSize: 14.5,
                          fontWeight:
                              active ? FontWeight.w600 : FontWeight.normal,
                          color: active
                              ? const Color(0xff333333)
                              : _colors.textColor)))),
          if (active)
            Align(
                alignment: Alignment.bottomCenter,
                child: Container(
                    height: 3,
                    width: 12,
                    decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(2),
                        color: const Color(0xffef4039)))),
        ]);
    return SizedBox(
        height: 36,
        child: Row(children: [
          for (final p in visible)
            Expanded(
                child: InkWell(
                    onTap: () => _select(p),
                    child: tab(p.title(tr), p == _period))),
          if (!instrument.cfd)
            Expanded(
                child: PopupMenuButton<_Period>(
                    tooltip: tr('其他周期'),
                    initialValue: activeExtra ? _period : null,
                    onSelected: _select,
                    itemBuilder: (_) => [
                          for (final p in _Period.values)
                            if (!visible.contains(p))
                              PopupMenuItem(value: p, child: Text(p.title(tr)))
                        ],
                    child: tab(
                        '${activeExtra ? _period.title(tr) : tr('更多')} ▾',
                        activeExtra))),
          IconButton(
              tooltip: tr(instrument.domestic ? '刷新期货行情' : '刷新报价'),
              onPressed: () => setState(_reload),
              icon: const Icon(Icons.refresh, size: 19)),
        ]));
  }

  @override
  Widget build(BuildContext context) {
    return Material(
        color: Colors.white,
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (instrument.domestic)
            _result(
                _quote,
                '东方财富快照',
                (quote) => _Header(quote,
                    tr: tr, showQuoteHeader: widget.showQuoteHeader),
                header: true)
          else
            _result(
                _line,
                '分钟报价',
                (data) => _QuoteSummary(instrument, data,
                    tr: tr, showQuoteHeader: widget.showQuoteHeader),
                header: true),
          if (widget.showQuoteHeader) StockQuoteHeader.separator,
          _tabs(),
          const Divider(height: 1),
          if (_period == _Period.line)
            KeyedSubtree(
                key: const ValueKey('intraday'),
                child: _result(_line, '新浪财经图表', (data) {
                  final session = instrument.domestic
                      ? instrument.quoteSession(data.first.time, data.last.time)
                      : null;
                  return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (instrument.domestic)
                          _note([
                            tr('新浪财经'),
                            tr('交易日 {0} · 分时至 {1}', [
                              stamp(data.last.time, 10),
                              stamp(data.last.time, 16).substring(11)
                            ]),
                            tr('可能延迟')
                          ].join(' · ')),
                        AspectRatio(
                            aspectRatio: 390 /
                                (instrument.domestic
                                    ? 474
                                    : instrument == Instrument.spotGold
                                        ? 325
                                        : 370),
                            child: _TimeChart(
                                instrument,
                                data,
                                instrument.domestic ? _quote : null,
                                tr,
                                session)),
                        _note(instrument.hours(tr.call, session: session)),
                      ]);
                }))
          else ...[
            _result(_bars, '新浪财经图表', _renderBars),
            _note(instrument.hours(tr.call)),
          ],
        ]));
  }
}
