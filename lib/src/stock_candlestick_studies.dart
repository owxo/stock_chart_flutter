part of 'stock_candlestick_chart.dart';

enum _MainStudy {
  none('不显示指标'),
  ma('均线'),
  expma('EXPMA'),
  boll('BOLL'),
  ene('ENE');

  const _MainStudy(this.label);
  final String label;
}

enum _SubStudy {
  volume('成交量', ''),
  macd('MACD', ''),
  kdj('KDJ', '(9, 3, 3)'),
  rsi('RSI', '(6, 12, 24)'),
  wr('WR', '(10, 6)');

  const _SubStudy(this.label, this.parameters);
  final String label;
  final String parameters;
}

class _StudyLine {
  _StudyLine(this.name, this.color, int length)
      : values = List<double?>.filled(length, null);

  final String name;
  final Color color;
  final List<double?> values;
  double? at(int index) => _point(values, index);
  String reading(int index, int digits) =>
      '$name:${at(index)?.toStringAsFixed(digits) ?? '—'}';
}

// Choices belong to one chart. The same calculated series drives the paths,
// scale and legend, even when both lower panes show the same indicator.
class _CandleStudies {
  _MainStudy main = _MainStudy.ma;
  _SubStudy first = _SubStudy.volume;
  _SubStudy second = _SubStudy.macd;
  final _series = <Enum, List<_StudyLine>>{};

  void clearSeries() => _series.clear();

  List<_StudyLine> lines(CandlestickChartWithPanes chart, Enum indicator) =>
      _series.putIfAbsent(indicator, () => _calculate(chart, indicator));

  List<_StudyLine> _calculate(CandlestickChartWithPanes chart, Enum indicator) {
    final data = chart.data;
    final theme = chart.theme;
    bool missing(double value) =>
        !value.isFinite || (chart.zeroIsMissing && value == 0);
    _StudyLine line(String name, Color color) =>
        _StudyLine(name, color, data.length);
    final ink = chart._lightSurface ? const Color(0xFF323232) : theme.textColor;
    const orange = Color(0xFFFF7034);
    const pink = Color(0xFFDB397A);
    switch (indicator) {
      case _MainStudy.expma:
        final lines = [
          line('EXP1', _maColor(theme, 0)),
          line('EXP2', _maColor(theme, 1))
        ];
        for (final (series, period) in [(lines.first, 12), (lines.last, 50)]) {
          double? ema;
          for (var i = 0; i < data.length; i++) {
            if (chart.resetIndices.contains(i)) ema = null;
            final close = data[i].close;
            if (missing(close)) {
              ema = null;
              continue;
            }
            ema = ema == null ? close : ema + (close - ema) * 2 / (period + 1);
            series.values[i] = ema;
          }
        }
        return lines;
      case _MainStudy.boll:
      case _MainStudy.ene:
        final boll = indicator == _MainStudy.boll;
        final period = boll ? 20 : 10;
        final middle = line(boll ? 'MID' : 'ENE', _maColor(theme, 3));
        final up = line('UP', theme.bullColor);
        final down = line('LOW', theme.bearColor);
        for (var i = 0, start = 0; i < data.length; i++) {
          if (chart.resetIndices.contains(i)) start = i;
          if (missing(data[i].close)) start = i + 1;
          final first = i + 1 - period;
          if (first < start) continue;
          // Welford's recurrence avoids cancellation on nearly flat prices.
          var mean = 0.0;
          var sumSquares = 0.0;
          for (var j = first; j <= i; j++) {
            final delta = data[j].close - mean;
            mean += delta / (j - first + 1);
            sumSquares += delta * (data[j].close - mean);
          }
          final width = 2 * math.sqrt(math.max(0, sumSquares) / period);
          final upper = boll ? mean + width : mean * 1.11;
          final lower = boll ? mean - width : mean * 0.91;
          middle.values[i] = boll ? mean : (upper + lower) / 2;
          up.values[i] = upper;
          down.values[i] = lower;
        }
        return [middle, up, down];
      case _SubStudy.kdj:
      case _SubStudy.wr:
        final kdj = indicator == _SubStudy.kdj;
        final lines = kdj
            ? [line('K', orange), line('D', pink), line('J', ink)]
            : [line('WR1', orange), line('WR2', pink)];
        var k = 50.0;
        var d = 50.0;
        for (var i = 0, start = 0; i < data.length; i++) {
          final bar = data[i];
          if (chart.resetIndices.contains(i)) start = i;
          if (missing(bar.high) || missing(bar.low) || missing(bar.close)) {
            start = i + 1;
            continue;
          }
          if (i == start) k = d = 50;
          for (final period in kdj ? const [9] : const [10, 6]) {
            final first = i + 1 - period;
            if (first < start) continue;
            var low = bar.low;
            var high = bar.high;
            for (var j = first; j < i; j++) {
              low = math.min(low, data[j].low);
              high = math.max(high, data[j].high);
            }
            if (high <= low) continue;
            if (kdj) {
              final rsv = 100 * (bar.close - low) / (high - low);
              k = (2 * k + rsv) / 3;
              d = (2 * d + k) / 3;
              lines[0].values[i] = k;
              lines[1].values[i] = d;
              lines[2].values[i] = 3 * k - 2 * d;
            } else {
              lines[period == 10 ? 0 : 1].values[i] =
                  100 * (high - bar.close) / (high - low);
            }
          }
        }
        return lines;
      case _SubStudy.rsi:
        final lines = [
          line('RSI1', orange),
          line('RSI2', pink),
          line('RSI3', ink)
        ];
        for (final (series, period) in [
          (lines[0], 6),
          (lines[1], 12),
          (lines[2], 24)
        ]) {
          var gain = 0.0;
          var movement = 0.0;
          var count = 0;
          for (var i = 1; i < data.length; i++) {
            final previous = data[i - 1].close;
            final close = data[i].close;
            if (chart.resetIndices.contains(i) ||
                missing(previous) ||
                missing(close)) {
              gain = movement = 0;
              count = 0;
              continue;
            }
            final change = close - previous;
            // Seed with a full mean, then apply Wilder smoothing.
            final divisor = math.min(++count, period);
            gain += (math.max(0.0, change) - gain) / divisor;
            movement += (change.abs() - movement) / divisor;
            if (count >= period && movement > 0) {
              series.values[i] = gain / movement * 100;
            }
          }
        }
        return lines;
      default:
        // MA, MACD and volume have dedicated paths and readouts.
        return const [];
    }
  }
}

void _showStudySheet(
  BuildContext context,
  CandlestickChartWithPanes chart,
  _CandleStudies studies, {
  required bool main,
  required ValueChanged<VoidCallback> onChange,
}) {
  final wide =
      context.getInheritedWidgetOfExactType<CandlestickWideScope>() != null;
  final tr = chart._tr;
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    barrierColor: const Color(0x99000000),
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12))),
    builder: (sheetContext) => Directionality(
        textDirection: tr.direction,
        child: StatefulBuilder(
          builder: (context, repaint) {
            Widget choices<T extends Enum>(
                String title,
                T active,
                List<T> items,
                String Function(T) label,
                ValueChanged<T> select) {
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(tr(title),
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 12),
                    LayoutBuilder(builder: (context, constraints) {
                      final columns = constraints.maxWidth < 254 ? 2 : 3;
                      final width =
                          (constraints.maxWidth - (columns - 1) * 8) / columns;
                      return Wrap(spacing: 8, runSpacing: 8, children: [
                        for (final item in items)
                          SizedBox(
                            width: width,
                            height: 36,
                            child: Semantics(
                              selected: active == item,
                              child: TextButton(
                                style: TextButton.styleFrom(
                                  backgroundColor: active == item
                                      ? const Color(0xFFFFE9EA)
                                      : const Color(0xFFF5F5F5),
                                  foregroundColor: active == item
                                      ? const Color(0xFFFF2737)
                                      : const Color(0xFF626262),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(4)),
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 4),
                                  textStyle: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w400),
                                ),
                                onPressed: () {
                                  onChange(() => select(item));
                                  if (main) {
                                    Navigator.pop(sheetContext);
                                  } else {
                                    repaint(() {});
                                  }
                                },
                                child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(tr(label(item)))),
                              ),
                            ),
                          ),
                      ]);
                    }),
                  ]);
            }

            final available = [
              if (chart.showVolume) _SubStudy.volume,
              if (chart.indicatorLabel?.startsWith('MACD') == true)
                _SubStudy.macd,
              _SubStudy.kdj,
              _SubStudy.rsi,
              _SubStudy.wr,
            ];
            String subLabel(_SubStudy item) =>
                item == _SubStudy.volume ? chart.volumeLabel : item.label;
            return SafeArea(
              top: false,
              child: DefaultTextStyle(
                style: const TextStyle(color: Color(0xFF292929), fontSize: 14),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(
                    height: 64,
                    width: double.infinity,
                    child: Stack(alignment: Alignment.center, children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 52),
                        child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(tr(main ? 'K线主图快捷设置' : 'K线指标切换'),
                                style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w600))),
                      ),
                      Positioned(
                          right: 4,
                          child: IconButton(
                            tooltip: tr('关闭'),
                            onPressed: () => Navigator.pop(sheetContext),
                            icon: const Icon(Icons.close,
                                color: Color(0xFF999999)),
                          )),
                    ]),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                      child: Column(children: [
                        if (main)
                          choices(
                              '主图指标',
                              studies.main,
                              _MainStudy.values,
                              (item) => item.label,
                              (item) => studies.main = item)
                        else ...[
                          if (chart.showVolume) ...[
                            choices('第一副图', studies.first, available, subLabel,
                                (item) => studies.first = item),
                            const SizedBox(height: 24),
                          ],
                          if (!wide || !chart.showVolume)
                            choices(
                                chart.showVolume ? '第二副图' : '第一副图',
                                studies.second,
                                available,
                                subLabel,
                                (item) => studies.second = item),
                        ],
                      ]),
                    ),
                  ),
                ]),
              ),
            );
          },
        )),
  );
}
