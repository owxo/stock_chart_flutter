part of 'tencent_stock_chart_page.dart';

// Portrait quote plots use half-point guides and one-point data lines.
// The tape uses a brighter red than the values and bars in this plot.
const _lineRise = Color(0xFFE73030);
const _flatVolume = Color(0xFFB7B7B7);
const _axisInk = Color(0xFF959595);
const _quoteGuide = Color(0xFFBEA174);
const _guideWidth = .5;
const _plotCrosshair = Color(0xFF666666);
const _selectionBlue = Color(0xFF4691ED);

bool _hasPrice(LinePoint point) =>
    point is TencentMinutePoint ? point.hasPrice : point.value > 0;

bool _isReference(LinePoint point) =>
    point is TencentMinutePoint && point.isReference;

// Shade only reported minutes past the instrument's regular close.
// A null cutoff leaves other markets and multi-day plots untouched.
void _shadeAfterHours(
    Canvas canvas, Rect rect, _LineAxis axis, int? regularCloseMinute) {
  if (regularCloseMinute == null || axis.closeMinute <= regularCloseMinute) {
    return;
  }
  // A restored HK afternoon excludes the lunch break from the horizontal
  // scale. On a half day the close belongs to the morning segment.
  final closeSlot = regularCloseMinute == 720
      ? regularCloseMinute - axis.openMinute
      : axis.totalSlots - (axis.closeMinute - regularCloseMinute);
  final start = rect.left + rect.width * closeSlot / axis.totalSlots;
  canvas.drawRect(Rect.fromLTRB(start, rect.top, rect.right, rect.bottom),
      Paint()..color = const Color(0x0F536FAC));
  canvas.drawLine(
      Offset(start, rect.top),
      Offset(start, rect.bottom),
      Paint()
        ..color = const Color(0x66536FAC)
        ..strokeWidth = 0.8);
}

// Keep the familiar two decimals unless they would turn a move into ±0.00%.
int _percentDigits(double percent) {
  var scaled = percent.abs() * 100;
  var digits = 2;
  while (scaled > 0 && scaled < 0.5 && digits < 15) {
    scaled *= 10;
    digits++;
  }
  return digits;
}

class _IntradayPricePainter extends CustomPainter {
  // Web fonts can become available after the first quote has been painted.
  _IntradayPricePainter({
    this.strings = ChartStrings.zh,
    required this.points,
    required this.fontFamilyFallback,
    required this.gridColor,
    required this.lineColor,
    required this.avgColor,
    this.referencePrice,
    this.showPercentages = true,
    this.showAverage = true,
    this.focusY,
    this.priceDecimals = 2,
    this.market = TencentMarket.mainland,
    this.regularCloseMinute,
    this.axisMode = _TimeAxisMode.intraday,
    this.focusIndex,
    this.embedded = false,
    this.grouped = false,
  }) : super(repaint: PaintingBinding.instance.systemFonts);

  final ChartStrings strings;
  final List<LinePoint> points;
  final List<String>? fontFamilyFallback;
  final Color gridColor;
  final Color lineColor;
  final Color avgColor;
  final double? referencePrice;
  final bool showPercentages;
  final bool showAverage;
  final double? focusY;
  final int priceDecimals;
  final TencentMarket market;
  final int? regularCloseMinute;
  final _TimeAxisMode axisMode;
  final int? focusIndex;
  final bool embedded;
  final bool grouped;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size,
        Paint()..color = embedded ? Colors.white : const Color(0xFFF5F5F5));

    final inset = _lineInset(embedded);
    final padding = EdgeInsets.fromLTRB(
        inset, embedded ? 0 : 8, inset, embedded ? 16.5 : 22);
    final rect = Rect.fromLTWH(
      padding.left,
      padding.top,
      size.width - padding.left - padding.right,
      size.height - padding.top - padding.bottom,
    );
    if (rect.width <= 0 || rect.height <= 0 || points.isEmpty) return;

    // Right-edge quote lane, similar to mobile trading apps.
    if (!embedded) {
      final lane = Rect.fromLTWH(rect.right - 2, rect.top, 2, rect.height);
      canvas.drawRect(lane, Paint()..color = const Color(0xFFE8EAEE));
    }

    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = embedded ? _guideWidth : 0.8;
    for (var i = 0; i <= 4; i++) {
      final y = rect.top + rect.height * i / 4;
      canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y), grid);
    }
    final axis = _LineAxis(points, axisMode, market: market);
    _shadeAfterHours(canvas, rect, axis, regularCloseMinute);
    final verticalSegments = axis.segments;
    for (var i = 0; i <= verticalSegments; i++) {
      final x = rect.left + rect.width * i / verticalSegments;
      canvas.drawLine(Offset(x, rect.top), Offset(x, rect.bottom), grid);
    }

    final slots = axis.slots;
    double xFor(int i) => rect.left + slots[i] / axis.totalSlots * rect.width;
    final prices = _ChartLabels(
      canvas,
      fontFamilyFallback,
      Rect.fromLTWH(0, 0, size.width, rect.bottom),
      onPlot: embedded,
    );
    final focus = focusIndex;
    final selected = focus != null && focus >= 0 && focus < points.length
        ? points[focus]
        : null;
    final cross = Paint()
      ..color = embedded ? _plotCrosshair : const Color(0xFF7A7A7A)
      ..strokeWidth = embedded ? 1 : 0.8;
    if (selected != null) {
      final fx = xFor(focus!);
      canvas.drawLine(Offset(fx, rect.top), Offset(fx, rect.bottom), cross);
    }
    _drawTimeAxis(canvas, rect, padding.bottom, axis,
        selected == null ? null : xFor(focus!), selected?.time);

    var minValue = double.infinity;
    var maxValue = double.negativeInfinity;
    var axisDecimals = priceDecimals;
    for (final p in points) {
      if (!_hasPrice(p)) continue;
      minValue = mathMin(minValue, p.value);
      maxValue = mathMax(maxValue, p.value);
      if (p is TencentMinutePoint) {
        if (p.priceDecimals > axisDecimals) axisDecimals = p.priceDecimals;
        if (p.averagePrice != null) {
          minValue = mathMin(minValue, p.averagePrice!);
          maxValue = mathMax(maxValue, p.averagePrice!);
        }
      }
    }
    // Volume can be valid even when every price rounded to zero.
    if (!minValue.isFinite) {
      prices.draw(strings('暂无可用价格'), rect.center,
          alignment: Alignment.center, fitWidth: true);
      return;
    }
    final base = (referencePrice ?? 0) > 0 ? referencePrice : null;
    final center = base ?? (minValue + maxValue) / 2;
    final spread = mathMax(maxValue - center, center - minValue);
    // A fixed minimum of 0.01 overwhelms flat sub-cent prices. Only the
    // scale needs extra decimals to distinguish its bounds from the quote.
    final halfRange = embedded
        ? intradayHalfRange(center, spread, axisDecimals, fiveMinute: grouped)
        : spread > center * 1e-12
            ? spread * 1.06
            : center * 0.01;
    maxValue = center + halfRange;
    minValue = mathMax(0, center - halfRange);
    if (maxValue <= minValue) return;
    while (axisDecimals < 20) {
      final middle = center.toStringAsFixed(axisDecimals);
      if (minValue.toStringAsFixed(axisDecimals) != middle &&
          maxValue.toStringAsFixed(axisDecimals) != middle) {
        break;
      }
      axisDecimals++;
    }

    double yFor(double value) {
      final t = (value - minValue) / (maxValue - minValue);
      return rect.bottom - t * rect.height;
    }

    final midY = yFor(center);
    void dashedLine(double y, Color color) {
      final dash = Paint()
        ..color = color
        ..strokeWidth = embedded ? _guideWidth : 0.8;
      for (var x = rect.left; x < rect.right; x += embedded ? 6 : 4) {
        canvas.drawLine(Offset(x, y),
            Offset(mathMin(x + (embedded ? 3 : 1.6), rect.right), y), dash);
      }
    }

    if (base != null) {
      dashedLine(midY, embedded ? _plotCrosshair : const Color(0xFFB8C0CC));
    }
    if (embedded &&
        axisMode == _TimeAxisMode.intraday &&
        _hasPrice(points.last) &&
        !_isReference(points.last) &&
        points.last.value != base) {
      dashedLine(yFor(points.last.value), _quoteGuide);
    }

    // Never interpolate across missing prices, overnight gaps or missing
    // minutes. A single valid observation still gets a visible marker.
    final linePath = Path();
    final referencePath = Path();
    const referenceColor = Color(0xFF8796A9);
    final avgPath = Path();
    final dot = Paint()..color = lineColor;
    Offset? isolated;
    bool hadPrice = false;
    bool hadAverage = false;
    for (var i = 0; i < points.length; i++) {
      final point = points[i];
      final hasPrice = _hasPrice(point);
      final reference = _isReference(point);
      final consecutive = i > 0 &&
          hasPrice &&
          hadPrice &&
          (grouped
              ? connectsFiveMinute(points[i - 1], point)
              : isConsecutiveTradingMinute(
                  points[i - 1].time, point.time, market));
      final continuous =
          consecutive && _isReference(points[i - 1]) == reference;
      if (!continuous && isolated != null) {
        dot.color = _isReference(points[i - 1]) ? referenceColor : lineColor;
        canvas.drawCircle(isolated, 1.3, dot);
      }
      isolated = null;
      hadPrice = hasPrice;
      if (!hasPrice) {
        hadAverage = false;
        continue;
      }
      final x = xFor(i);
      final y = yFor(point.value);
      final path = reference ? referencePath : linePath;
      if (continuous) {
        path.lineTo(x, y);
      } else {
        path.moveTo(x, y);
        isolated = Offset(x, y);
      }
      final average = point is TencentMinutePoint ? point.averagePrice : null;
      if (average != null) {
        // The cumulative average remains valid across quote-only moves.
        if (consecutive && hadAverage) {
          avgPath.lineTo(x, yFor(average));
        } else {
          avgPath.moveTo(x, yFor(average));
        }
      }
      hadAverage = average != null;
    }
    if (isolated != null) {
      dot.color = _isReference(points.last) ? referenceColor : lineColor;
      canvas.drawCircle(isolated, 1.3, dot);
    }
    canvas.drawPath(
      referencePath,
      Paint()
        ..color = referenceColor
        ..strokeWidth = 1.3
        ..style = PaintingStyle.stroke,
    );
    canvas.drawPath(
      linePath,
      Paint()
        ..color = lineColor
        ..strokeWidth = embedded ? 1 : 0.9
        ..strokeJoin = embedded ? StrokeJoin.round : StrokeJoin.miter
        ..isAntiAlias = embedded
        ..style = PaintingStyle.stroke,
    );
    if (showAverage) {
      canvas.drawPath(
        avgPath,
        Paint()
          ..color = avgColor
          ..strokeWidth = 1.0
          ..style = PaintingStyle.stroke,
      );
    }

    if (selected != null && _hasPrice(selected)) {
      final fx = xFor(focus!);
      final followsTouch =
          focusY != null && focusY! >= rect.top && focusY! <= rect.bottom;
      final fy = followsTouch ? focusY! : yFor(selected.value);
      final value = followsTouch
          ? minValue + (rect.bottom - fy) / rect.height * (maxValue - minValue)
          : selected.value;
      canvas.drawLine(Offset(rect.left, fy), Offset(rect.right, fy), cross);
      final reference = _isReference(selected);
      dot.color = reference ? referenceColor : lineColor;
      if (!followsTouch) canvas.drawCircle(Offset(fx, fy), 2.2, dot);
      final decimals = selected is TencentMinutePoint &&
              selected.priceDecimals > priceDecimals
          ? selected.priceDecimals
          : priceDecimals;
      final onLeft = embedded && fx > rect.center.dx;
      final price = value.toStringAsFixed(decimals);
      prices.draw(
        !followsTouch && reference ? strings('参考 {0}', [price]) : price,
        Offset(onLeft ? rect.left : rect.right, fy),
        alignment: onLeft ? Alignment.centerLeft : Alignment.centerRight,
        highlighted: true,
      );
    } else if (selected != null) {
      prices.draw(strings('价格不可用'), Offset(rect.right - 2, rect.center.dy),
          alignment: Alignment.centerRight, highlighted: true, fitWidth: true);
    }

    final labelX = embedded ? 2.0 : 4.0;
    final rightX = rect.right - (embedded ? 1 : 2);
    final labelTop = embedded ? .4 : 1.0;
    final labelBottom = rect.bottom - (embedded ? 9 : 0);
    final labelMid = midY - (embedded ? 4 : 0);
    prices.draw(
        maxValue.toStringAsFixed(axisDecimals), Offset(labelX, labelTop),
        color: embedded ? _lineRise : const Color(0xFFE53935));
    prices.draw(
      minValue.toStringAsFixed(axisDecimals),
      Offset(labelX, labelBottom),
      color: embedded ? _askGreen : const Color(0xFF16A34A),
      alignment: Alignment.bottomLeft,
    );
    if (base != null) {
      prices.draw(base.toStringAsFixed(priceDecimals), Offset(labelX, labelMid),
          alignment: Alignment.centerLeft);
      if (!showPercentages) return;
      final topPct = (maxValue - base) / base * 100;
      final bottomPct = (minValue - base) / base * 100;
      final digits = _percentDigits(mathMin(topPct.abs(), bottomPct.abs()));
      prices.draw(
        '${topPct.toStringAsFixed(digits)}%',
        Offset(rightX, labelTop),
        alignment: Alignment.topRight,
        color: embedded ? _lineRise : const Color(0xFFE53935),
      );
      prices.draw('${0.toStringAsFixed(digits)}%', Offset(rightX, labelMid),
          alignment: Alignment.centerRight);
      prices.draw(
        '${bottomPct.toStringAsFixed(digits)}%',
        Offset(rightX, labelBottom),
        alignment: Alignment.bottomRight,
        color: embedded ? _askGreen : const Color(0xFF16A34A),
      );
    }
  }

  void _drawTimeAxis(Canvas canvas, Rect rect, double height, _LineAxis axis,
      double? focusX, DateTime? time) {
    final times = _ChartLabels(canvas, fontFamilyFallback,
        Rect.fromLTWH(rect.left, rect.bottom, rect.width, height),
        onPlot: embedded);
    final timeY = times.bounds.center.dy;
    if (time != null && focusX != null) {
      final date = embedded
          ? _dateLabel(time).replaceAll('-', '/')
          : axis.spansYears
              ? _dateLabel(time)
              : _formatMonthDay(time.month * 100 + time.day);
      final clock = _formatClock(time.hour * 60 + time.minute);
      times.draw(axisMode == _TimeAxisMode.multiDay ? '$date $clock' : clock,
          Offset(focusX, timeY),
          alignment: Alignment.center, highlighted: true);
    }
    if (axisMode == _TimeAxisMode.intraday) {
      times.draw(_formatClock(axis.openMinute), Offset(rect.left, timeY),
          alignment: Alignment.centerLeft);
      final cutoff = regularCloseMinute;
      final trailing = _formatClock(axis.closeMinute);
      final separateClose = cutoff != null &&
          cutoff < axis.closeMinute &&
          (market == TencentMarket.uk || market == TencentMarket.us) &&
          rect.width >= 240;
      times.draw(
          separateClose ? '${_formatClock(cutoff)} / $trailing' : trailing,
          Offset(rect.right, timeY),
          alignment: Alignment.centerRight);
      times.draw(
          _formatClock(axis.openMinute + axis.middleSlot),
          Offset(rect.left + rect.width * axis.middleSlot / axis.totalSlots,
              timeY),
          alignment: Alignment.center);
    } else {
      final days = axis.days;
      final dayWidth = rect.width / axis.segments;
      for (var i = 0; i < days.length; i++) {
        final x = rect.left + (i + 0.5) * dayWidth;
        var label = _formatMonthDay(days[i]);
        if (axis.spansYears) {
          final year = (days[i] ~/ 10000).toString();
          label = '${dayWidth >= 58 ? year : year.substring(2)}/$label';
        }
        times.draw(label, Offset(x, timeY), alignment: Alignment.center);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _IntradayPricePainter oldDelegate) {
    return oldDelegate.strings != strings ||
        oldDelegate.embedded != embedded ||
        oldDelegate.gridColor != gridColor ||
        oldDelegate.grouped != grouped ||
        oldDelegate.points != points ||
        oldDelegate.fontFamilyFallback != fontFamilyFallback ||
        oldDelegate.referencePrice != referencePrice ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.avgColor != avgColor ||
        oldDelegate.showAverage != showAverage ||
        oldDelegate.focusY != focusY ||
        oldDelegate.showPercentages != showPercentages ||
        oldDelegate.priceDecimals != priceDecimals ||
        oldDelegate.market != market ||
        oldDelegate.regularCloseMinute != regularCloseMinute ||
        oldDelegate.axisMode != axisMode ||
        oldDelegate.focusIndex != focusIndex;
  }
}

// The readout and its bar must use the same direction, including when
// a gap, reference quote or session change makes direction unknowable.
Color _minuteBarColor(List<LinePoint> points, int i, TencentMarket market,
    bool grouped, Color up, Color down, Color neutral) {
  if (i <= 0 || i >= points.length) return neutral;
  final previous = points[i - 1];
  final current = points[i];
  if (!_hasPrice(previous) ||
      !_hasPrice(current) ||
      _isReference(previous) ||
      _isReference(current)) {
    return neutral;
  }
  final connected = grouped
      ? connectsFiveMinute(previous, current)
      : isConsecutiveTradingMinute(previous.time, current.time, market);
  if (!connected || current.value == previous.value) return neutral;
  return current.value > previous.value ? up : down;
}

class _IntradayVolumePainter extends CustomPainter {
  _IntradayVolumePainter({
    this.strings = ChartStrings.zh,
    required this.points,
    required this.fontFamilyFallback,
    required this.gridColor,
    required this.upColor,
    required this.downColor,
    this.isTurnover = false,
    this.inline = false,
    this.closingTotal,
    this.market = TencentMarket.mainland,
    this.regularCloseMinute,
    this.axisMode = _TimeAxisMode.intraday,
    this.focusIndex,
    this.embedded = false,
    this.grouped = false,
  }) : super(repaint: PaintingBinding.instance.systemFonts);

  final ChartStrings strings;
  final List<LinePoint> points;
  final List<String>? fontFamilyFallback;
  final Color gridColor;
  final Color upColor;
  final Color downColor;
  final bool isTurnover;
  final bool inline;
  final double? closingTotal;
  final TencentMarket market;
  final int? regularCloseMinute;
  final _TimeAxisMode axisMode;
  final int? focusIndex;
  final bool embedded;
  final bool grouped;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size,
        Paint()..color = embedded ? Colors.white : const Color(0xFFF3F3F3));
    final inset = _lineInset(embedded);
    final rect = Rect.fromLTWH(inset, embedded ? 0 : 1, size.width - 2 * inset,
        size.height - (embedded ? 0 : 6));
    if (rect.width <= 0 || rect.height <= 0 || points.isEmpty) return;

    if (!embedded) {
      final lane = Rect.fromLTWH(rect.right - 2, rect.top, 2, rect.height);
      canvas.drawRect(lane, Paint()..color = const Color(0xFFE8EAEE));
    }

    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = embedded ? _guideWidth : 0.8;
    canvas.drawLine(
        Offset(rect.left, rect.top), Offset(rect.right, rect.top), grid);
    final axis = _LineAxis(points, axisMode, market: market);
    _shadeAfterHours(canvas, rect, axis, regularCloseMinute);
    final verticalSegments = axis.segments;
    for (var i = 0; i <= verticalSegments; i++) {
      final x = rect.left + rect.width * i / verticalSegments;
      canvas.drawLine(Offset(x, rect.top), Offset(x, rect.bottom), grid);
    }

    if (embedded) {
      canvas.drawLine(rect.centerLeft, rect.centerRight, grid);
      canvas.drawLine(rect.bottomLeft, rect.bottomRight, grid);
    }
    var maxV = 0.0;
    var hasVolume = false;
    var corrected = false;
    // The closing interval remains selectable but is not a minute bar.
    final barCount = closingTotal == null ? points.length : points.length - 1;
    for (var i = 0; i < barCount; i++) {
      final point = points[i];
      final volume = point is TencentMinutePoint ? point.volume : null;
      if (volume == null) continue;
      hasVolume = true;
      if (point is TencentMinutePoint && point.volumeCorrected) {
        corrected = true;
      }
      maxV = mathMax(maxV, volume);
    }
    final labels =
        _ChartLabels(canvas, fontFamilyFallback, rect, onPlot: embedded);
    final metric = strings(isTurnover ? '成交额' : '成交量');
    final hasMenu = embedded && axisMode == _TimeAxisMode.intraday;
    if (!hasVolume && closingTotal == null) {
      labels.draw(strings('暂无{0}数据', [metric]),
          Offset(rect.left, rect.top + (hasMenu ? 24 : 2)),
          fitWidth: true, color: const Color(0xFF6B7785));
      return;
    }

    final slots = axis.slots;
    final totalSlots = axis.totalSlots;
    final unitKey = switch (market) {
      TencentMarket.mainland || TencentMarket.beijing => '手',
      TencentMarket.hongKong when isTurnover => '港元',
      _ => '股',
    };
    final unit = strings(unitKey);
    final pitch = rect.width / (totalSlots + 1) * (grouped ? 5 : 1);
    final barW = embedded
        ? mathMax(1, pitch - (grouped ? 0 : .1))
        : mathMax(1, pitch * .92);
    final barPaint = Paint();
    canvas.save();
    canvas.clipRect(rect);
    for (var i = 0; i < barCount; i++) {
      final point = points[i];
      final volume = point is TencentMinutePoint ? point.volume : null;
      if (volume == null || volume <= 0) continue;
      // Keep the linear scale and selected values exact. Positive increments
      // below a logical pixel get a faint baseline tick, never zero or gaps.
      final height = volume /
          maxV *
          (embedded ? mathMax(1, rect.height - 1.5) : rect.height);
      final h = mathMax(1.0, height);
      final x = rect.left + slots[i] / totalSlots * rect.width;
      final left = x - barW / 2;
      final top = rect.bottom - h - (embedded ? 1.5 : 0);
      final color = _minuteBarColor(points, i, market, grouped, upColor,
          downColor, embedded ? _flatVolume : const Color(0xFF8FA0B3));
      canvas.drawRect(
        Rect.fromLTWH(left, top, embedded ? barW : mathMax(1.0, barW - .4), h),
        barPaint
          ..color = color.withValues(
              alpha: height < 1
                  ? 0.6
                  : embedded
                      ? 1
                      : .9),
      );
    }
    canvas.restore();
    if (focusIndex != null && focusIndex! >= 0 && focusIndex! < points.length) {
      final x = rect.left + slots[focusIndex!] / totalSlots * rect.width;
      final cross = Paint()
        ..color = embedded ? _plotCrosshair : const Color(0xFF8FA0B3)
        ..strokeWidth = embedded ? 1 : 0.8;
      if (embedded) {
        canvas.drawLine(Offset(x, rect.top), Offset(x, rect.bottom), cross);
      } else {
        for (var y = rect.top; y < rect.bottom; y += 4) {
          canvas.drawLine(
            Offset(x, y),
            Offset(x, mathMin(y + 2, rect.bottom)),
            cross,
          );
        }
      }
      final point = points[focusIndex!];
      final total = focusIndex == points.length - 1 ? closingTotal : null;
      final volume =
          total ?? (point is TencentMinutePoint ? point.volume : null);
      if (!inline && volume != null) {
        final text = volume == volume.truncateToDouble()
            ? volume.toStringAsFixed(0)
            : volume.toStringAsFixed(isTurnover ? 3 : 2);
        final prefix = total != null
            ? '${strings('汇总')} '
            : point is TencentMinutePoint && point.volumeCorrected
                ? '${strings('修订后')} '
                : '';
        labels.draw('$prefix$text $unit', Offset(rect.right - 2, rect.top + 17),
            alignment: Alignment.topRight, highlighted: true, fitWidth: true);
      } else if (!inline) {
        final revised = point is TencentMinutePoint && point.volumeRevised;
        final field = strings(isTurnover ? '额' : '量');
        labels.draw(
            strings(revised ? '累计{0}回退，本分钟{0}不可用' : '本分钟{0}不可用', [field]),
            Offset(rect.right - 2, rect.top + 17),
            fitWidth: true,
            alignment: Alignment.topRight,
            highlighted: true);
      }
    }
    final notice = corrected ? ' · ${strings('有修订')}' : '';
    if (!inline || corrected) {
      labels.draw(
          inline
              ? strings('有修订')
              : '${strings('{0}（{1}）', [metric, unit])}$notice',
          Offset(rect.left, rect.top + (inline || hasMenu ? 24 : 2)),
          fitWidth: true,
          color: const Color(0xFF6B7785));
    }
    String tick(double v) => embedded && v < 100000 && unitKey == '手'
        ? v.toStringAsFixed(0)
        : _formatVolumeCompact(v, strings);
    labels.draw(tick(maxV),
        Offset(rect.right - (embedded ? 0 : 1), rect.top + (embedded ? 0 : 2)),
        alignment: Alignment.topRight);
    if (maxV > 0) {
      labels.draw(
          tick(maxV / 2),
          Offset(rect.right - (embedded ? 0 : 1),
              rect.center.dy - (embedded ? 4 : 0)),
          alignment: Alignment.centerRight);
    }
  }

  @override
  bool shouldRepaint(covariant _IntradayVolumePainter oldDelegate) {
    return oldDelegate.strings != strings ||
        oldDelegate.embedded != embedded ||
        oldDelegate.gridColor != gridColor ||
        oldDelegate.grouped != grouped ||
        oldDelegate.points != points ||
        oldDelegate.upColor != upColor ||
        oldDelegate.downColor != downColor ||
        oldDelegate.inline != inline ||
        oldDelegate.isTurnover != isTurnover ||
        oldDelegate.closingTotal != closingTotal ||
        oldDelegate.fontFamilyFallback != fontFamilyFallback ||
        oldDelegate.market != market ||
        oldDelegate.regularCloseMinute != regularCloseMinute ||
        oldDelegate.axisMode != axisMode ||
        oldDelegate.focusIndex != focusIndex;
  }
}

String _formatClock(int minute) =>
    '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';

/// Paint focus labels first so nearby ticks yield to their measured bounds.
class _ChartLabels {
  _ChartLabels(this.canvas, this.fontFamilyFallback, this.bounds,
      {this.onPlot = false});

  final List<String>? fontFamilyFallback;
  final bool onPlot;

  final Canvas canvas;
  final Rect bounds;
  final _occupied = <Rect>[];

  void draw(
    String text,
    Offset anchor, {
    Alignment alignment = Alignment.topLeft,
    Color? color,
    bool highlighted = false,
    bool fitWidth = false,
  }) {
    final ink = highlighted
        ? Colors.white
        : color ?? (onPlot ? _axisInk : const Color(0xFF9AA5B1));
    final percent = onPlot && text.endsWith('%');
    final style = TextStyle(
      fontFamily: onPlot ? 'DIN Alternate' : null,
      fontFamilyFallback: fontFamilyFallback,
      color: ink,
      fontSize: onPlot
          ? 12
          : highlighted
              ? 10
              : 9.5,
      fontWeight: onPlot
          ? FontWeight.w700
          : highlighted
              ? FontWeight.w600
              : FontWeight.w500,
      letterSpacing: onPlot ? (percent || text.contains(':') ? .2 : .32) : null,
      height: onPlot ? 1.15 : null,
    );
    // Keep the full-width system percent glyph next to the narrow digits.
    final painter = TextPainter(
      text: percent
          ? TextSpan(children: [
              TextSpan(text: text.substring(0, text.length - 1), style: style),
              TextSpan(
                  text: '%',
                  style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: ink,
                      fontFamilyFallback: fontFamilyFallback,
                      height: 1.15)),
            ])
          : TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    try {
      final padding = !highlighted
          ? Offset.zero
          : onPlot
              ? const Offset(3, 0.5)
              : const Offset(7, 3);
      // Long translated notices should still be visible beside the order
      // book. Axis ticks keep their common font size and collision rules.
      final width = bounds.width - padding.dx * 2;
      if (width <= 0 || (!fitWidth && painter.width > width)) return;
      final scale = painter.width > width ? width / painter.width : 1.0;
      final size = Size(
          scale < 1 ? bounds.width : painter.width + padding.dx * 2,
          painter.height * scale + padding.dy * 2);
      if (size.height > bounds.height) return;
      final origin = anchor - alignment.alongSize(size);
      final rect = Offset(
            origin.dx.clamp(bounds.left, bounds.right - size.width),
            origin.dy.clamp(bounds.top, bounds.bottom - size.height),
          ) &
          size;
      if (_occupied.any(rect.overlaps)) return;
      _occupied.add(rect.inflate(2));
      if (highlighted) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, Radius.circular(onPlot ? 2 : 4)),
          Paint()..color = onPlot ? _selectionBlue : const Color(0xFF4E8FE7),
        );
      } else if (onPlot) {
        // Keep the prior close and percentage legible at line crossings.
        canvas.drawRect(rect, Paint()..color = const Color(0xACFFFFFF));
      }
      final offset = rect.topLeft + padding;
      if (scale < 1) {
        canvas.save();
        canvas.translate(offset.dx, offset.dy);
        canvas.scale(scale);
        painter.paint(canvas, Offset.zero);
        canvas.restore();
      } else {
        painter.paint(canvas, offset);
      }
    } finally {
      painter.dispose();
    }
  }
}

String _formatVolumeCompact(double value, ChartStrings strings) {
  if (strings.compactThousands(value) case final text?) return text;
  if (value >= 10000) {
    return '${(value / 10000).toStringAsFixed(2)}${strings('万')}';
  }
  return value == value.truncateToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(2);
}
