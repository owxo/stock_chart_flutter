import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'chart_strings.dart';
import 'models/candle_data.dart';
import 'stock_chart_theme.dart';

part 'stock_candlestick_panes.dart';
part 'stock_candlestick_price.dart';
part 'stock_candlestick_studies.dart';

const _unknownDirection = Color(0xFF8795A8);

class StockCandlestickChart extends StatefulWidget {
  const StockCandlestickChart({
    super.key,
    required this.data,
    this.locale,
    this.height = 320,
    this.theme = const StockChartTheme(),
    this.padding = const EdgeInsets.fromLTRB(12, 16, 52, 24),
    this.minCandleWidth = 4,
    this.maxCandleWidth = 28,
    this.initialCandleWidth = 10,
    this.candleGap = 2,
    this.maPeriods = const [5, 10, 20],
    this.onSelected,
  });

  final List<CandleData> data;

  /// Language for chart labels. Defaults to Simplified Chinese independently
  /// of the host app's locale. Does not affect the candle data or selection.
  final Locale? locale;
  ChartStrings get _tr => ChartStrings.of(locale);

  final double height;
  final StockChartTheme theme;
  final EdgeInsets padding;
  final double minCandleWidth;
  final double maxCandleWidth;
  final double initialCandleWidth;
  final double candleGap;
  final List<int> maPeriods;
  final ValueChanged<CandleData?>? onSelected;

  @override
  State<StockCandlestickChart> createState() => _StockCandlestickChartState();
}

class _StockCandlestickChartState extends State<StockCandlestickChart> {
  late double _candleWidth;
  double _scrollX = 0;
  late double _gestureStartWidth;
  late bool _followLatest;
  bool _showAllAverages = false;
  int? _selectedIndex;
  Offset? _lastTouchUp;
  final _priceKey = GlobalKey();
  double? _focusFraction;
  Timer? _dismissSelection;
  final _studies = _CandleStudies();

  @override
  void dispose() {
    _dismissSelection?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _candleWidth = widget.initialCandleWidth;
    _followLatest = widget is CandlestickChartWithPanes;
  }

  @override
  void didUpdateWidget(covariant StockCandlestickChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A refresh may revise the last bar without changing its date.
    _studies.clearSeries();
    if (widget.data.isEmpty) {
      _scrollX = 0;
      _followLatest = widget is CandlestickChartWithPanes;
    }
    final selected = _selectedIndex;
    if (selected == null) return;
    if (widget.data.length != oldWidget.data.length ||
        selected >= widget.data.length) {
      _invalidateSelection();
      return;
    }
    final current = widget.data[selected];
    final previous = oldWidget.data[selected];
    // The quote page keys each chart by symbol and period. Its live candle
    // can change price and volume without changing the selected trading date.
    if (widget is CandlestickChartWithPanes
        ? current.time != previous.time
        : current != previous) {
      _invalidateSelection();
    }
  }

  // Data or layout changed. Clear the painter now, notify parents after layout.
  void _invalidateSelection() {
    _selectedIndex = null;
    if (widget.onSelected == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _selectedIndex == null) widget.onSelected?.call(null);
    });
  }

  // A negative end aligns short histories to the right in the quote view.
  // The standalone chart still starts at the left.
  double _endOffset(double chartWidth, double candleWidth) =>
      widget.data.length * (candleWidth + widget.candleGap) - chartWidth;

  // Keep the user's offset independent of the current layout. A temporary
  // wider viewport must not overwrite the preferred position in portrait.
  double _visibleOffset(double end) {
    if (widget is CandlestickChartWithPanes && (_followLatest || end <= 0)) {
      return end;
    }
    return _scrollX.clamp(0.0, math.max(0.0, end));
  }

  void _moveViewport({
    required double chartWidth,
    double localFocalX = 0,
    double? targetWidth,
    double dragDelta = 0,
  }) {
    if (widget.data.isEmpty || chartWidth <= 0) return;
    final oldWidth = _candleWidth;
    final newWidth = (targetWidth ?? oldWidth).clamp(
      widget.minCandleWidth,
      widget.maxCandleWidth,
    );
    final oldScroll = _visibleOffset(_endOffset(chartWidth, oldWidth));
    final focalX = (localFocalX - widget.padding.left).clamp(0.0, chartWidth);
    final index = (oldScroll - dragDelta + focalX - oldWidth / 2) /
        (oldWidth + widget.candleGap);
    final end = _endOffset(chartWidth, newWidth);
    final target =
        index * (newWidth + widget.candleGap) + newWidth / 2 - focalX;
    final scroll = end <= 0 && widget is CandlestickChartWithPanes
        ? end
        : target.clamp(0.0, math.max(0.0, end)).toDouble();
    if ((scroll - oldScroll).abs() < 1e-8 && newWidth == oldWidth) return;
    final hadSelection = _selectedIndex != null;
    setState(() {
      _candleWidth = newWidth;
      _scrollX = math.max(0.0, scroll);
      _followLatest =
          widget is CandlestickChartWithPanes && (end - scroll).abs() < 1e-8;
      _selectedIndex = null;
    });
    if (hadSelection) widget.onSelected?.call(null);
  }

  void _updateSelected(Offset localPosition, _CandlestickViewport viewport,
      Offset globalPosition,
      {bool hover = false}) {
    if (widget.data.isEmpty || viewport.width <= 0) return;
    double? fraction;
    final price = _priceKey.currentContext?.findRenderObject() as RenderBox?;
    if (price != null) {
      final point = price.globalToLocal(globalPosition);
      final wide =
          context.getInheritedWidgetOfExactType<CandlestickWideScope>() != null;
      final bottom =
          price.size.height - (wide ? _wideDateHeight : widget.padding.bottom);
      if (hover &&
          !wide &&
          _showPriceTools(price.size) &&
          (bottom - _toolCenter - point.dy).abs() < 18 &&
          point.dx < 306) {
        _clearSelected();
        return;
      }
      if (point.dy >= 0 && point.dy < bottom) fraction = point.dy / bottom;
    }
    final index = viewport.indexAt(localPosition,
        includePartial: widget is CandlestickChartWithPanes);
    if (index == null) {
      _clearSelected();
    } else if (index != _selectedIndex || _focusFraction != fraction) {
      final changed = index != _selectedIndex;
      setState(() {
        _selectedIndex = index;
        _focusFraction = fraction;
      });
      if (changed) widget.onSelected?.call(widget.data[index]);
    }
  }

  void _clearSelected() {
    if (_selectedIndex != null) {
      setState(() => _selectedIndex = null);
      widget.onSelected?.call(null);
    }
  }

  void _openStudies({required bool main}) {
    final chart = widget as CandlestickChartWithPanes;
    _clearSelected();
    _showStudySheet(context, chart, _studies, main: main, onChange: (change) {
      if (mounted) setState(change);
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final chart = widget;
        final panes = chart is CandlestickChartWithPanes ? chart : null;
        final wide = panes?.embedded == true &&
            context.dependOnInheritedWidgetOfExactType<
                    CandlestickWideScope>() !=
                null;
        final padding = wide
            ? chart.padding.copyWith(bottom: _wideDateHeight)
            : panes?._pricePadding ?? chart.padding;
        final chartWidth =
            math.max(0.0, constraints.maxWidth - padding.horizontal);
        final viewport = _CandlestickViewport(
          left: padding.left,
          width: chartWidth,
          height: constraints.constrainHeight(
              panes == null ? chart.height : constraints.maxHeight),
          count: widget.data.length,
          candleWidth: _candleWidth,
          candleGap: widget.candleGap,
          scrollX: _visibleOffset(_endOffset(chartWidth, _candleWidth)),
        );
        final selected = _selectedIndex;
        if (selected != null &&
            !(panes == null
                ? viewport.containsCenter(selected)
                : viewport.containsBar(selected))) {
          _invalidateSelection();
        }
        final studies =
            panes != null && panes.embedded && panes.indicatorStatus == null
                ? _studies
                : null;
        final pricePainter = _CandlestickPainter(
          strings: chart._tr,
          showAllAverages: _showAllAverages,
          fontFamilyFallback:
              DefaultTextStyle.of(context).style.fontFamilyFallback,
          data: chart.data,
          chartTheme: chart.theme,
          padding: padding,
          viewport: viewport,
          selectedIndex: _selectedIndex,
          maPeriods: studies == null || studies.main == _MainStudy.ma
              ? chart.maPeriods
              : const [],
          overlay: studies?.lines(panes!, studies.main) ?? const [],
          showFocusLabels: panes != null,
          embedded: panes?.embedded ?? false,
          wide: wide,
          periodLabel: panes?.periodLabel,
          minutePeriod: panes?.minutePeriod,
          priceKey: _priceKey,
          focusFraction: _focusFraction,
          onTool: (action) {
            final step = viewport._step;
            final zoom = switch (action) {
              _PriceTool.zoomIn => 4 / 3,
              _PriceTool.zoomOut => 3 / 4,
              _ => 1.0,
            };
            _moveViewport(
              chartWidth: chartWidth,
              localFocalX: viewport.right - viewport.candleGap / 2,
              targetWidth: step * zoom - viewport.candleGap,
              dragDelta: switch (action) {
                _PriceTool.first => viewport.scrollX,
                _PriceTool.last =>
                  viewport.scrollX - _endOffset(chartWidth, _candleWidth),
                _PriceTool.earlier => step,
                _PriceTool.later => -step,
                _ => 0.0,
              },
            );
          },
          priceDecimals: panes?.priceDecimals ?? 2,
          candleDecimals: panes?.candleDecimals,
          closeDecimals: panes?.closeDecimals,
          closeNotes: panes?.closeNotes,
          zeroIsMissing: panes?.zeroIsMissing ?? false,
          resetIndices: panes?.resetIndices ?? const {},
        );

        return Listener(
          onPointerDown: (_) => _dismissSelection?.cancel(),
          onPointerUp: (event) {
            _lastTouchUp =
                event.kind == PointerDeviceKind.touch ? event.position : null;
            if (pricePainter.embedded && _lastTouchUp != null) {
              _dismissSelection?.cancel();
              _dismissSelection =
                  Timer(const Duration(seconds: 2), _clearSelected);
            }
          },
          onPointerCancel: (_) => _clearSelected(),
          onPointerSignal: (event) {
            if (event is! PointerScrollEvent || widget.data.isEmpty) return;
            final ctrlPressed = HardwareKeyboard.instance.logicalKeysPressed
                    .contains(LogicalKeyboardKey.controlLeft) ||
                HardwareKeyboard.instance.logicalKeysPressed
                    .contains(LogicalKeyboardKey.controlRight) ||
                HardwareKeyboard.instance.logicalKeysPressed
                    .contains(LogicalKeyboardKey.metaLeft) ||
                HardwareKeyboard.instance.logicalKeysPressed
                    .contains(LogicalKeyboardKey.metaRight);

            if (ctrlPressed) {
              final dy = event.scrollDelta.dy;
              if (dy == 0) return;
              // Opposite wheel steps must undo one another at the same anchor.
              _moveViewport(
                chartWidth: chartWidth,
                localFocalX: event.localPosition.dx,
                targetWidth: dy < 0 ? _candleWidth * 1.1 : _candleWidth / 1.1,
              );
            } else {
              _moveViewport(
                chartWidth: chartWidth,
                dragDelta: event.scrollDelta.dx + event.scrollDelta.dy,
              );
            }
          },
          child: MouseRegion(
            onHover: (event) {
              // Chrome may synthesize a mouse move at the rounded touch-up
              // position, immediately reselecting a just-dismissed candle.
              final release = _lastTouchUp;
              _lastTouchUp = null;
              if (release != null &&
                  (release - event.position).distanceSquared <= 2) {
                return;
              }
              _dismissSelection?.cancel();
              _updateSelected(event.localPosition, viewport, event.position,
                  hover: true);
            },
            onExit: (_) => _clearSelected(),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              onTapDown: pricePainter.embedded
                  ? null
                  : (d) => _updateSelected(
                      d.localPosition, viewport, d.globalPosition),
              onTapUp: pricePainter.embedded
                  ? (d) => _updateSelected(
                      d.localPosition, viewport, d.globalPosition)
                  : null,
              onScaleStart: (_) => _gestureStartWidth = _candleWidth,
              onScaleUpdate: (d) => _moveViewport(
                chartWidth: chartWidth,
                localFocalX: d.localFocalPoint.dx,
                targetWidth: _gestureStartWidth * d.scale,
                dragDelta: d.focalPointDelta.dx,
              ),
              onLongPressStart: (d) =>
                  _updateSelected(d.localPosition, viewport, d.globalPosition),
              onLongPressMoveUpdate: (d) =>
                  _updateSelected(d.localPosition, viewport, d.globalPosition),
              onLongPressEnd:
                  pricePainter.embedded ? null : (_) => _clearSelected(),
              child: SizedBox(
                height: viewport.height,
                width: double.infinity,
                child: panes?._buildPanes(
                      pricePainter,
                      () =>
                          setState(() => _showAllAverages = !_showAllAverages),
                      studies,
                      _openStudies,
                    ) ??
                    CustomPaint(painter: pricePainter),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CandlestickViewport {
  const _CandlestickViewport({
    required this.left,
    required this.width,
    required this.height,
    required this.count,
    required this.candleWidth,
    required this.candleGap,
    required this.scrollX,
  });

  final double left;
  final double width;
  final double height;
  final int count;
  final double candleWidth;
  final double candleGap;
  final double scrollX;

  double get right => left + width;
  double get _step => candleWidth + candleGap;
  // A bar covers [i * step, i * step + candleWidth). Its trailing gap
  // must not keep a fully clipped candle in the price or volume scale.
  // Allow for roundoff after zooming around a fractional anchor.
  static const _epsilon = 1e-8;
  int get firstIndex =>
      math.max(0, ((scrollX + candleGap + _epsilon) / _step).floor());
  int get lastIndex =>
      math.min(count - 1, ((scrollX + width - _epsilon) / _step).ceil() - 1);
  int get pathStart => math.max(0, firstIndex - 1);
  int get pathEnd => math.min(count - 1, lastIndex + 1);

  double xFor(int index) => left + index * _step - scrollX + candleWidth / 2;

  // A line can still enter the pane after its first bar has left it. Use
  // the interpolated values at the clip edges for both MAs and indicators.
  (double, double) includeLine(
    double low,
    double high,
    double? Function(int) valueAt, {
    Set<int> resetIndices = const {},
  }) {
    final start = pathStart;
    final end = pathEnd;
    if (start >= end) return (low, high);
    var current = valueAt(start);
    for (var i = start + 1; i <= end; i++) {
      final previous = current;
      current = valueAt(i);
      if (previous == null || current == null || resetIndices.contains(i)) {
        continue;
      }
      final x = xFor(i - 1);
      final nextX = xFor(i);
      if (x >= right || nextX <= left) continue;
      final slope = (current - previous) / _step;
      final a = previous + math.max(0.0, left - x) * slope;
      final b = current - math.max(0.0, nextX - right) * slope;
      low = math.min(low, math.min(a, b));
      high = math.max(high, math.max(a, b));
    }
    return (low, high);
  }

  bool containsCenter(int index) {
    final x = xFor(index);
    return x >= left && x < right;
  }

  bool containsBar(int index) =>
      width > 0 && index >= firstIndex && index <= lastIndex;

  // When the wick is off screen, anchor all three cursors to the middle of
  // the remaining slice. The real centers still govern bars and indicators.
  double focusX(int index) {
    final center = xFor(index);
    if (containsCenter(index)) return center;
    final first = math.max(left, center - candleWidth / 2);
    final last = math.min(right, center + candleWidth / 2);
    return (first + last) / 2;
  }

  int? indexAt(Offset point, {required bool includePartial}) {
    // A long press keeps sending moves after the finger leaves the widget.
    // Allow every pane inside it to control the same selection.
    if (point.dy < 0 || point.dy >= height) return null;
    final x = point.dx;
    final contentX = x - left + scrollX;
    if (x < left || x >= right || contentX < 0 || contentX >= count * _step) {
      return null;
    }
    // Keep the standalone chart's center-based selection policy. On the
    // quote chart even a partly visible volume bar represents its own date.
    var first = firstIndex;
    var last = lastIndex;
    if (!includePartial) {
      if (xFor(first) < left) first++;
      if (xFor(last) >= right) last--;
    }
    if (first > last) return null;
    return ((x - xFor(0)) / _step).round().clamp(first, last);
  }

  bool sameGeometry(_CandlestickViewport other) =>
      left == other.left &&
      width == other.width &&
      height == other.height &&
      count == other.count &&
      candleWidth == other.candleWidth &&
      candleGap == other.candleGap &&
      scrollX == other.scrollX;
}

class _CandlestickPainter extends CustomPainter {
  _CandlestickPainter({
    required this.strings,
    required this.data,
    required this.chartTheme,
    required this.padding,
    required this.viewport,
    required this.selectedIndex,
    required this.maPeriods,
    required this.overlay,
    required this.showAllAverages,
    required this.showFocusLabels,
    required this.embedded,
    required this.wide,
    required this.periodLabel,
    required this.minutePeriod,
    required this.priceKey,
    required this.focusFraction,
    required this.onTool,
    required this.priceDecimals,
    required this.candleDecimals,
    required this.closeDecimals,
    required this.closeNotes,
    required this.zeroIsMissing,
    required this.fontFamilyFallback,
    required this.resetIndices,
  })  : _closePrefixSums = List<double>.filled(data.length + 1, 0),
        _validFrom = List<int>.filled(data.length, 0) {
    // A moving average needs a full, uninterrupted window of quoted closes.
    // Keep this boundary alongside the prefix sum for O(1) lookups.
    var start = 0;
    for (var i = 0; i < data.length; i++) {
      final close = data[i].close;
      if (resetIndices.contains(i)) start = i;
      if (_missing(close)) start = i + 1;
      _validFrom[i] = start;
      _closePrefixSums[i + 1] = _closePrefixSums[i] + close;
    }
  }

  final ChartStrings strings;
  final List<CandleData> data;
  final StockChartTheme chartTheme;
  final EdgeInsets padding;
  final _CandlestickViewport viewport;
  final int? selectedIndex;
  final List<int> maPeriods;
  final List<_StudyLine> overlay;
  final bool showAllAverages;
  final bool showFocusLabels;
  final bool embedded;
  final bool wide;
  final String? periodLabel;
  final int? minutePeriod;
  final GlobalKey priceKey;
  final double? focusFraction;
  final ValueChanged<_PriceTool> onTool;
  final int priceDecimals;
  final List<int>? candleDecimals;
  final List<int>? closeDecimals;
  final List<String?>? closeNotes;
  final bool zeroIsMissing;
  final List<String>? fontFamilyFallback;
  final Set<int> resetIndices;
  final List<double> _closePrefixSums;
  final List<int> _validFrom;

  bool _missing(double price) => zeroIsMissing && price == 0;

  int _decimalsAt(int index) {
    final digits = candleDecimals;
    if (digits == null || index >= digits.length) return priceDecimals;
    return digits[index];
  }

  // Both the price scale and the paths must use the same warm-up window.
  // A split immediately before the viewport can still invalidate a window.
  double? _averageAt(int index, int period) {
    final first = index + 1 - period;
    if (period <= 1 || first < _validFrom[index]) return null;
    return (_closePrefixSums[index + 1] - _closePrefixSums[first]) / period;
  }

  late final _candleRange = _visibleCandleRange();
  late final _crowdedAverages = _crossGapAverages();

  bool _hidden(int period) =>
      !showAllAverages && _crowdedAverages.contains(period);

  (double, double, int) _visibleCandleRange() {
    double minPrice = double.infinity;
    double maxPrice = -double.infinity;
    var axisDecimals = priceDecimals;
    void includePrice(double price) {
      if (_missing(price)) return;
      minPrice = math.min(minPrice, price);
      maxPrice = math.max(maxPrice, price);
    }

    for (var i = viewport.firstIndex; i <= viewport.lastIndex; i++) {
      final bar = data[i];
      // Provider highs and lows can contradict the body. Show all four
      // reported values without silently rewriting the original record.
      includePrice(bar.low);
      includePrice(bar.high);
      includePrice(bar.open);
      includePrice(bar.close);
      axisDecimals = math.max(axisDecimals, _decimalsAt(i));
    }

    return (minPrice, maxPrice, axisDecimals);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final backgroundPaint = Paint()..color = chartTheme.backgroundColor;
    canvas.drawRect(Offset.zero & size, backgroundPaint);

    // With several notices in landscape the price pane can be very short.
    // Leave at least half the area above the date axis for the actual bars.
    final available = size.height - padding.bottom;
    final top =
        showFocusLabels ? math.min(padding.top, available / 2) : padding.top;
    final chartRect = Rect.fromLTWH(
      viewport.left,
      top,
      viewport.width,
      available - top,
    );

    if (chartRect.width <= 0 || chartRect.height <= 0 || data.isEmpty) {
      return;
    }

    final startIndex = viewport.firstIndex;
    final endIndex = viewport.lastIndex;
    // Only the frame extends through the trailing space after the last wick.
    final frame = embedded
        ? Rect.fromLTRB(chartRect.left - 0.5, chartRect.top,
            size.width - padding.left + 0.25, chartRect.bottom)
        : chartRect;
    _drawGrid(canvas, frame);
    if (embedded && startIndex <= endIndex) _drawDates(canvas, frame);

    var (minPrice, maxPrice, axisDecimals) = _candleRange;
    if (minPrice == double.infinity) {
      if (zeroIsMissing) {
        _drawText(canvas, strings('本段价格精度不足'),
            Offset(chartRect.left + 6, chartRect.center.dy - 6),
            maxWidth: chartRect.width - 6);
        _drawCrosshair(canvas, frame, null);
      }
      return;
    }

    final flat = minPrice == maxPrice;
    if (showFocusLabels && chartTheme.maColors.isNotEmpty) {
      for (final period in maPeriods) {
        if (_hidden(period)) continue;
        (minPrice, maxPrice) = viewport.includeLine(
            minPrice, maxPrice, (index) => _averageAt(index, period));
      }
    }

    for (final line in overlay) {
      (minPrice, maxPrice) = viewport.includeLine(minPrice, maxPrice, line.at,
          resetIndices: resetIndices);
    }

    // Even if every visible candle is positive, earlier adjusted closes
    // can still make a visible moving average negative.
    final nonnegativeQuotes = showFocusLabels && minPrice >= 0;
    if (flat) {
      // One quoted tick keeps sub-cent instruments legible, while a relative
      // margin keeps the scale meaningful for higher priced instruments.
      final tick = math.pow(10, -axisDecimals).toDouble();
      final margin = math.max(tick, maxPrice.abs() * 0.01);
      maxPrice += margin;
      minPrice -= margin;
    }

    // Leave room for the embedded high and low annotations.
    // The monthly and landscape scales leave 20 logical pixels on each
    // side of the range, even when the viewport height changes.
    final inset = math.min(20.0, chartRect.height * .16);
    final pad = (maxPrice - minPrice) *
        (wide || (embedded && periodLabel == '月线')
            ? inset / (chartRect.height - 2 * inset)
            : embedded
                ? 0.087
                : 0.05);
    maxPrice += pad;
    minPrice -= pad;
    if (nonnegativeQuotes) minPrice = math.max(0.0, minPrice);

    double yForPrice(double p) {
      final t = (p - minPrice) / (maxPrice - minPrice);
      return chartRect.bottom - t * chartRect.height;
    }

    final wickPaint = Paint()..strokeWidth = 1;
    final singlePricePaint = Paint()
      ..color = _unknownDirection
      ..strokeWidth = 2;
    final bodyPaint = Paint();
    final halfWidth = viewport.candleWidth / 2;
    canvas.save();
    canvas.clipRect(chartRect);
    void drawAverages() =>
        _drawMAs(canvas, yForPrice, viewport.pathStart, viewport.pathEnd);
    // When all prices coincide, the average lines cover every candle body.
    if (flat) drawAverages();
    for (var i = startIndex; i <= endIndex; i++) {
      final candle = data[i];
      final centerX = viewport.xFor(i);

      final hasBody = !_missing(candle.open) && !_missing(candle.close);
      final color = !hasBody
          ? _unknownDirection
          : candle.isBullish
              ? chartTheme.bullColor
              : chartTheme.bearColor;

      wickPaint.color = color;
      final hasHigh = !_missing(candle.high);
      final hasLow = !_missing(candle.low);
      if (hasHigh && hasLow && candle.high != candle.low) {
        canvas.drawLine(Offset(centerX, yForPrice(candle.high)),
            Offset(centerX, yForPrice(candle.low)), wickPaint);
      } else if (hasHigh || hasLow) {
        // A single reported extreme is a price, not a range. Do not
        // connect it to an unknown low/high or invent a candle body.
        final extreme = hasHigh ? candle.high : candle.low;
        if (extreme != candle.open && extreme != candle.close) {
          final y = yForPrice(extreme);
          canvas.drawLine(Offset(centerX - halfWidth, y),
              Offset(centerX + halfWidth, y), singlePricePaint);
        }
      }
      if (!hasBody) {
        // Preserve single known prices as ticks, never extend them to zero.
        void tick(double price, double left, double right) {
          if (_missing(price)) return;
          final y = yForPrice(price);
          canvas.drawLine(Offset(left, y), Offset(right, y), wickPaint);
        }

        tick(candle.open, centerX - halfWidth, centerX);
        tick(candle.close, centerX, centerX + halfWidth);
        continue;
      }

      final openY = yForPrice(candle.open);
      final closeY = yForPrice(candle.close);
      final bodyTop = math.min(openY, closeY);
      final bodyBottom = math.max(openY, closeY);
      final bodyRect = Rect.fromLTRB(
        centerX - halfWidth,
        bodyTop,
        centerX + halfWidth,
        math.max(bodyBottom, bodyTop + 1),
      );

      bodyPaint.color = color;
      canvas.drawRect(bodyRect, bodyPaint);
      if (embedded && candle.isBullish && bodyRect.height > 2) {
        // Cover the wick inside the body; retain a visible centre at min zoom.
        canvas.drawRect(bodyRect.deflate(math.min(1.0, bodyRect.width / 4)),
            backgroundPaint);
      }
    }

    if (!flat) drawAverages();
    canvas.restore();
    if (embedded) {
      _drawPriceOverlay(
          canvas, frame, minPrice, maxPrice, axisDecimals, yForPrice);
      return;
    }
    final priceLabel = _drawCrosshair(canvas, chartRect, yForPrice);
    final axisWidth = padding.right - 5;
    _drawText(canvas, maxPrice.toStringAsFixed(axisDecimals),
        Offset(chartRect.right + 4, chartRect.top - 6),
        maxWidth: axisWidth, avoid: priceLabel);
    _drawText(canvas, minPrice.toStringAsFixed(axisDecimals),
        Offset(chartRect.right + 4, chartRect.bottom - 10),
        maxWidth: axisWidth, avoid: priceLabel);
  }

  void _drawGrid(Canvas canvas, Rect rect) {
    final paint = Paint()
      ..color = chartTheme.gridColor
      ..strokeWidth = embedded ? 0.5 : 1;

    const horizontal = 4;
    final vertical = embedded ? 1 : 4;

    for (var i = 0; i <= horizontal; i++) {
      final y = rect.top + rect.height * i / horizontal;
      canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y), paint);
    }

    for (var i = 0; i <= vertical; i++) {
      final x = rect.left + rect.width * i / vertical;
      canvas.drawLine(Offset(x, rect.top), Offset(x, rect.bottom), paint);
    }
  }

  void _drawMAs(
    Canvas canvas,
    double Function(double) yForPrice,
    int startIndex,
    int endIndex,
  ) {
    for (final line in overlay) {
      _paintSeries(canvas, viewport, line.at, yForPrice, line.color,
          resets: resetIndices);
    }
    if (chartTheme.maColors.isEmpty) return;

    for (var maIdx = 0; maIdx < maPeriods.length; maIdx++) {
      final period = maPeriods[maIdx];
      if (period <= 1 || period > endIndex + 1 || _hidden(period)) continue;

      final path = Path();
      var hasStarted = false;

      for (var i = startIndex; i <= endIndex; i++) {
        final ma = _averageAt(i, period);
        if (ma == null) {
          hasStarted = false;
          continue;
        }

        final x = viewport.xFor(i);
        final y = yForPrice(ma);

        if (!hasStarted) {
          path.moveTo(x, y);
          hasStarted = true;
        } else {
          path.lineTo(x, y);
        }
      }

      final paint = Paint()
        ..color = chartTheme.maColors[maIdx % chartTheme.maColors.length]
        ..style = PaintingStyle.stroke
        ..strokeWidth = embedded ? 1 : 1.2;
      canvas.drawPath(path, paint);
    }
  }

  void _drawText(Canvas canvas, String text, Offset offset,
      {required double maxWidth, double? rowHeight, Rect? avoid}) {
    if (maxWidth <= 0 || (rowHeight != null && rowHeight <= 0)) return;
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
            color: chartTheme.textColor,
            fontSize: 10,
            fontFamilyFallback: fontFamilyFallback),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final height = rowHeight ?? tp.height;
    final scale =
        math.min(1.0, math.min(maxWidth / tp.width, height / tp.height));
    final bounds = Rect.fromLTWH(
        offset.dx,
        offset.dy + (height - tp.height * scale) / 2,
        tp.width * scale,
        tp.height * scale);
    if (avoid == null || !bounds.overlaps(avoid.inflate(1))) {
      canvas.save();
      canvas.translate(bounds.left, bounds.top);
      canvas.scale(scale);
      tp.paint(canvas, Offset.zero);
      canvas.restore();
    }
    tp.dispose();
  }

  Rect? _drawCrosshair(
    Canvas canvas,
    Rect chartRect,
    double Function(double)? yForPrice, {
    _PriceLabels? labels,
    double? cursorPrice,
  }) {
    final index = selectedIndex;
    if (index == null || !viewport.containsBar(index)) {
      return null;
    }

    final candle = data[index];
    final x = viewport.focusX(index);
    // A missing close still has a date and may have real volume. The date
    // and vertical cursor also remain valid exactly on the bottom boundary.
    final y = _missing(candle.close)
        ? null
        : yForPrice?.call(cursorPrice ?? candle.close);

    // The quote's current precision can exceed the original bar's precision.
    // Only the close may have an independently confirmed, finer value.
    final digits = _decimalsAt(index);
    final closeDigits = closeDecimals?.elementAtOrNull(index) ?? digits;
    final note = closeNotes?.elementAtOrNull(index);
    String value(double price, [int? precision]) =>
        _missing(price) ? '—' : price.toStringAsFixed(precision ?? digits);
    final prices = strings(
      embedded ? '开 {0} 高 {1} 低 {2} 收 {3}' : 'O:{0} H:{1} L:{2} C:{3}',
      [
        value(candle.open),
        value(candle.high),
        value(candle.low),
        value(candle.close, closeDigits)
      ],
    );
    final ohlc = note == null || note.isEmpty ? prices : '$prices · $note';
    if (!embedded) {
      _drawText(canvas, ohlc, Offset(chartRect.left, showFocusLabels ? 1 : 2),
          rowHeight: showFocusLabels ? chartRect.top - 2 : null,
          maxWidth: chartRect.width);
    }

    final paint = Paint()
      ..color = chartTheme.crosshairColor
      ..strokeWidth = 1;

    canvas.drawLine(
        Offset(x, chartRect.top), Offset(x, chartRect.bottom), paint);
    if (y != null) {
      canvas.drawLine(
          Offset(chartRect.left, y), Offset(chartRect.right, y), paint);
    }
    if (embedded) {
      _drawEmbeddedFocus(
          labels ?? _PriceLabels(canvas, chartRect, fontFamilyFallback),
          x,
          y,
          cursorPrice?.toStringAsFixed(priceDecimals) ??
              value(candle.close, closeDigits),
          ohlc);
      return null;
    }
    if (showFocusLabels) {
      return _drawCandleFocusLabels(
          canvas, chartRect, x, y, candle, closeDigits, padding.right);
    }
    return null;
  }

  @override
  bool shouldRepaint(covariant _CandlestickPainter oldDelegate) {
    return oldDelegate.strings != strings ||
        oldDelegate.data != data ||
        oldDelegate.embedded != embedded ||
        oldDelegate.wide != wide ||
        oldDelegate.periodLabel != periodLabel ||
        oldDelegate.minutePeriod != minutePeriod ||
        oldDelegate.focusFraction != focusFraction ||
        !viewport.sameGeometry(oldDelegate.viewport) ||
        oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.chartTheme != chartTheme ||
        oldDelegate.padding != padding ||
        oldDelegate.maPeriods != maPeriods ||
        oldDelegate.overlay != overlay ||
        oldDelegate.showAllAverages != showAllAverages ||
        oldDelegate.priceDecimals != priceDecimals ||
        oldDelegate.candleDecimals != candleDecimals ||
        oldDelegate.closeDecimals != closeDecimals ||
        oldDelegate.closeNotes != closeNotes ||
        oldDelegate.zeroIsMissing != zeroIsMissing ||
        oldDelegate.fontFamilyFallback != fontFamilyFallback ||
        oldDelegate.resetIndices != resetIndices ||
        oldDelegate.showFocusLabels != showFocusLabels;
  }
}
