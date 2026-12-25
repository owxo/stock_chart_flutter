import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'models/line_point.dart';
import 'stock_chart_theme.dart';

class StockLineChart extends StatefulWidget {
  const StockLineChart({
    super.key,
    required this.data,
    this.height = 260,
    this.theme = const StockChartTheme(),
    this.padding = const EdgeInsets.fromLTRB(12, 16, 52, 24),
    this.minPointWidth = 2,
    this.maxPointWidth = 20,
    this.initialPointWidth = 6,
    this.onSelected,
  });

  final List<LinePoint> data;
  final double height;
  final StockChartTheme theme;
  final EdgeInsets padding;
  final double minPointWidth;
  final double maxPointWidth;
  final double initialPointWidth;
  final ValueChanged<LinePoint?>? onSelected;

  @override
  State<StockLineChart> createState() => _StockLineChartState();
}

class _StockLineChartState extends State<StockLineChart> {
  late double _pointWidth;
  late double _gestureStartWidth;
  double _scrollX = 0;
  int? _selectedIndex;

  @override
  void initState() {
    super.initState();
    _pointWidth = widget.initialPointWidth;
  }

  @override
  void didUpdateWidget(covariant StockLineChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    final selected = _selectedIndex;
    if (selected != null &&
        (widget.data.length != oldWidget.data.length ||
            selected >= widget.data.length ||
            widget.data[selected] != oldWidget.data[selected])) {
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

  double _clampScroll(double scroll, double chartWidth, double pointWidth) {
    final contentWidth = (widget.data.length - 1) * pointWidth;
    return scroll.clamp(0.0, math.max(0.0, contentWidth - chartWidth));
  }

  void _moveViewport({
    required double chartWidth,
    double localFocalX = 0,
    double? targetWidth,
    double dragDelta = 0,
  }) {
    if (widget.data.isEmpty || chartWidth <= 0) return;
    final oldWidth = _pointWidth;
    final newWidth = (targetWidth ?? oldWidth).clamp(
      widget.minPointWidth,
      widget.maxPointWidth,
    );
    final focalX = (localFocalX - widget.padding.left).clamp(0.0, chartWidth);
    final index = (_scrollX + focalX - dragDelta) / oldWidth;
    final scroll =
        _clampScroll(index * newWidth - focalX, chartWidth, newWidth);
    if (newWidth == oldWidth && scroll == _scrollX) return;
    final hadSelection = _selectedIndex != null;
    setState(() {
      _pointWidth = newWidth;
      _scrollX = scroll;
      _selectedIndex = null;
    });
    if (hadSelection) widget.onSelected?.call(null);
  }

  (int, int) _visibleIndices(double chartWidth) {
    final first = (_scrollX / _pointWidth - 1e-9).ceil();
    final last = math.min(widget.data.length - 1,
        ((_scrollX + chartWidth) / _pointWidth + 1e-9).floor());
    return (first, last);
  }

  void _updateSelected(Offset local, double chartWidth) {
    if (widget.data.isEmpty || chartWidth <= 0) return;
    final index =
        ((_scrollX + local.dx - widget.padding.left) / _pointWidth).round();
    final (first, last) = _visibleIndices(chartWidth);
    if (last < first) return;
    final safeIndex = index.clamp(first, last);
    if (_selectedIndex != safeIndex) {
      setState(() => _selectedIndex = safeIndex);
      widget.onSelected?.call(widget.data[safeIndex]);
    }
  }

  void _clearSelected() {
    if (_selectedIndex != null) {
      setState(() => _selectedIndex = null);
      widget.onSelected?.call(null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final chartWidth =
            math.max(0.0, constraints.maxWidth - widget.padding.horizontal);
        _scrollX = _clampScroll(_scrollX, chartWidth, _pointWidth);
        final selected = _selectedIndex;
        if (selected != null) {
          final (first, last) = _visibleIndices(chartWidth);
          if (chartWidth <= 0 || selected < first || selected > last) {
            _invalidateSelection();
          }
        }

        return Listener(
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
              final zoomScale = event.scrollDelta.dy < 0 ? 1.1 : 0.9;
              _moveViewport(
                chartWidth: chartWidth,
                localFocalX: event.localPosition.dx,
                targetWidth: _pointWidth * zoomScale,
              );
            } else {
              _moveViewport(
                chartWidth: chartWidth,
                dragDelta: event.scrollDelta.dx + event.scrollDelta.dy,
              );
            }
          },
          child: MouseRegion(
            onHover: (event) =>
                _updateSelected(event.localPosition, chartWidth),
            onExit: (_) => _clearSelected(),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              onTapDown: (d) => _updateSelected(d.localPosition, chartWidth),
              onScaleStart: (_) => _gestureStartWidth = _pointWidth,
              onScaleUpdate: (d) => _moveViewport(
                chartWidth: chartWidth,
                localFocalX: d.localFocalPoint.dx,
                targetWidth: _gestureStartWidth * d.scale,
                dragDelta: d.focalPointDelta.dx,
              ),
              onLongPressStart: (d) =>
                  _updateSelected(d.localPosition, chartWidth),
              onLongPressMoveUpdate: (d) =>
                  _updateSelected(d.localPosition, chartWidth),
              onLongPressEnd: (_) => _clearSelected(),
              child: SizedBox(
                width: double.infinity,
                height: widget.height,
                child: CustomPaint(
                  painter: _LinePainter(
                    data: widget.data,
                    chartTheme: widget.theme,
                    padding: widget.padding,
                    pointWidth: _pointWidth,
                    scrollX: _scrollX,
                    selectedIndex: _selectedIndex,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.data,
    required this.chartTheme,
    required this.padding,
    required this.pointWidth,
    required this.scrollX,
    required this.selectedIndex,
  });

  final List<LinePoint> data;
  final StockChartTheme chartTheme;
  final EdgeInsets padding;
  final double pointWidth;
  final double scrollX;
  final int? selectedIndex;

  @override
  void paint(Canvas canvas, Size size) {
    final backgroundPaint = Paint()..color = chartTheme.backgroundColor;
    canvas.drawRect(Offset.zero & size, backgroundPaint);

    final chartRect = Rect.fromLTWH(
      padding.left,
      padding.top,
      size.width - padding.left - padding.right,
      size.height - padding.top - padding.bottom,
    );

    if (chartRect.width <= 0 || chartRect.height <= 0 || data.isEmpty) {
      return;
    }

    final gridPaint = Paint()
      ..color = chartTheme.gridColor
      ..strokeWidth = 1;

    for (var i = 0; i <= 4; i++) {
      final y = chartRect.top + chartRect.height * i / 4;
      canvas.drawLine(
          Offset(chartRect.left, y), Offset(chartRect.right, y), gridPaint);
    }

    final startIndex = math.max(0, (scrollX / pointWidth).floor() - 1);
    final endIndex = math.min(
      data.length - 1,
      ((scrollX + chartRect.width) / pointWidth).ceil() + 1,
    );

    var minValue = double.infinity;
    var maxValue = -double.infinity;
    for (var i = startIndex; i <= endIndex; i++) {
      minValue = math.min(minValue, data[i].value);
      maxValue = math.max(maxValue, data[i].value);
    }

    if ((maxValue - minValue).abs() < 1e-6) {
      maxValue += 1;
      minValue -= 1;
    }

    final pad = (maxValue - minValue) * 0.05;
    maxValue += pad;
    minValue -= pad;

    double yForValue(double value) {
      final t = (value - minValue) / (maxValue - minValue);
      return chartRect.bottom - t * chartRect.height;
    }

    final path = Path();
    var started = false;
    for (var i = startIndex; i <= endIndex; i++) {
      final x = chartRect.left + i * pointWidth - scrollX;
      final y = yForValue(data[i].value);
      if (!started) {
        path.moveTo(x, y);
        started = true;
      } else {
        path.lineTo(x, y);
      }
    }

    final linePaint = Paint()
      ..color = chartTheme.lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.save();
    canvas.clipRect(chartRect);
    canvas.drawPath(path, linePaint);
    canvas.restore();

    final textStyle = TextStyle(color: chartTheme.textColor, fontSize: 10);
    final maxTp = TextPainter(
      text: TextSpan(text: maxValue.toStringAsFixed(2), style: textStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    maxTp.paint(canvas, Offset(chartRect.right + 4, chartRect.top - 6));
    maxTp.dispose();

    final minTp = TextPainter(
      text: TextSpan(text: minValue.toStringAsFixed(2), style: textStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    minTp.paint(canvas, Offset(chartRect.right + 4, chartRect.bottom - 10));
    minTp.dispose();

    if (selectedIndex != null &&
        selectedIndex! >= 0 &&
        selectedIndex! < data.length) {
      final x = chartRect.left + selectedIndex! * pointWidth - scrollX;
      final y = yForValue(data[selectedIndex!].value);
      if (x >= chartRect.left &&
          x <= chartRect.right &&
          y >= chartRect.top &&
          y <= chartRect.bottom) {
        final crossPaint = Paint()
          ..color = chartTheme.crosshairColor
          ..strokeWidth = 1;
        canvas.drawLine(
            Offset(x, chartRect.top), Offset(x, chartRect.bottom), crossPaint);
        canvas.drawLine(
            Offset(chartRect.left, y), Offset(chartRect.right, y), crossPaint);

        final valueTp = TextPainter(
          text: TextSpan(
            text: data[selectedIndex!].value.toStringAsFixed(2),
            style: textStyle,
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        valueTp.paint(canvas, Offset(chartRect.left, 2));
        valueTp.dispose();
      }
    }
  }

  @override
  bool shouldRepaint(covariant _LinePainter oldDelegate) {
    return oldDelegate.data != data ||
        oldDelegate.chartTheme != chartTheme ||
        oldDelegate.padding != padding ||
        oldDelegate.pointWidth != pointWidth ||
        oldDelegate.scrollX != scrollX ||
        oldDelegate.selectedIndex != selectedIndex;
  }
}
