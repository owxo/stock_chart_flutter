part of 'tencent_stock_chart_page.dart';

typedef _MacdMinute = ({double dif, double dea, double histogram});

// Same 12/26/9 initialization as _calculateMacdLines, using only actual
// minute prices. Null leaves a hole in the trading clock. A missing minute
// breaks both the calculation and the drawn paths, unlike scheduled lunch.
List<_MacdMinute?> _intradayMacd(List<LinePoint> points, TencentMarket market) {
  final values = <_MacdMinute?>[];
  var fast = 0.0;
  var slow = 0.0;
  var signal = 0.0;
  DateTime? previous;
  for (final point in points) {
    if (!_hasPrice(point) || !point.value.isFinite || _isReference(point)) {
      values.add(null);
      previous = null;
      continue;
    }
    if (previous == null ||
        !isConsecutiveTradingMinute(previous, point.time, market)) {
      fast = slow = point.value;
      signal = 0;
    }
    previous = point.time;
    fast += (point.value - fast) * (2 / 13);
    slow += (point.value - slow) * (2 / 27);
    final dif = fast - slow;
    signal += (dif - signal) * (2 / 10);
    values.add((dif: dif, dea: signal, histogram: 2 * (dif - signal)));
  }
  return values;
}

class _IntradayMacdPainter extends CustomPainter {
  _IntradayMacdPainter({
    required this.strings,
    required this.points,
    required this.market,
    required this.focusIndex,
    required this.gridColor,
    this.fontFamilyFallback,
  }) : super(repaint: PaintingBinding.instance.systemFonts);

  final ChartStrings strings;
  final List<LinePoint> points;
  final TencentMarket market;
  final int? focusIndex;
  final Color gridColor;
  final List<String>? fontFamilyFallback;

  static const _dif = Color(0xFF323232);
  static const _dea = Color(0xFFFA7F18);
  static const _positive = Color(0xFFFC191A);
  static const _negative = Color(0xFF2EB222);

  static String _format(double value) => value != 0 && value.abs() < .0005
      ? value.toStringAsPrecision(3)
      : value.toStringAsFixed(3);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = Colors.white);
    final axis = _LineAxis(points, _TimeAxisMode.intraday, market: market);
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = _guideWidth;
    for (var i = 0; i <= axis.segments; i++) {
      final x = rect.width * i / axis.segments;
      canvas.drawLine(Offset(x, 0), Offset(x, rect.bottom), grid);
    }
    canvas.drawLine(rect.topLeft, rect.topRight, grid);
    canvas.drawLine(rect.bottomLeft, rect.bottomRight, grid);
    final labels = _ChartLabels(canvas, fontFamilyFallback, rect, onPlot: true);
    final values = _intradayMacd(points, market);
    var high = 0.0;
    var low = 0.0;
    var any = false;
    for (final row in values) {
      if (row == null) continue;
      any = true;
      high = max(high, max(row.dif, max(row.dea, row.histogram)));
      low = min(low, min(row.dif, min(row.dea, row.histogram)));
    }
    final focus = focusIndex;
    final focused = focus != null && focus >= 0 && focus < points.length;
    final showReadout = focused && rect.height >= 56;
    // The title is a separate control layered at the top left. Keep the
    // scale stationary while the user moves or dismisses the cursor.
    final top = min(rect.height * .45, 22.0);
    if (!any) {
      if (rect.height >= 40) {
        labels.draw(strings('暂无可用价格'), const Offset(3, 23),
            color: _axisInk, fitWidth: true);
      }
      return;
    }
    final plot = Rect.fromLTRB(0, top, rect.right, rect.bottom);
    final middle = (high + low) / 2;
    double xFor(int i) => axis.slots[i] / axis.totalSlots * rect.width;
    double yFor(double value) => high == low
        ? plot.center.dy
        : plot.top + (high - value) / (high - low) * plot.height;
    final baseline = yFor(0);
    canvas.drawLine(Offset(0, baseline), Offset(plot.right, baseline), grid);
    if ((baseline - plot.center.dy).abs() >= 2) {
      canvas.drawLine(plot.centerLeft, plot.centerRight, grid);
    }

    final bars = Paint()..strokeWidth = min(1.0, rect.width / axis.totalSlots);
    final dif = Path();
    final dea = Path();
    canvas.save();
    canvas.clipRect(plot);
    for (var i = 0; i < values.length; i++) {
      final row = values[i];
      if (row == null) continue;
      final x = xFor(i);
      if (row.histogram != 0) {
        bars.color = row.histogram > 0 ? _positive : _negative;
        canvas.drawLine(
            Offset(x, baseline), Offset(x, yFor(row.histogram)), bars);
      }
      if (i == 0 ||
          values[i - 1] == null ||
          !isConsecutiveTradingMinute(
              points[i - 1].time, points[i].time, market)) {
        dif.moveTo(x, yFor(row.dif));
        dea.moveTo(x, yFor(row.dea));
      } else {
        dif.lineTo(x, yFor(row.dif));
        dea.lineTo(x, yFor(row.dea));
      }
    }
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(dif, line..color = _dif);
    canvas.drawPath(dea, line..color = _dea);
    canvas.restore();

    if (focused) {
      final x = xFor(focus);
      canvas.drawLine(
          Offset(x, 0),
          Offset(x, rect.bottom),
          Paint()
            ..color = _plotCrosshair
            ..strokeWidth = 1);
      if (showReadout) _readout(canvas, rect.width, values[focus]);
    }
    if (rect.width >= 210) {
      labels.draw(_format(high), rect.topRight, alignment: Alignment.topRight);
    }
    if (plot.height >= 28 && high != low) {
      labels.draw(_format(middle), plot.centerRight - const Offset(0, 4),
          alignment: Alignment.centerRight);
    }
  }

  void _readout(Canvas canvas, double width, _MacdMinute? value) {
    if (width <= 6) return;
    String number(double? v) => v == null ? '—' : _format(v);
    final histogram = value?.histogram;
    final painter = TextPainter(
      text: TextSpan(
        style: TextStyle(
            fontSize: 11, height: 1.15, fontFamilyFallback: fontFamilyFallback),
        children: [
          TextSpan(
              text: 'DIF:${number(value?.dif)}  ',
              style: const TextStyle(color: _dif)),
          TextSpan(
              text: 'DEA:${number(value?.dea)}  ',
              style: const TextStyle(color: _dea)),
          TextSpan(
              text: 'MACD:${number(histogram)}',
              style: TextStyle(
                  color: histogram == null || histogram == 0
                      ? _dif
                      : histogram > 0
                          ? _positive
                          : _negative)),
        ],
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final scale = min(1.0, (width - 6) / painter.width);
    canvas.save();
    canvas.translate(3, 23);
    canvas.scale(scale);
    canvas.drawRect(
        Offset.zero & painter.size, Paint()..color = const Color(0xE6FFFFFF));
    painter.paint(canvas, Offset.zero);
    canvas.restore();
    painter.dispose();
  }

  @override
  bool shouldRepaint(covariant _IntradayMacdPainter oldDelegate) =>
      oldDelegate.strings != strings ||
      oldDelegate.points != points ||
      oldDelegate.market != market ||
      oldDelegate.gridColor != gridColor ||
      oldDelegate.focusIndex != focusIndex ||
      oldDelegate.fontFamilyFallback != fontFamilyFallback;
}
