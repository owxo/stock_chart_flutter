import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';

import 'example_language.dart';
import 'language_bar.dart';
import 'quote_fundamentals.dart';
import 'futures_comparison.dart';
import 'hong_kong_sample.dart';
import 'overseas_chart.dart';

void main() => runApp(const PhoneComparisonApp(
      showQuoteHeader:
          bool.fromEnvironment('SHOW_QUOTE_HEADER', defaultValue: true),
    ));

class PhoneComparisonApp extends StatelessWidget {
  const PhoneComparisonApp({super.key, this.showQuoteHeader = false});

  final bool showQuoteHeader;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        fontFamilyFallback: kIsWeb ? exampleFonts : null,
        scaffoldBackgroundColor: const Color(0xFFF7F9FC),
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1F6FFF)),
      ),
      home: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark,
        child: _ComparisonPage(showQuoteHeader: showQuoteHeader),
      ),
    );
  }
}

enum _Section {
  stocks('股票'),
  funds('基金债券'),
  indices('指数'),
  futures('期货'),
  global('外汇商品');

  const _Section(this.title);
  final String title;
}

enum _Stock {
  pingAn('A 股', '平安银行', 'sz000001'),
  moutai('A 股', '贵州茅台', 'sh600519'),
  byd('A 股', '比亚迪', 'sz002594'),
  keheng('A 股', '科恒股份', 'sz300340'),
  jinbo('北交所', '锦波生物', 'bj920982'),
  tencent('港股', '腾讯控股', 'hk00700'),
  bydH('港股', '比亚迪股份', 'hk01211'),
  mobile('港股', '中国移动', 'hk00941'),
  apple('美股', '苹果', 'usAAPL.OQ'),
  tesla('美股', '特斯拉', 'usTSLA.OQ'),
  clrb('美股', 'Cellectar Biosciences', 'usCLRB.OQ'),
  hsbc('英股', '汇丰控股', 'ukHSBA'),
  toyota('日股', '丰田汽车', 'jp7203'),
  samsung('韩股', '三星电子', 'kr005930'),
  csiFund('ETF', '沪深300ETF华泰柏瑞', 'sh510300', _Section.funds),
  goldFund('黄金ETF', '黄金ETF华安', 'sh518880', _Section.funds),
  convertible('可转债', '兴业转债', 'sh113052', _Section.funds),
  treasury('国债', '24特国03', 'sh019746', _Section.funds),
  shanghai('沪市', '上证指数', 'sh000001', _Section.indices),
  csi('沪深', '沪深300', 'sh000300', _Section.indices),
  growth('深市', '创业板指', 'sz399006', _Section.indices),
  hsi('香港', '恒生指数', 'hkHSI', _Section.indices),
  nasdaq('美国', '纳斯达克100', 'usNDX', _Section.indices),
  nikkei('日本', '日经225', '^N225', _Section.indices),
  rebar('商品期货', '螺纹钢2705', 'rb2705', _Section.futures),
  csiFuture('股指期货', '沪深300 2701', 'IF2701', _Section.futures),
  gold('黄金期货', '沪金2702', 'au2702', _Section.futures),
  tenYear('国债期货', '十年国债2703', 'T2703', _Section.futures),
  cnh('汇率', '美元兑离岸人民币', 'USDCNH', _Section.global),
  cny('汇率', '美元兑在岸人民币', 'USDCNY', _Section.global),
  eur('汇率', '欧元兑美元', 'EURUSD', _Section.global),
  london('贵金属', '伦敦金 CFD', 'XAU', _Section.global),
  newYork('贵金属', '纽约黄金 CFD', 'GC', _Section.global),
  crude('能源', '纽约原油 CFD', 'CL', _Section.global),
  copper('有色金属', '伦铜 CFD', 'CAD', _Section.global);

  const _Stock(this.market, this.name, this.symbol,
      [this.section = _Section.stocks]);
  final _Section section;
  final String market;
  final String name;
  final String symbol;

  // Space occupied above the period bar in the reference views, including
  // the safe area. Live hosts should measure their own surrounding content.
  int get _periodBarTop => switch (this) {
        moutai || tencent || hsi => 231, // One related instrument
        bydH || mobile => 261, // Two related instruments
        apple || tesla => 226, // Extended session quote
        csiFund => 225,
        goldFund => 195,
        convertible ||
        shanghai ||
        csi ||
        growth ||
        nasdaq ||
        byd ||
        jinbo =>
          195,
        hsbc || treasury => 165, // No news strip
        _ => 201,
      };

  ({double intraday, double fiveDay, double candles}) get chartHeights => (
        intraday: 718.0 - _periodBarTop,
        fiveDay: 445,
        candles: 762.0 - _periodBarTop
      );

  String? get alternate => switch (this) {
        toyota => '7203.T',
        samsung => '005930.KS',
        apple => 'AAPL',
        tesla => 'TSLA',
        nikkei => '^N225',
        _ => null,
      };
  bool get usStock => this == apple || this == tesla;
  bool get useHistory => alternate != null && !usStock;
}

class _ComparisonPage extends StatefulWidget {
  const _ComparisonPage({required this.showQuoteHeader});

  final bool showQuoteHeader;

  @override
  State<_ComparisonPage> createState() => _ComparisonPageState();
}

class _ComparisonPageState extends State<_ComparisonPage> {
  _Stock _stock = _Stock.pingAn;
  ExampleLanguage _language = ExampleLanguage.zh;
  final _scroll = ScrollController();
  bool _alternate = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _choose() async {
    final next = await showModalBottomSheet<_Stock>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      builder: (context) => Directionality(
          textDirection: _language.chart.direction,
          child: _StockPicker(selected: _stock, tr: _language)),
    );
    if (!mounted || next == null || next == _stock) return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _stock = next;
      _alternate = next.useHistory;
    });
  }

  void _switchSource() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _alternate = !_alternate);
  }

  Widget _chart() {
    if (_stock.section == _Section.futures ||
        _stock.section == _Section.global) {
      return FuturesComparison(
          language: _language,
          symbol: _stock.symbol,
          showQuoteHeader: widget.showQuoteHeader);
    }
    final alternate = _stock.alternate;
    if (_alternate && alternate != null) {
      return OverseasChart(
          language: _language,
          key: ValueKey(alternate),
          symbol: alternate,
          showQuoteHeader: widget.showQuoteHeader);
    }
    return TencentStockChartPage.embedded(
      locale: _language.locale,
      symbol: _stock.symbol,
      showQuoteHeader: widget.showQuoteHeader,
      loadQuoteFundamentals: fetchQuoteFundamentals,
      referenceHeights: _stock.chartHeights,
      supplementBeijingAverage: true,
      postSessionInset: switch (_stock) {
        _Stock.pingAn || _Stock.byd || _Stock.moutai || _Stock.keheng => 30,
        _ => 0,
      },
      hongKongDepth: hongKongSample(_stock.symbol),
      onExtendedHours: _stock.usStock ? _switchSource : null,
    );
  }

  String get _sourceAction => _stock.usStock
      ? (_alternate ? '返回盘中' : '盘前 / 盘后')
      : (_alternate ? '腾讯快照' : '分时 / K线');

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Let the chart choose its height from the period and width. On
            // short screens the picker stays reachable below the scroll view.
            Flexible(
              child: SingleChildScrollView(
                controller: _scroll,
                // The chart clears the old feed and ignores late responses on
                // symbol changes while preserving the period where available.
                child: _chart(),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
              child: Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Directionality(
                      textDirection: _language.chart.direction,
                      child: ListTile(
                        onTap: _choose,
                        minTileHeight: 64,
                        minVerticalPadding: 6,
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 14),
                        title: Text(_stock.name,
                            style: const TextStyle(
                                fontSize: 17, fontWeight: FontWeight.w600)),
                        subtitle: Wrap(spacing: 8, children: [
                          Text(_language(_stock.market)),
                          Text(_stock.symbol),
                          if (_stock.useHistory && !_alternate)
                            Text(_language('仅报价快照')),
                        ]),
                        subtitleTextStyle: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(
                                fontSize: 13, color: colors.onSurfaceVariant),
                        trailing:
                            Row(mainAxisSize: MainAxisSize.min, children: [
                          if (_stock.alternate != null &&
                              _stock != _Stock.nikkei)
                            TextButton(
                                onPressed: _switchSource,
                                style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6),
                                    minimumSize: const Size(0, 40)),
                                child: Text(_language(_sourceAction),
                                    style: const TextStyle(fontSize: 13))),
                          Text(_language('切换品种'),
                              style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: colors.primary)),
                          Icon(Icons.expand_more_rounded,
                              color: colors.primary, size: 20),
                        ]),
                      )),
                  const Divider(
                      height: 1,
                      indent: 12,
                      endIndent: 12,
                      color: Color(0xFFEDF0F5)),
                  LanguageBar(
                    selected: _language,
                    onChanged: (language) =>
                        setState(() => _language = language),
                  ),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StockPicker extends StatefulWidget {
  const _StockPicker({required this.selected, required this.tr});
  final ExampleLanguage tr;
  final _Stock selected;
  @override
  State<_StockPicker> createState() => _StockPickerState();
}

class _StockPickerState extends State<_StockPicker> {
  _Section? _filter;

  Widget _filterButton(_Section? section) {
    final active = _filter == section;
    return Expanded(
        child: Semantics(
            selected: active,
            button: true,
            child: InkWell(
                onTap: () => setState(() => _filter = section),
                child: Container(
                    alignment: Alignment.center,
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(
                        border: Border(
                            bottom: BorderSide(
                                width: 2,
                                color: active
                                    ? const Color(0xffee363c)
                                    : Colors.transparent))),
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(widget.tr(section?.title ?? '全部'),
                            style: TextStyle(
                                fontSize: 14,
                                fontWeight:
                                    active ? FontWeight.w600 : FontWeight.w400,
                                color: active
                                    ? const Color(0xffd5242e)
                                    : const Color(0xff575757))))))));
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .8,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 6, 6, 4),
              child: Row(
                children: [
                  Expanded(
                      child: Text(widget.tr('切换品种'),
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w600))),
                  IconButton(
                      tooltip: widget.tr('关闭'),
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded)),
                ],
              ),
            ),
            Row(children: [
              _filterButton(null),
              for (final section in _Section.values) _filterButton(section)
            ]),
            const Divider(height: 1),
            Flexible(
              child: SingleChildScrollView(
                key: ValueKey(_filter),
                child: Column(
                  children: [
                    for (final stock in _Stock.values)
                      if (_filter == null || _filter == stock.section) ...[
                        if (stock.index > 0 &&
                            stock.market !=
                                _Stock.values[stock.index - 1].market)
                          const Divider(height: 1, indent: 16, endIndent: 16),
                        _option(context, stock, colors),
                      ],
                  ],
                ),
              ),
            )
          ],
        ),
      ),
    );
  }

  Widget _option(BuildContext context, _Stock stock, ColorScheme colors) {
    final active = stock == widget.selected;
    final hint = TextStyle(fontSize: 13, color: colors.onSurfaceVariant);
    return Semantics(
      selected: active,
      button: true,
      child: InkWell(
        onTap: () => Navigator.pop(context, stock),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(children: [
            SizedBox(
                width: 58,
                child: FittedBox(
                    alignment: Alignment.centerLeft,
                    fit: BoxFit.scaleDown,
                    child: Text(widget.tr(stock.market), style: hint))),
            Expanded(
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text(stock.name,
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          color: active ? colors.primary : colors.onSurface)),
                  Text(stock.symbol, style: hint),
                ],
              ),
            ),
            SizedBox(
                width: 30,
                child: active
                    ? Align(
                        alignment: Alignment.centerRight,
                        child: Icon(Icons.check_rounded,
                            color: colors.primary, size: 20))
                    : null),
          ]),
        ),
      ),
    );
  }
}
