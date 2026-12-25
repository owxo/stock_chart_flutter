part of 'stock_candlestick_chart.dart';

const _candlePriceAxisWidth = 42.0;
const _wideDateHeight = 16.5;

// Only the quote overlay opts into a single, larger study pane. A wide
// desktop chart or a short inline chart keeps its configured layout.
class CandlestickWideScope extends InheritedWidget {
  const CandlestickWideScope({super.key, required super.child});

  @override
  bool updateShouldNotify(CandlestickWideScope oldWidget) => false;
}

extension _GapAverages on _CandlestickPainter {
  // Look back only as far as the first visible MA segment can reach.
  // Adjusted prices, flat windows and windows containing both sides of a
  // break keep their ordinary scale. No observations or indicators change.
  Set<int> _crossGapAverages() {
    if (!showFocusLabels ||
        !zeroIsMissing ||
        maPeriods.isEmpty ||
        !viewport.containsBar(viewport.firstIndex)) {
      return const {};
    }
    final first = viewport.firstIndex;
    final oldest = math.max(
        _validFrom[first], viewport.pathStart + 1 - maPeriods.reduce(math.max));
    var gap = first;
    while (gap > oldest) {
      final from = data[gap - 1].time;
      final to = data[gap].time;
      final days = DateTime.utc(to.year, to.month, to.day)
          .difference(DateTime.utc(from.year, from.month, from.day))
          .inDays;
      if (days >= 90) break;
      gap--;
    }
    if (gap <= oldest) return const {};
    final (low, high, _) = _candleRange;
    if (high <= low) return const {};

    final crowded = <int>{};
    for (final period in maPeriods) {
      if (viewport.pathStart + 1 - period >= gap) continue;
      // Include the segment ending at the first wholly post-gap average.
      final (bottom, top) = viewport.includeLine(low, high,
          (i) => i <= gap + period - 1 ? _averageAt(i, period) : null);
      // Only fold an MA if that line alone reduces the entire OHLC span
      // to less than a tenth of the combined price range.
      if (top - bottom > 10 * (high - low)) crowded.add(period);
    }
    return crowded;
  }
}

class CandlestickChartWithPanes extends StockCandlestickChart {
  const CandlestickChartWithPanes({
    super.key,
    required super.data,
    super.locale,
    required super.theme,
    required this.firstIndicator,
    required this.secondIndicator,
    this.indicatorLabel,
    this.indicatorStatus,
    this.priceBasis,
    this.periodLabel,
    this.minutePeriod,
    this.priceDecimals = 2,
    this.candleDecimals,
    this.closeDecimals,
    this.closeNotes,
    this.zeroIsMissing = false,
    this.embedded = false,
    this.showVolume = true,
    this.volumeUnit = '',
    this.volumeLabel = '成交量',
    this.resetIndices = const {},
  }) : super(
          initialCandleWidth: embedded ? 5 : 10,
          candleGap: embedded ? 1 : 2,
          minCandleWidth: embedded ? 2 : 4,
          // Keep the readout's row even when unfocused so the price plot
          // doesn't jump when a pointer enters or leaves a short pane.
          padding: embedded
              ? const EdgeInsets.fromLTRB(4, 0, 8, 28)
              : const EdgeInsets.fromLTRB(6, 16, _candlePriceAxisWidth, 16),
          maPeriods: indicatorStatus == null ? const [5, 10, 20, 30] : const [],
        );

  final List<double?> firstIndicator;
  final List<double?> secondIndicator;
  final String? indicatorLabel;

  /// Replaces the average legend while the inputs are not yet reliable.
  final String? indicatorStatus;
  final String? priceBasis;

  /// Optional interval shown in the embedded legend, e.g. 日线, 周线 or 月线.
  final String? periodLabel;

  /// Intraday bar length. When set, include the exchange time on the axis.
  final int? minutePeriod;
  final int priceDecimals;
  final List<int>? candleDecimals;

  /// Precision and optional explanation of each close in [data].
  final List<int>? closeDecimals;
  final List<String?>? closeNotes;

  // Only enabled for raw feeds whose price precision can erase a quote.
  // Zero and negative adjusted values remain valid prices.
  final bool zeroIsMissing;

  /// Place volume directly below price in the embedded quote chart.
  final bool embedded;

  /// Hide the pane for indices with no applicable volume or turnover.
  final bool showVolume;

  /// Unit of the raw volume in [data]. The embedded legend abbreviates
  /// large quantities and retains the original amount in its tooltip.
  final String volumeUnit;
  final String volumeLabel;

  /// First candles on a new price basis. Lines must not bridge these dates.
  final Set<int> resetIndices;

  // Size once per chart build from the full history so that panning over a
  // power of ten cannot change the viewport or the pointer's anchor.
  EdgeInsets get _pricePadding {
    if (embedded || data.isEmpty) return padding;
    var peak = 0.0;
    var precision = priceDecimals;
    for (final bar in data) {
      peak = math.max(peak, math.max(bar.high.abs(), bar.low.abs()));
      peak = math.max(peak, math.max(bar.open.abs(), bar.close.abs()));
    }
    for (final digits in candleDecimals ?? const <int>[]) {
      precision = math.max(precision, digits);
    }
    for (final digits in closeDecimals ?? const <int>[]) {
      precision = math.max(precision, digits);
    }
    // Allow for the upper margin and the decimal point. Six digits fit the
    // usual 42 px lane. Reserve six more pixels per extra digit at 10 px.
    final digits = (peak * 1.05).toStringAsFixed(0).length + precision;
    if (digits <= 6) return padding;
    return padding.copyWith(
        right: padding.right + 6.0 * (digits - 6).clamp(0, 6));
  }

  Widget _buildPanes(
    _CandlestickPainter price,
    VoidCallback toggleAverages,
    _CandleStudies? studies,
    void Function({required bool main}) choose,
  ) {
    final viewport = price.viewport;
    final selectedIndex = price.selectedIndex;
    Widget lower(_SubStudy selected) {
      final canSwitch =
          studies != null && indicatorLabel?.startsWith('MACD') == true;
      void open() => choose(main: false);
      if (selected == _SubStudy.volume && showVolume) {
        return _buildVolume(price, canSwitch ? open : null);
      }
      if (!canSwitch ||
          selected == _SubStudy.macd ||
          selected == _SubStudy.volume) {
        return _buildIndicator(
            viewport, selectedIndex, canSwitch ? open : null);
      }
      final lines = studies.lines(this, selected);
      final index = selectedIndex ?? viewport.lastIndex;
      return _labeledPane(
        viewport,
        background: theme.backgroundColor,
        chart: CustomPaint(
            painter: _IndicatorPainter(
          first: lines[0].values,
          second: lines[1].values,
          lines: lines,
          viewport: viewport,
          selectedIndex: selectedIndex,
          crosshairColor: theme.crosshairColor,
          label: null,
          macdTheme: theme,
          resetIndices: resetIndices,
        )),
        label: Row(children: [
          _tag(selected.label, onTap: open),
          _reading(selected.parameters, _legendInk),
          for (final line in lines)
            _reading(line.reading(index, 2), line.color),
        ]),
      );
    }

    final divider = embedded
        ? const Divider(
            height: 1,
            thickness: 0.5,
            indent: 3.5,
            endIndent: 4,
            color: Color(0xFFE8E8E8))
        : const Divider(height: 1, color: Color(0xFFE6E6E6));
    final wide = price.wide;
    final volume = showVolume
        ? Expanded(
            flex: wide
                ? 75
                : embedded
                    ? 96
                    : 24,
            child: lower(studies?.first ?? _SubStudy.volume),
          )
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          flex: wide
              ? 208
              : embedded
                  ? 318
                  : 58,
          child: _withAverageLegend(price, toggleAverages,
              studies?.main ?? _MainStudy.ma, () => choose(main: true)),
        ),
        if (embedded && volume != null) ...[divider, volume],
        if (!wide || !showVolume) ...[
          divider,
          Expanded(
            flex: wide
                ? 75
                : embedded
                    ? 108
                    : 18,
            child: lower(studies?.second ?? _SubStudy.macd),
          ),
        ],
        if (!embedded && volume != null) ...[divider, volume],
      ],
    );
  }

  Widget _buildIndicator(
      _CandlestickViewport viewport, int? selectedIndex, VoidCallback? open) {
    final index = selectedIndex ?? viewport.lastIndex;
    final macd = embedded &&
        indicatorStatus == null &&
        indicatorLabel?.startsWith('MACD') == true &&
        viewport.containsBar(index);
    final plot = CustomPaint(
      painter: _IndicatorPainter(
        first: firstIndicator,
        second: secondIndicator,
        viewport: viewport,
        selectedIndex: selectedIndex,
        crosshairColor: theme.crosshairColor,
        label: indicatorStatus == null && !macd ? indicatorLabel : null,
        macdTheme: macd ? theme : null,
        resetIndices: resetIndices,
      ),
      // Use the theme's font fallback for the pending caption.
      child: indicatorStatus != null && indicatorLabel != null
          ? Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(indicatorLabel!,
                    style: TextStyle(fontSize: 11, color: theme.textColor)),
              ),
            )
          : null,
    );
    if (!macd) return plot;
    final dif = _point(firstIndicator, index);
    final dea = _point(secondIndicator, index);
    final histogram = _histogramAt(firstIndicator, secondIndicator, index);
    String format(double? value) => value == null
        ? '—'
        : value != 0 && value.abs() < .0005
            ? value.toStringAsPrecision(3)
            : value.toStringAsFixed(3);
    return _labeledPane(
      viewport,
      background: theme.backgroundColor,
      chart: plot,
      label: Row(children: [
        _tag(indicatorLabel!.split(' · ').first, compact: true, onTap: open),
        _reading('DIF:${format(dif)}', _maColor(theme, 0)),
        _reading('DEA:${format(dea)}', _maColor(theme, 2)),
        _reading(
            'MACD:${format(histogram)}',
            histogram == null || histogram == 0
                ? theme.textColor
                : histogram > 0
                    ? theme.bullColor
                    : theme.bearColor),
      ]),
    );
  }

  bool get _lightSurface => theme.backgroundColor.computeLuminance() > 0.5;
  Color get _legendInk => _lightSurface ? Colors.black : theme.textColor;

  // At 3x the legend glyphs are 27 px tall for digits and 34 px for CJK.
  // Override Material's default letter spacing so all four MAs fit one row.
  TextStyle _legendStyle(Color color) => TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        letterSpacing: 0,
        height: 1.25,
        color: color,
      );

  Widget _tag(String text, {bool compact = false, VoidCallback? onTap}) {
    final child = Container(
      margin: const EdgeInsets.only(right: 3.5),
      padding: EdgeInsets.symmetric(
          horizontal: compact || onTap != null ? 5 : 10.75, vertical: 1.5),
      decoration: BoxDecoration(
        color: _lightSurface
            ? const Color(0xFFF2F2F2)
            : theme.textColor.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(2),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(text,
            style: _legendStyle(
                _lightSurface ? const Color(0xFF323232) : theme.textColor)),
        if (onTap != null)
          Icon(Icons.arrow_drop_down,
              size: 15,
              color: _lightSurface ? const Color(0xFF666666) : theme.textColor),
      ]),
    );
    if (onTap == null) return child;
    return Semantics(
        button: true,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
              behavior: HitTestBehavior.opaque, onTap: onTap, child: child),
        ));
  }

  Widget _reading(String text, Color color, {TextDirection? direction}) =>
      Padding(
        padding: const EdgeInsets.only(right: 6.25),
        child: Text(text, textDirection: direction, style: _legendStyle(color)),
      );

  Widget _withAverageLegend(_CandlestickPainter price, VoidCallback toggle,
      _MainStudy study, VoidCallback open) {
    final chart = price._priceWidget();
    final viewport = price.viewport;
    final colors = theme.maColors;
    if (colors.isEmpty || data.isEmpty || viewport.width <= 0) return chart;
    final crowded = price._crowdedAverages;
    final index = price.selectedIndex ?? viewport.lastIndex;
    String average(int period) {
      if (!viewport.containsBar(index)) return '—';
      return price
              ._averageAt(index, period)
              ?.toStringAsFixed(price._decimalsAt(index)) ??
          '—';
    }

    return _labeledPane(
      viewport,
      background: theme.backgroundColor,
      chart: chart,
      labelInset:
          embedded ? const EdgeInsets.only(bottom: 1.5) : EdgeInsets.zero,
      labelHeight: price.wide ? math.min(30, viewport.height * .13) : null,
      trailing: crowded.isEmpty
          ? null
          : TextButton(
              onPressed: toggle,
              style: TextButton.styleFrom(
                foregroundColor: theme.lineColor,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(72, 24),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                _tr(price.showAllAverages ? '收起 MA{0}' : '显示 MA{0}',
                    [crowded.join('/')]),
                style: const TextStyle(fontSize: 12),
              ),
            ),
      label: Row(
        children: [
          if (indicatorStatus case final status?)
            Text(status,
                style: TextStyle(fontSize: 11, color: theme.textColor)),
          if (embedded && indicatorStatus == null)
            _tag(_tr(study == _MainStudy.none ? '主图' : study.label),
                onTap: open),
          if (embedded && indicatorStatus == null && periodLabel != null)
            _reading(
              minutePeriod == null ? _tr(periodLabel!) : periodLabel!,
              switch (periodLabel) {
                '周线' || '月线' => const Color(0xFFFDAE1D),
                _ => _legendInk,
              },
            ),
          for (final line in price.overlay)
            _reading(line.reading(index, price._decimalsAt(index)), line.color),
          for (var i = 0; i < price.maPeriods.length; i++)
            if (!price._hidden(maPeriods[i]))
              if (embedded)
                _reading(
                    "${i == 0 ? 'MA' : ''}${maPeriods[i]}:${average(maPeriods[i])}",
                    colors[i % colors.length])
              else ...[
                if (i > 0) const SizedBox(width: 14),
                SizedBox(
                  width: 14,
                  height: 3,
                  child: ColoredBox(color: colors[i % colors.length]),
                ),
                const SizedBox(width: 4),
                Text('MA${maPeriods[i]}',
                    style: TextStyle(fontSize: 11, color: theme.textColor)),
              ],
          if (priceBasis case final basis?) ...[
            if (!embedded || indicatorStatus != null) const SizedBox(width: 14),
            Text(_tr(basis),
                style: embedded
                    ? _legendStyle(_legendInk)
                    : TextStyle(fontSize: 11, color: theme.textColor)),
          ],
        ],
      ),
    );
  }

  String _compactQuantity(double? value, {bool showUnit = true}) {
    if (value == null) return '—';
    final tr = _tr;
    final unit = showUnit ? tr.unitSuffix(volumeUnit) : '';
    if (tr.compactThousands(value) case final text?) {
      return '${tr.ltrValue(text)}$unit';
    }
    if (value >= 1e8) {
      return '${(value / 1e8).toStringAsFixed(2)}${tr('亿')}$unit';
    }
    if (value >= 1e4) {
      return '${(value / 1e4).toStringAsFixed(2)}${tr('万')}$unit';
    }
    final digits = value == value.truncateToDouble() ? 0 : 2;
    final number = value > 0 && value < 0.005
        ? value.toStringAsPrecision(3)
        : value.toStringAsFixed(digits);
    return '${tr.ltrValue(number)}$unit';
  }

  Widget _buildVolume(_CandlestickPainter price, VoidCallback? open) {
    final viewport = price.viewport;
    final selectedIndex = price.selectedIndex;
    // Measure the peak of actual visible bars separately from the MA paths.
    var peak = 0.0;
    for (var i = viewport.firstIndex; i <= viewport.lastIndex; i++) {
      peak = math.max(peak, _validVolume(data[i]) ?? 0);
    }
    // A moving average can exceed every visible bar when a large volume
    // just left the window. Scale the paths and bars together.
    final averages = embedded && indicatorStatus == null
        ? _VolumeAverages(data, resetIndices)
        : null;
    var ceiling = peak;
    if (averages != null) {
      for (final period in _VolumeAverages.periods) {
        ceiling =
            viewport.includeLine(0, ceiling, (i) => averages.at(i, period)).$2;
      }
    }
    final bars = CustomPaint(
      painter: _VolumePainter(
        candles: data,
        peak: ceiling,
        // The guide represents half the largest visible *bar*. Its screen
        // position also accounts for averages that extend above that bar.
        halfTick: embedded && peak > 0
            ? (
                label: _compactQuantity(peak / 2, showUnit: false),
                fraction: peak / ceiling / 2
              )
            : null,
        fonts: price.fontFamilyFallback,
        embedded: embedded,
        averages: averages,
        zeroIsMissing: zeroIsMissing,
        viewport: viewport,
        selectedIndex: selectedIndex,
        theme: theme,
      ),
    );
    if (data.isEmpty || viewport.width <= 0) return bars;
    // The pane rescales to the tallest bar. Its height alone cannot reveal
    // an incoming trade when the latest candle is already the tallest.
    final index = selectedIndex ?? viewport.lastIndex;
    if (!viewport.containsBar(index)) return bars;
    final candle = data[index];
    final date = selectedIndex == null && index < data.length - 1
        ? '  ·  ${candle.time.toIso8601String().substring(0, minutePeriod == null ? 10 : 16).replaceFirst('T', ' ')}'
        : '';
    final volume = _validVolume(candle);
    var amount = '—';
    if (volume != null) {
      final value = volume == volume.truncateToDouble()
          ? volume.toStringAsFixed(0)
          : volume.toString();
      amount = volumeUnit.isEmpty ? value : '$value ${_tr(volumeUnit)}';
    }

    final label = _tr(volumeLabel);
    final shortLabel = _tr(volumeLabel == '成交额' ? '额' : '量');
    final style = TextStyle(fontSize: 11, color: theme.textColor);
    final ratio =
        volume != null && volume > 0 && peak > 0 ? volume / peak : null;
    return LayoutBuilder(builder: (context, bounds) {
      // Keep the volume bars off the divider without using up the plot
      // area on a short landscape chart.
      final inset = embedded && bounds.maxHeight >= 72
          ? const EdgeInsets.only(top: 1, bottom: 2)
          : EdgeInsets.zero;
      final height = bounds.maxHeight - _labelHeight(viewport) - inset.vertical;
      String? share;
      if (ratio != null && height > 0 && ratio * height < 1) {
        final percent = ratio * 100;
        share = percent < 0.0001 ? '<0.0001' : percent.toStringAsFixed(4);
      }
      final shareLabel = share == null ? null : _tr('占可见峰值 {0}%', [share]);
      return _labeledPane(
        viewport,
        background: embedded ? theme.backgroundColor : const Color(0xFFF5F5F5),
        chart: inset == EdgeInsets.zero
            ? bars
            : Padding(padding: inset, child: bars),
        labelInset:
            embedded ? const EdgeInsets.only(left: 4, top: 2) : EdgeInsets.zero,
        label: embedded
            ? Row(children: [
                _tag(label, onTap: open),
                Tooltip(
                    message: '$label  $amount$date',
                    child: _reading('$shortLabel:${_compactQuantity(volume)}',
                        _maColor(theme, 0),
                        direction: _tr.direction)),
                if (averages != null)
                  for (final period in _VolumeAverages.periods)
                    _reading(
                        "${period == 5 ? 'MA' : ''}$period:${_compactQuantity(averages.at(index, period), showUnit: _tr.isCjk)}",
                        _maColor(theme, period == 5 ? 0 : 1)),
                if (shareLabel != null)
                  Text(shareLabel, style: style)
                else if (date.isNotEmpty)
                  Text(date, style: style),
              ])
            : Row(children: [
                Text('$label  $amount$date', style: style),
                if (shareLabel != null) Text('  ·  $shareLabel', style: style),
              ]),
      );
    });
  }

  double _labelHeight(_CandlestickViewport viewport) =>
      math.min(20.0, viewport.height * 0.12);

  // Keep the readout outside the plot so it never obscures the highest
  // candle, average or volume bar, even with a narrow viewport.
  Widget _labeledPane(
    _CandlestickViewport viewport, {
    required Color background,
    required Widget chart,
    required Widget label,
    double? labelHeight,
    EdgeInsets labelInset = EdgeInsets.zero,
    Widget? trailing,
  }) {
    return ColoredBox(
      color: background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            // Leave room for an 11 px label in a phone's landscape view,
            // even when a quote status line shares the available height.
            height: trailing == null
                ? labelHeight ?? _labelHeight(viewport)
                : math.min(32.0, viewport.height * 0.16),
            child: Padding(
              padding: EdgeInsets.symmetric(
                      horizontal: embedded ? 3.5 : viewport.left) +
                  labelInset,
              child: Row(
                children: [
                  Expanded(
                    child: FittedBox(
                      alignment: Alignment.centerLeft,
                      fit: BoxFit.scaleDown,
                      child: label,
                    ),
                  ),
                  if (trailing != null)
                    ConstrainedBox(
                      constraints:
                          BoxConstraints(maxWidth: viewport.width * 0.4),
                      child: FittedBox(fit: BoxFit.scaleDown, child: trailing),
                    ),
                ],
              ),
            ),
          ),
          Expanded(child: chart),
        ],
      ),
    );
  }
}

double? _validVolume(CandleData candle) {
  final volume = candle.volume;
  return volume != null && volume.isFinite && volume >= 0 ? volume : null;
}

Color _maColor(StockChartTheme theme, int index) => theme.maColors.isEmpty
    ? theme.textColor
    : theme.maColors[index % theme.maColors.length];

double? _point(List<double?> values, int index) {
  final value = values.elementAtOrNull(index);
  return value != null && value.isFinite ? value : null;
}

double? _histogramAt(List<double?> first, List<double?> second, int index) {
  final dif = _point(first, index);
  final dea = _point(second, index);
  if (dif == null || dea == null) return null;
  final value = 2 * (dif - dea);
  return value.isFinite ? value : null;
}

// Read only the short windows needed for the visible path and legend.
// A missing counter or a change in share capital restarts the warm-up.
class _VolumeAverages {
  const _VolumeAverages(this.data, this.resets);

  static const periods = [5, 10];
  final List<CandleData> data;
  final Set<int> resets;

  double? at(int index, int period) {
    final first = index + 1 - period;
    if (first < 0) return null;
    var sum = 0.0;
    for (var i = first; i <= index; i++) {
      if (i > first && resets.contains(i)) return null;
      final volume = _validVolume(data[i]);
      if (volume == null) return null;
      sum += volume;
    }
    return sum.isFinite ? sum / period : null;
  }
}

void _paintSeries(Canvas canvas, _CandlestickViewport viewport,
    double? Function(int) valueAt, double Function(double) yFor, Color color,
    {Set<int> resets = const {}, double strokeWidth = 1}) {
  final path = Path();
  var connected = false;
  for (var i = viewport.pathStart; i <= viewport.pathEnd; i++) {
    final value = valueAt(i);
    if (value == null) {
      connected = false;
      continue;
    }
    final x = viewport.xFor(i);
    final y = yFor(value);
    if (!connected || resets.contains(i)) {
      path.moveTo(x, y);
    } else {
      path.lineTo(x, y);
    }
    connected = true;
  }
  canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth);
}

class _IndicatorPainter extends CustomPainter {
  const _IndicatorPainter({
    required this.first,
    required this.second,
    required this.viewport,
    required this.selectedIndex,
    required this.macdTheme,
    required this.crosshairColor,
    required this.label,
    required this.resetIndices,
    this.lines,
  });

  final List<double?> first;
  final List<double?> second;
  final _CandlestickViewport viewport;
  final int? selectedIndex;
  final StockChartTheme? macdTheme;
  final Color crosshairColor;
  final String? label;
  final Set<int> resetIndices;
  final List<_StudyLine>? lines;

  @override
  void paint(Canvas canvas, Size size) {
    final theme = macdTheme;
    canvas.drawRect(Offset.zero & size,
        Paint()..color = theme?.backgroundColor ?? const Color(0xFFF5F5F5));
    if (viewport.width <= 0) return;
    if (first.isEmpty || second.isEmpty) {
      _drawPaneCrosshair(canvas, size, viewport, selectedIndex, crosshairColor);
      return;
    }

    var seriesTop = 0.0;
    if (label != null) {
      final caption = TextPainter(
        text: TextSpan(
          text: label,
          style: const TextStyle(color: Color(0xFF6B7785), fontSize: 9),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: viewport.width);
      caption.paint(canvas, Offset(viewport.left, 2));
      seriesTop = math.min(size.height, caption.height + 4);
      caption.dispose();
    }
    var minValue = double.infinity;
    var maxValue = -double.infinity;
    final study = lines;
    for (final values
        in study == null ? [first, second] : study.map((line) => line.values)) {
      (minValue, maxValue) = viewport.includeLine(
          minValue, maxValue, (i) => _point(values, i),
          resetIndices: resetIndices);
    }
    if (theme != null && study == null) {
      for (var i = viewport.firstIndex; i <= viewport.lastIndex; i++) {
        final value = _histogramAt(first, second, i);
        if (value == null) continue;
        minValue = math.min(minValue, math.min(0.0, value));
        maxValue = math.max(maxValue, math.max(0.0, value));
      }
    }
    if (minValue == double.infinity) {
      _drawPaneCrosshair(canvas, size, viewport, selectedIndex, crosshairColor);
      return;
    }
    if ((maxValue - minValue).abs() < 1e-6) {
      minValue -= 1;
      maxValue += 1;
    }

    canvas.save();
    canvas
        .clipRect(Rect.fromLTRB(viewport.left, 0, viewport.right, size.height));
    double yFor(double value) =>
        seriesTop +
        (size.height - seriesTop) * (maxValue - value) / (maxValue - minValue);
    if (study != null && theme != null) {
      final middle = (minValue + maxValue) / 2;
      final y = yFor(middle);
      canvas.drawLine(
          Offset(viewport.left, y),
          Offset(viewport.right, y),
          Paint()
            ..color = theme.gridColor
            ..strokeWidth = .5);
      for (final line in study) {
        _paintSeries(canvas, viewport, line.at, yFor, line.color,
            resets: resetIndices);
      }
      if (size.height > 24 &&
          (selectedIndex == null || viewport.focusX(selectedIndex!) > 56)) {
        _PriceLabels(
                canvas,
                Rect.fromLTRB(
                    viewport.left + 2, 0, viewport.right, size.height),
                null)
            .draw(middle.toStringAsFixed(2), viewport.left + 2, y - 3,
                numeric: true);
      }
    } else if (theme != null) {
      final baseline = yFor(0);
      final paint = Paint()..color = theme.gridColor;
      canvas.drawLine(Offset(viewport.left, baseline),
          Offset(viewport.right, baseline), paint);
      final width = math.min(3.0, viewport.candleWidth / 2);
      for (var i = viewport.firstIndex; i <= viewport.lastIndex; i++) {
        final value = _histogramAt(first, second, i);
        if (value == null || value == 0) continue;
        final y = yFor(value);
        paint.color = value > 0 ? theme.bullColor : theme.bearColor;
        canvas.drawRect(
            Rect.fromLTWH(viewport.xFor(i) - width / 2, math.min(y, baseline),
                width, (baseline - y).abs()),
            paint);
      }
    }
    if (study == null) {
      _paintSeries(canvas, viewport, (i) => _point(first, i), yFor,
          theme == null ? const Color(0xFFE69500) : _maColor(theme, 0),
          resets: resetIndices, strokeWidth: theme == null ? 1.6 : 1);
      _paintSeries(canvas, viewport, (i) => _point(second, i), yFor,
          theme == null ? const Color(0xFF4285F4) : _maColor(theme, 2),
          resets: resetIndices, strokeWidth: theme == null ? 1.6 : 1);
    }
    _drawPaneCrosshair(canvas, size, viewport, selectedIndex, crosshairColor);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _IndicatorPainter oldDelegate) =>
      oldDelegate.lines != lines ||
      oldDelegate.macdTheme != macdTheme ||
      oldDelegate.first != first ||
      oldDelegate.second != second ||
      !viewport.sameGeometry(oldDelegate.viewport) ||
      oldDelegate.selectedIndex != selectedIndex ||
      oldDelegate.crosshairColor != crosshairColor ||
      oldDelegate.resetIndices != resetIndices ||
      oldDelegate.label != label;
}

class _VolumePainter extends CustomPainter {
  const _VolumePainter({
    required this.candles,
    required this.averages,
    required this.embedded,
    required this.peak,
    required this.halfTick,
    required this.fonts,
    required this.zeroIsMissing,
    required this.viewport,
    required this.selectedIndex,
    required this.theme,
  });

  final List<CandleData> candles;
  final _VolumeAverages? averages;
  final bool embedded;
  final double peak;
  final ({String label, double fraction})? halfTick;
  final List<String>? fonts;
  final bool zeroIsMissing;
  final _CandlestickViewport viewport;
  final int? selectedIndex;
  final StockChartTheme theme;

  @override
  void paint(Canvas canvas, Size size) {
    final background = Paint()
      ..color = embedded ? theme.backgroundColor : const Color(0xFFF5F5F5);
    canvas.drawRect(Offset.zero & size, background);
    if (candles.isEmpty || viewport.width <= 0) return;

    final start = viewport.firstIndex;
    final end = viewport.lastIndex;

    canvas.save();
    canvas
        .clipRect(Rect.fromLTRB(viewport.left, 0, viewport.right, size.height));
    if (peak > 0) {
      final tick = halfTick;
      final guideY = size.height * (1 - (tick?.fraction ?? 0));
      if (tick != null && size.height - guideY >= 2) {
        canvas.drawLine(
            Offset(viewport.left, guideY),
            Offset(viewport.right, guideY),
            Paint()
              ..color = theme.gridColor
              ..strokeWidth = 0.5);
      }
      final barWidth = viewport.candleWidth;
      final paint = Paint();
      for (var i = start; i <= end; i++) {
        final candle = candles[i];
        final volume = _validVolume(candle);
        if (volume == null || volume == 0) continue;
        final scaled = volume / peak * size.height;
        final color = zeroIsMissing && (candle.open == 0 || candle.close == 0)
            ? _unknownDirection
            : candle.isBullish
                ? theme.bullColor
                : theme.bearColor;
        // A positive subpixel bar has one row to convey its size. Increase
        // coverage smoothly from a visible minimum to full opacity at 1 px.
        final height = math.max(1.0, scaled);
        paint.color = scaled < 1
            ? color.withValues(alpha: color.a * (0.35 + 0.65 * scaled))
            : color;
        final rect = Rect.fromLTWH(
          viewport.xFor(i) - barWidth / 2,
          size.height - height,
          barWidth,
          height,
        );
        canvas.drawRect(rect, paint);
        if (embedded &&
            candle.isBullish &&
            color != _unknownDirection &&
            height > 2) {
          canvas.drawRect(
              rect.deflate(math.min(1.0, barWidth / 4)), background);
        }
      }
      if (averages case final lines?) {
        for (final period in _VolumeAverages.periods) {
          _paintSeries(
              canvas,
              viewport,
              (i) => lines.at(i, period),
              (value) => size.height * (1 - value / peak),
              _maColor(theme, period == 5 ? 0 : 1));
        }
      }
      // Leave the active bar clear when the crosshair is near the scale.
      final focus = selectedIndex;
      if (tick != null &&
          size.height - guideY >= 10 &&
          viewport.width >= 120 &&
          (focus == null ||
              viewport.focusX(focus) > viewport.left + 60 + barWidth / 2)) {
        final bounds =
            Rect.fromLTRB(viewport.left + 2, 0, viewport.right, size.height);
        _PriceLabels(canvas, bounds, fonts)
            .draw(tick.label, bounds.left, guideY - 2, maxWidth: 56);
      }
    }
    _drawPaneCrosshair(
        canvas, size, viewport, selectedIndex, theme.crosshairColor);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _VolumePainter oldDelegate) =>
      oldDelegate.embedded != embedded ||
      (oldDelegate.averages == null) != (averages == null) ||
      oldDelegate.averages?.resets != averages?.resets ||
      oldDelegate.candles != candles ||
      oldDelegate.peak != peak ||
      oldDelegate.halfTick != halfTick ||
      oldDelegate.fonts != fonts ||
      oldDelegate.zeroIsMissing != zeroIsMissing ||
      !viewport.sameGeometry(oldDelegate.viewport) ||
      oldDelegate.selectedIndex != selectedIndex ||
      oldDelegate.theme != theme;
}

void _drawPaneCrosshair(
  Canvas canvas,
  Size size,
  _CandlestickViewport viewport,
  int? selectedIndex,
  Color color,
) {
  if (selectedIndex == null || !viewport.containsBar(selectedIndex)) {
    return;
  }
  final x = viewport.focusX(selectedIndex);
  canvas.drawLine(
    Offset(x, 0),
    Offset(x, size.height),
    Paint()
      ..color = color
      ..strokeWidth = 1,
  );
}

// Return the price badge bounds so the axis can omit overlapping ticks.
Rect? _drawCandleFocusLabels(
  Canvas canvas,
  Rect rect,
  double xPosition,
  double? priceY,
  CandleData candle,
  int priceDecimals,
  double axisWidth,
) {
  Rect drawLabel(String text, {required bool price}) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 9,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final width =
        price ? axisWidth - 2 : math.min(rect.width, painter.width + 12);
    final height = painter.height + 4;
    final x = price
        ? rect.right + 1
        : (xPosition - width / 2).clamp(
            rect.left,
            math.max(rect.left, rect.right - width),
          );
    final y = price
        ? (priceY! - height / 2).clamp(
            rect.top,
            math.max(rect.top, rect.bottom - height),
          )
        : rect.bottom;
    final bounds = Rect.fromLTWH(x.toDouble(), y.toDouble(), width, height);
    canvas.drawRRect(
      RRect.fromRectAndRadius(bounds, const Radius.circular(4)),
      Paint()..color = const Color(0xFF4E8FE7),
    );
    // Fit long quotes without rounding off the last decimal or covering a bar.
    final scale = math.min(1.0, math.max(0.0, width - 4) / painter.width);
    canvas.save();
    canvas.translate(bounds.center.dx, bounds.center.dy);
    canvas.scale(scale);
    painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
    canvas.restore();
    painter.dispose();
    return bounds;
  }

  drawLabel(candle.time.toIso8601String().split('T').first, price: false);
  if (priceY == null) return null;
  return drawLabel(candle.close.toStringAsFixed(priceDecimals), price: true);
}
