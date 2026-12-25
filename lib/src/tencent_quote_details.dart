part of 'tencent_stock_chart_page.dart';

typedef _DetailRow = (_QuoteField?, _QuoteField?);

// Keep pairs intact when a field is missing. A missing price must never
// shift every subsequent label into the opposite column.
extension _ExpandedMarketQuote on _TencentStockChartPageState {
  Widget _quoteDetails(TencentSnapshot quote, double? prior) {
    final day = DateUtils.dateOnly(quote.time);
    final isIndex =
        isTencentMainlandIndex(_symbol) || isTencentOverseasIndex(_symbol);
    final isBond = isTencentBond(_symbol);
    final isFund = _symbol.startsWith('sh5') ||
        _symbol.startsWith('sz15') ||
        _symbol.startsWith('sz16') ||
        _symbol.startsWith('sz18');
    final aShare = !isIndex &&
        (_market == TencentMarket.beijing ||
            _symbol.startsWith('sh6') ||
            _symbol.startsWith('sz0') ||
            _symbol.startsWith('sz3'));
    final loader = aShare || isBond ? widget.loadQuoteFundamentals : null;
    return _DetailPanel(
        key: ValueKey((_symbol, day, loader)),
        tr: _tr,
        symbol: _symbol,
        day: day,
        last: quote.last,
        loader: loader,
        name: (aShare || isBond) ? quote.name : '',
        currency: quote.currency,
        rows: (extra, matched) {
          _QuoteField price(String label, double? value) => _field(
              label,
              _headerPrice(value),
              value != null && prior != null ? value - prior : null);
          _QuoteField percent(String label, double? value,
                  {bool colored = false}) =>
              _field(label, _fixedQuote(value, percent: true),
                  colored ? value : null);
          _QuoteField number(String label, double? value) =>
              _field(label, _fixedQuote(value));
          _QuoteField count(String label, double? value) =>
              _field(label, _compactQuote(value));
          final previous = _field('昨收', _headerPrice(prior));
          final average = price('均价', quote.averagePrice);
          final high = price('涨停', quote.limitUp);
          final low = price('跌停', quote.limitDown);
          final range = percent('振幅', quote.amplitudePercent);
          String quantity(double? n) =>
              n != null && n >= 0 && n < 100000 && n == n.truncateToDouble()
                  ? n.toStringAsFixed(0)
                  : _compactQuote(n);
          final qty = _field(
              _candleVolumeUnit == '手' && !isBond ? '总手' : '成交量',
              quantity(_isHkIndex || !hasTencentVolume(_symbol)
                  ? null
                  : quote.volume));
          final money = count('成交额', quote.turnoverAmount);
          final turnover = percent('换手', quote.turnoverPercent);
          final bid =
              percent('委比', quote.bidAskImbalancePercent, colored: true);
          final inner = _field('内盘', quantity(quote.innerVolume), -1);
          final outer = _field('外盘', quantity(quote.outerVolume), 1);
          final ratio = _field('量比', _fixedQuote(quote.volumeRatio),
              quote.volumeRatio == null ? null : quote.volumeRatio! - 1);
          _QuoteField shareCount(String label, double? shares) => _field(
              label,
              _tr.isCjk && shares != null && shares >= 1e10 && shares < 1e12
                  ? '${(shares / 1e8).toStringAsFixed(1)}${_tr('亿')}'
                  : _compactQuote(shares));
          final float = shareCount('流通股', quote.floatShares);
          final floatValue = count('流通值', quote.floatMarketCap);
          final total = shareCount('总股本', quote.totalShares);
          final cap = count('总市值', quote.marketCap);
          final pe = number(quote.peTtm != null ? '市盈(TTM)' : '市盈率',
              quote.peTtm ?? quote.peRatio);
          // Use the same reported book value that is displayed alongside P/B.
          final book = extra?.bookValuePerShare;
          final pb = number(
              '市净率',
              aShare &&
                      book != null &&
                      book.isFinite &&
                      book > 0 &&
                      quote.last != null
                  ? quote.last! / book
                  : quote.priceToBook);
          final hasAfter =
              quote.afterHoursVolume != null || quote.afterHoursAmount != null;
          final afterVolume = number('盘后量', quote.afterHoursVolume);
          final afterAmount = count('盘后额', quote.afterHoursAmount);
          if (isIndex) {
            return [
              (previous, range),
              (qty, money),
              (turnover, ratio),
              if (quote.marketCap != null || quote.peRatio != null) (cap, pe)
            ];
          }
          if (isBond) {
            final bond = extra?.convertibleBond;
            if (bond != null) {
              String date(DateTime? stamp) =>
                  stamp?.toIso8601String().substring(0, 10) ?? '--';
              _QuoteField value(String label, double? n) => _field(
                  label,
                  !matched || n == null || !n.isFinite
                      ? '--'
                      : n.toStringAsFixed(3));
              return [
                (high, price('开盘', quote.open)),
                (low, previous),
                (_field('正股名称', bond.stockName), qty),
                (
                  count('规模', bond.issueAmount),
                  count('剩余规模', matched ? bond.remainingAmount : null)
                ),
                (
                  value('转股价', bond.conversionPrice),
                  value('正股价', bond.stockPrice)
                ),
                (
                  value('转股价值', bond.conversionValue),
                  percent(
                      '转股溢价率', matched ? bond.conversionPremiumPercent : null)
                ),
                (
                  value('纯债价值', bond.straightBondValue),
                  percent(
                      '纯债溢价率', matched ? bond.straightBondPremiumPercent : null)
                ),
                (
                  _field('转股起始日', date(bond.conversionStart)),
                  _field(
                      '期限',
                      bond.termYears == null
                          ? '--'
                          : _tr('{0}年', [bond.termYears]))
                ),
                (
                  _field('最新债券评级', bond.rating ?? '--'),
                  _field('交易市场', bond.market)
                ),
                (
                  _field('起息日期', date(bond.interestStart)),
                  _field('到期日期', date(bond.maturity))
                ),
              ];
            }
            return [
              (high, price('开盘', quote.open)),
              (low, previous),
              (qty, money),
              (average, range),
              (turnover, ratio)
            ];
          }
          if (isFund) {
            final fund = quote.fundValue;
            return [
              (high, average),
              (low, range),
              (previous, null),
              (qty, inner),
              (bid, outer),
              (ratio, cap),
              if (hasAfter) ...[
                (afterVolume, turnover),
                (afterAmount, money)
              ] else
                (turnover, money),
              (
                _field('实时估值', fund?.iopv.toStringAsFixed(4) ?? '--'),
                percent('溢价率', fund?.premium, colored: true)
              )
            ];
          }
          if (aShare) {
            final free = extra?.freeFloatShares;
            final verified = free != null &&
                    free.isFinite &&
                    free > 0 &&
                    quote.floatShares != null &&
                    free <= quote.floatShares!
                ? free
                : null;
            final shares = quote.volume == null
                ? null
                : quote.volume! * (_candleVolumeUnit == '手' ? 100 : 1);
            final real = percent(
                '换手(实)',
                verified == null || shares == null
                    ? null
                    : shares / verified * 100);
            final freeCap = verified != null && quote.last != null
                ? verified * quote.last!
                : null;
            return [
              (high, average),
              (low, range),
              (previous, null),
              (qty, inner),
              (bid, outer),
              if (hasAfter) ...[
                (afterVolume, turnover),
                (afterAmount, real)
              ] else
                (turnover, real),
              (float, number('每股收益(TTM)', extra?.earningsPerShareTtm)),
              (floatValue, number('市盈(静)', quote.staticPe)),
              (total, number('市盈(动)', quote.dynamicPe)),
              (cap, pe),
              (
                shareCount('自由流通股', verified),
                number('每股净资产', extra?.bookValuePerShare)
              ),
              (count('自由流通值', freeCap), pb),
              (
                number('市销(TTM)', matched ? extra?.salesRatioTtm : null),
                number('净资产收益率', extra?.weightedRoePercent)
              ),
              (
                number(
                    '股息(TTM)', tencentDividendTtm(_symbol, quote, _dayCandles)),
                number('股息率(TTM)', quote.dividendYieldTtmPercent)
              ),
            ];
          }
          final max52 = _field('52周最高', _headerPrice(quote.high52Week));
          final min52 = _field('52周最低', _headerPrice(quote.low52Week));
          final year = quote.high52Week != null || quote.low52Week != null;
          if (_market == TencentMarket.hongKong) {
            return [
              (qty, previous),
              (money, average),
              (turnover, range),
              (ratio, null),
              (float, total),
              (floatValue, cap),
              if (year) (max52, min52),
              (pe, pb),
            ];
          }
          if (_market == TencentMarket.us) {
            return [
              (qty, average),
              (money, range),
              (turnover, previous),
              (float, year ? max52 : null),
              (floatValue, year ? min52 : null),
              (total, pe),
              (cap, pb)
            ];
          }
          return [
            (average, range),
            (ratio, previous),
            (qty, money),
            if (quote.totalShares != null || quote.marketCap != null)
              (total, cap),
            if (quote.peRatio != null || quote.priceToBook != null) (pe, pb),
            if (year) (max52, min52)
          ];
        });
  }
}

/// One optional lookup per panel opening. Same-day price ticks continue to
/// update the quote, without starting a new statement query every few seconds.
class _DetailPanel extends StatefulWidget {
  const _DetailPanel(
      {super.key,
      required this.tr,
      required this.symbol,
      required this.day,
      required this.last,
      required this.loader,
      required this.rows,
      required this.name,
      required this.currency});

  final ChartStrings tr;
  final String symbol, name, currency;
  final DateTime day;
  final double? last;
  final QuoteFundamentalsLoader? loader;
  final List<_DetailRow> Function(QuoteFundamentals? data, bool matched) rows;

  @override
  State<_DetailPanel> createState() => _DetailPanelState();
}

class _DetailPanelState extends State<_DetailPanel> {
  late final double? _price = widget.last;
  late final Future<QuoteFundamentals?>? _future = widget.loader == null ||
          _price == null
      ? null
      : Future.sync(() => widget.loader!(widget.symbol, widget.day, _price));

  @override
  Widget build(BuildContext context) {
    final tr = widget.tr;
    return FutureBuilder<QuoteFundamentals?>(
      future: _future,
      builder: (context, result) {
        final data = result.data;
        final usable =
            data?.reportDate?.isAfter(widget.day) == true ? null : data;
        final rows = widget.rows(usable, _price == widget.last);
        final currency = switch (widget.currency) {
          'GBX' => tr('便士 (GBX)'),
          'USD' => tr('美元 (\$)'),
          'HKD' => tr('港元 (HKD)'),
          'JPY' => tr('日元 (JPY)'),
          'KRW' => tr('韩元 (KRW)'),
          'GBP' => tr('英镑 (GBP)'),
          '' || 'CNY' => '',
          _ => widget.currency
        };
        return Material(
          color: Colors.white,
          child: SingleChildScrollView(
            primary: false,
            padding: const EdgeInsets.fromLTRB(16.25, 0, 16.25, 14),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Divider(
                      height: 1, thickness: .66, color: Color(0xffeeeeee)),
                  SizedBox(
                      height: 47,
                      child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(tr('行情数据'),
                              style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: _marketInk)))),
                  for (final (left, right) in rows)
                    Row(children: [
                      Expanded(child: _detailCell(left, tr)),
                      const SizedBox(width: 23.5),
                      Expanded(child: _detailCell(right, tr)),
                    ]),
                  if (widget.name.isNotEmpty) ...[
                    const SizedBox(height: 9),
                    Row(children: [
                      Text(tr('证券简称'), style: _detailLabel),
                      const SizedBox(width: 16),
                      Expanded(
                          child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: Text(widget.name,
                                  style: const TextStyle(
                                      color: _marketInk,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600)))),
                    ]),
                  ],
                  if (currency.isNotEmpty)
                    Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(tr('注：币种{0}', [currency]),
                            style: _detailLabel)),
                ]),
          ),
        );
      },
    );
  }
}

const _detailLabel =
    TextStyle(fontSize: 14, color: _marketLabel, letterSpacing: 0);
const _floatHelp = [
  ('自由流通股', '流通股中扣除大股东长期持有、战略持股等不常参与交易的股份。不同数据源的扣除范围可能不同。'),
  ('自由流通值', '自由流通股数乘以最新股价。'),
];
const _detailHelp = {
  '市盈(静)': [
    ('市盈率 (动)', '用总市值除以预计全年净利润。'),
    ('市盈率 (静)', '用总市值除以上一财年净利润。'),
    ('市盈率 (TTM)', '用总市值除以最近四个季度的净利润合计。'),
  ],
  '换手(实)': [
    ('换手率', '成交股数除以流通股数，再乘以 100%。'),
    ('换手率 (实)', '以自由流通股数为分母，剔除长期持有的部分。缺少自由流通股数时显示 --。'),
  ],
  '纯债价值': [('纯债价值', '按普通债券估算的价值，不包含转股权。不同估值模型可能给出不同结果。')],
  '自由流通股': _floatHelp,
  '自由流通值': _floatHelp,
  '市销(TTM)': [('市销率 (TTM)', '总市值除以最近四个季度的营业收入合计。')],
  '股息(TTM)': [('股息 (TTM)', '过去一年按除息日统计的每股税前现金分红。')],
  '股息率(TTM)': [('股息率 (TTM)', '过去一年的每股现金股息除以当前股价，再乘以 100%。')],
  '溢价率': [('溢价率', '基金成交价相对盘中参考净值的变动百分比。负数表示折价。')],
};

Future<void> _explainQuote(
        BuildContext context, List<(String, String)> rows, ChartStrings tr) =>
    showDialog<void>(
      context: context,
      barrierColor: const Color(0x99000000),
      builder: (context) => Directionality(
          textDirection: tr.direction,
          child: Dialog(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.transparent,
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
            child: SizedBox(
              width: 312,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(children: [
                      for (final row in rows) ...[
                        if (row != rows.first) const SizedBox(height: 16),
                        Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                  flex: 9,
                                  child: Text(tr(row.$1),
                                      style:
                                          _detailLabel.copyWith(height: 1.23))),
                              const SizedBox(width: 8),
                              Expanded(
                                  flex: 16,
                                  child: Text(tr(row.$2),
                                      style: _detailLabel.copyWith(
                                          height: 1.23, color: _marketInk))),
                            ]),
                      ],
                    ]),
                  ),
                  const Divider(
                      height: 1, thickness: .6, color: Color(0xffeeeeee)),
                  InkWell(
                      onTap: () => Navigator.of(context).pop(),
                      child: SizedBox(
                          height: 42,
                          child: Center(
                              child: Text(tr('我知道了'),
                                  style: const TextStyle(
                                      fontSize: 18, color: _marketInk))))),
                ]),
              ),
            ),
          )),
    );

Widget _detailCell(_QuoteField? field, ChartStrings tr) {
  if (field == null) return const SizedBox.shrink();
  final help = _detailHelp[field.label];
  final title = tr(field.label);
  final split = title.indexOf('(');
  final label = split < 0 ? title : title.substring(0, split);
  final isPercent = field.value.endsWith('%');
  final number = isPercent
      ? field.value.substring(0, field.value.length - 1)
      : field.value;
  final color = _quoteInk((field.direction ?? 0).toDouble(), 0);
  final cell = SizedBox(
      height: 24,
      child: Row(children: [
        Expanded(
            flex: label.length >= 4 ? 6 : 5,
            child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(label, style: _detailLabel),
                  if (split >= 0)
                    Padding(
                        padding: const EdgeInsets.only(left: 1, bottom: 4),
                        child: Text(title.substring(split),
                            style: _detailLabel.copyWith(fontSize: 8))),
                  if (help != null)
                    const Icon(Icons.help_outline,
                        size: 13, color: Color(0xff999999)),
                ]))),
        const SizedBox(width: 2),
        Expanded(
            flex: 5,
            child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(number,
                          style: _panelNumber.copyWith(
                              color: color,
                              fontSize: 16,
                              letterSpacing: isPercent ? 0 : .3)),
                      if (isPercent)
                        Text('%',
                            style: TextStyle(
                                color: color,
                                fontSize: 14,
                                fontWeight: FontWeight.w500)),
                    ])))),
      ]));
  if (help == null) return cell;
  return Builder(
      builder: (context) => Semantics(
          button: true,
          label: tr('{0}说明', [title]),
          child: InkWell(
              onTap: () => _explainQuote(context, help, tr), child: cell)));
}
