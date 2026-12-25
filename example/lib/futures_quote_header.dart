part of 'futures_comparison.dart';

Color _direction(double delta) => delta == 0
    ? Colors.black
    : delta > 0
        ? _colors.bullColor
        : _colors.bearColor;

Widget _field(String title, String value,
        {Color color = Colors.black, String suffix = ''}) =>
    FittedBox(
      fit: BoxFit.scaleDown,
      child: Text.rich(TextSpan(
          style: const TextStyle(fontSize: 13, color: Color(0xff777777)),
          children: [
            TextSpan(text: '$title '),
            TextSpan(text: value, style: TextStyle(color: color)),
            if (suffix.isNotEmpty)
              TextSpan(
                  text: '   $suffix',
                  style: const TextStyle(color: Colors.black)),
          ])),
    );

const _ink = Color(0xff333333);
const _label = Color(0xff666666);
const _figure = TextStyle(
  fontFamily: 'DIN Alternate',
  fontFeatures: [FontFeature.tabularFigures()],
  fontWeight: FontWeight.w700,
  fontSize: 16,
  color: _ink,
  height: 1.1,
);

Color _quoteTint(double difference) => difference == 0
    ? _ink
    : difference > 0
        ? const Color(0xffff0000)
        : const Color(0xff009900);

Widget _reading(String name, String value, {Color color = _ink}) => Expanded(
      child: Row(children: [
        FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(name,
                style: const TextStyle(fontSize: 13.5, color: _label))),
        const SizedBox(width: 3),
        Expanded(
          child: FittedBox(
            alignment: Alignment.centerRight,
            fit: BoxFit.scaleDown,
            child: RichText(
                text: TextSpan(
                    text: value, style: _figure.copyWith(color: color))),
          ),
        ),
      ]),
    );

Widget _summary(
    String price, String change, Color color, List<List<Widget>> columns) {
  Widget line(String text, double size) => Expanded(
        flex: size > 20 ? 2 : 1,
        child: FittedBox(
          alignment: Alignment.centerLeft,
          fit: BoxFit.scaleDown,
          child:
              Text(text, style: _figure.copyWith(color: color, fontSize: size)),
        ),
      );
  return SizedBox(
    height: 70,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
            flex: 10,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [line(price, 28), line(change, 14.5)])),
        for (final cells in columns) ...[
          const SizedBox(width: 11),
          Expanded(
              flex: columns.length == 3 ? 10 : 14,
              child: Column(children: cells)),
        ],
      ]),
    ),
  );
}

class _Header extends StatefulWidget {
  const _Header(this.quote, {required this.showQuoteHeader});
  final bool showQuoteHeader;
  final FuturesQuote quote;
  @override
  State<_Header> createState() => _HeaderState();
}

class _HeaderState extends State<_Header> {
  bool expanded = false;
  @override
  Widget build(BuildContext context) {
    final quote = widget.quote;
    final format = quote.instrument.format;
    final delta = quote.last - quote.previousSettlement;
    final sign = delta > 0 ? '+' : '';
    Color tint(double? price) => _direction(
        (price ?? quote.previousSettlement) - quote.previousSettlement);
    Widget price(String title, String key) {
      final p = quote.field(key);
      if (p == null || p <= 0) return _reading(title, '--');
      return _reading(title, format(p),
          color: _quoteTint(p - quote.previousSettlement));
    }

    Widget detail(String title, String key) {
      final price = quote.field(key);
      if (price == null || price <= 0) return _field(title, '--');
      return _field(title, format(price),
          color: key == 'qrspj' ? _ink : tint(price));
    }

    Widget count(String name, String key) {
      final n = quote.count(key);
      if (n == null) return _reading(name, '--');
      if (n.abs() < 100000) return _reading(name, '$n');
      final wan = n / 10000;
      return _reading(name, '${wan.toStringAsFixed(wan.abs() < 100 ? 2 : 1)}万');
    }

    final high = quote.field('h'), low = quote.field('l');
    final amplitude = high != null && low != null && high >= low && low > 0
        ? '${((high - low) * 100 / quote.previousSettlement).toStringAsFixed(2)}%'
        : '--';
    Widget depth(bool bid, int level) {
      final title = '${bid ? "买" : "卖"}$level';
      final book = quote.depth(bid, level);
      if (book == null) return _field(title, '--');
      return _field(title, format(book.$1),
          suffix: '${book.$2}手', color: tint(book.$1));
    }

    Widget level(int i) => Row(children: [
          Expanded(child: depth(false, i)),
          Expanded(child: depth(true, i))
        ]);
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _note(
              '东方财富快照 · ${stamp(quote.time, 19)} 北京时间 · ${quote.instrument.unit} · 可能延迟'),
          if (widget.showQuoteHeader) ...[
            _summary(
              format(quote.last),
              '$sign${format(delta)}  $sign${(100 * delta / quote.previousSettlement).toStringAsFixed(2)}%',
              _quoteTint(delta),
              [
                [price('高', 'h'), price('低', 'l'), price('开', 'o')],
                [
                  _reading('振幅', amplitude),
                  price('昨结', 'zjsj'),
                  price('今结', 'jjsj')
                ],
                [count('量', 'vol'), count('持仓', 'ccl'), count('日增', 'rz')],
              ],
            ),
            const Divider(height: 1, thickness: .5, color: Color(0xffe8e8e8)),
          ],
          Semantics(
              button: true,
              expanded: expanded,
              label: '展开盘口详情',
              child: InkWell(
                  onTap: () => setState(() => expanded = !expanded),
                  child: Row(children: [
                    Expanded(child: level(1)),
                    Icon(expanded ? Icons.expand_less : Icons.expand_more,
                        size: 20, color: _colors.textColor),
                  ]))),
          if (expanded) ...[
            for (var i = 2; i <= 5; i++)
              if (quote.depth(true, i) != null || quote.depth(false, i) != null)
                Padding(
                    padding: const EdgeInsets.only(right: 20, top: 3),
                    child: level(i)),
            const Divider(height: 8),
            Row(children: [
              Expanded(child: detail('涨停', 'zt')),
              Expanded(child: detail('跌停', 'dt')),
              Expanded(child: detail('昨收', 'qrspj'))
            ]),
            _note('涨跌按昨结计算 · 仅展示当前快照提供的有效档位'),
            if (widget.showQuoteHeader)
              _note(
                  '成交量 ${quote.count("vol") ?? "--"}手 · 持仓 ${quote.count("ccl") ?? "--"}手 · 日增 ${quote.count("rz") ?? "--"}手'),
          ],
          const SizedBox(height: 4),
        ]));
  }
}

/// These feeds have sampled prices, not an execution tape or a book. Compute
/// only the extrema of the displayed minute samples, never session OHLC.
class _QuoteSummary extends StatelessWidget {
  const _QuoteSummary(this.instrument, this.data,
      {required this.showQuoteHeader});
  final bool showQuoteHeader;
  final Instrument instrument;
  final List<MinutePrice> data;
  @override
  Widget build(BuildContext context) {
    final format = instrument.format;
    final source = _note(
        '新浪财经 · ${instrument.cfd ? "CFD" : "汇率"}分钟报价 ${stamp(data.last.time, 16)} 北京时间 · ${showQuoteHeader ? "" : "${instrument.unit} · "}可能延迟');
    if (!showQuoteHeader) return source;

    final first = data.first.price;
    final change = data.last.price - first;
    final prices = data.map((e) => e.price);
    final high = prices.reduce(math.max), low = prices.reduce(math.min);
    final sign = change > 0 ? '+' : '';
    final color = _quoteTint(change);
    final percent =
        (100 * change / first).toStringAsFixed(instrument.forex ? 4 : 3);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        source,
        _summary(
          format(data.last.price),
          '$sign${format(change)}  $sign$percent%',
          color,
          [
            [
              _reading('区间最高', format(high), color: _quoteTint(high - first)),
              _reading('区间最低', format(low), color: _quoteTint(low - first)),
              _reading('区间首价', format(first)),
            ],
            [
              _reading('较首价', '$sign${format(change)}', color: color),
              _reading('样本', '${data.length}条'),
              Expanded(
                  child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(instrument.unit,
                          style:
                              const TextStyle(color: _label, fontSize: 13)))),
            ]
          ],
        ),
        _note(
            '报价区间 ${stamp(data.first.time, 16).substring(5)} 至 ${stamp(data.last.time, 16).substring(5)} · 涨跌按区间首价计算'),
      ]),
    );
  }
}
