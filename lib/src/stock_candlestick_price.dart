part of 'stock_candlestick_chart.dart';

// Embedded charts print the price scale over the plot. Place readouts first
// and suppress any lower-priority labels that would obscure them.
class _PriceLabels {
  _PriceLabels(this.canvas, this.bounds, this.fonts);

  final Canvas canvas;
  final Rect bounds;
  final List<String>? fonts;
  final _occupied = <Rect>[];

  Rect? draw(
    String text,
    double x,
    double y, {
    Color color = const Color(0xFF959595),
    Color? fill,
    bool bold = false,
    bool numeric = false,
    double leftInset = 0,
    double? maxWidth,
  }) {
    if (bounds.isEmpty) return null;
    final inset = fill == null ? 0.0 : 3.0;
    final available =
        math.min(bounds.width - leftInset, maxWidth ?? bounds.width) -
            inset * 2;
    if (available <= 0 || bounds.height <= inset) return null;
    final painter = TextPainter(
      text: TextSpan(
          text: text,
          style: TextStyle(
            fontSize: 12,
            height: 1.05,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
            fontFeatures: numeric ? const [FontFeature.tabularFigures()] : null,
            color: color,
            fontFamilyFallback: fonts,
          )),
      textDirection: TextDirection.ltr,
    )..layout();
    // Use a narrow numeric face on platforms with wide default digits.
    // Keep dates at the same cap height even when their label is wider.
    final cap = numeric
        ? math.min(
            painter.width, 6.0 * text.length - (text.contains('.') ? 3 : 0))
        : painter.width;
    final scaleY = math.min(
        1.0,
        math.min(available / (cap * 0.85),
            (bounds.height - inset) / painter.height));
    final scaleX = math.min(available, cap * scaleY) / painter.width;
    final width = painter.width * scaleX + 2 * inset;
    final height = painter.height * scaleY + inset;
    final box = Rect.fromLTWH(
        (x - width / 2).clamp(bounds.left + leftInset,
            math.max(bounds.left + leftInset, bounds.right - width)),
        (y - height / 2)
            .clamp(bounds.top, math.max(bounds.top, bounds.bottom - height)),
        width,
        height);
    if (_occupied.any((other) => other.overlaps(box.inflate(1)))) {
      painter.dispose();
      return null;
    }
    _occupied.add(box);
    if (fill != null) {
      canvas.drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(2)),
          Paint()..color = fill);
    }
    canvas.save();
    canvas.translate(box.left + inset, box.top + inset / 2);
    canvas.scale(scaleX, scaleY);
    painter.paint(canvas, Offset.zero);
    canvas.restore();
    painter.dispose();
    return box;
  }
}

enum _PriceTool {
  first('最早', Icons.keyboard_double_arrow_left),
  zoomIn('放大', Icons.add),
  zoomOut('缩小', Icons.remove),
  earlier('向前', Icons.chevron_left),
  later('向后', Icons.chevron_right),
  last('最新', Icons.keyboard_double_arrow_right);

  const _PriceTool(this.label, this.icon);
  final String label;
  final IconData icon;
}

const _toolCenter = 23.0;
const _badgeBlue = Color(0xFF4691ED);

bool _showPriceTools(Size size) => size.width >= 340 && size.height >= 210;

extension _EmbeddedCandlePrice on _CandlestickPainter {
  Widget _priceWidget() {
    final plot = CustomPaint(painter: this);
    if (!embedded) return plot;
    return LayoutBuilder(
        key: priceKey,
        builder: (context, constraints) {
          final size = constraints.biggest;
          final earlier = viewport.scrollX > 0.001;
          final later = viewport.scrollX + viewport.width <
              data.length * viewport._step - 0.001;
          return Stack(fit: StackFit.expand, children: [
            plot,
            if (!wide &&
                _showPriceTools(size) &&
                selectedIndex == null &&
                data.isNotEmpty)
              Positioned(
                left: 0,
                bottom: padding.bottom + _toolCenter - 18,
                child: Row(children: [
                  for (final tool in _PriceTool.values)
                    _priceButton(
                        tool,
                        switch (tool) {
                          _PriceTool.first || _PriceTool.earlier => earlier,
                          _PriceTool.last || _PriceTool.later => later,
                          _PriceTool.zoomIn => viewport.candleWidth < 28,
                          _PriceTool.zoomOut => viewport.candleWidth > 2,
                        }),
                ]),
              )
          ]);
        });
  }

  Widget _priceButton(_PriceTool tool, bool enabled) {
    return Padding(
      padding: EdgeInsets.only(right: tool == _PriceTool.first ? 22 : 16),
      child: Semantics(
        button: true,
        enabled: enabled,
        label: strings(tool.label),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          // A tap on a disabled icon must not select a candle underneath.
          excludeFromSemantics: !enabled,
          onTap: enabled ? () => onTool(tool) : () {},
          child: SizedBox(
            width: tool == _PriceTool.first ? 34 : 36,
            height: 36,
            child: Center(
                child: Container(
              width: 24,
              height: 24,
              decoration: const BoxDecoration(
                  shape: BoxShape.circle, color: Color(0xCAE9E9E9)),
              child: Icon(tool.icon,
                  size: switch (tool) {
                    _PriceTool.earlier || _PriceTool.later => 23,
                    _PriceTool.first || _PriceTool.last => 21,
                    _ => 19,
                  },
                  color: enabled
                      ? const Color(0xFF5E5E5E)
                      : const Color(0xFFD2D2D2)),
            )),
          ),
        ),
      ),
    );
  }

  void _drawDates(Canvas canvas, Rect frame) {
    final strip =
        Rect.fromLTWH(frame.left, frame.bottom, frame.width, padding.bottom);
    final labels = _PriceLabels(canvas, strip, fontFamilyFallback);
    final end = viewport.lastIndex;
    // With a fractional pan, a sliver of the previous body can be visible
    // even though its center and date tick are already off screen.
    final first = viewport.firstIndex;
    final start =
        first < end && !viewport.containsCenter(first) ? first + 1 : first;
    String date(int i) => data[i].time.toIso8601String().substring(0, 10);
    String clock(int i) => data[i].time.toIso8601String().substring(11, 16);
    final intraday = minutePeriod != null;
    if (wide) {
      final focus = selectedIndex;
      void mark(int i, {bool selected = false}) {
        final day = date(i).replaceAll('-', '/');
        final text = intraday
            ? '$day ${clock(i)}'
            : periodLabel == '月线' && !selected
                ? day.substring(0, 7)
                : day;
        labels.draw(text, viewport.focusX(i), strip.center.dy,
            maxWidth: intraday ? 112 : 74,
            color: selected ? Colors.white : const Color(0xFF959595),
            fill: selected ? _badgeBlue : null);
      }

      if (focus != null && viewport.containsBar(focus)) {
        mark(focus, selected: true);
      } else {
        mark(end);
        if (start != end) {
          mark(start);
          mark((start + end) ~/ 2);
        }
      }
      return;
    }
    const dateBackground = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0xFFEBEBEB), Color(0xFFF5F5F5), Color(0xFFF5F5F5)],
      stops: [0, 0.65, 1],
    );
    canvas.drawRect(
        strip, Paint()..shader = dateBackground.createShader(strip));
    final firstX = viewport.focusX(start);
    final lastX = viewport.focusX(end);
    final span = lastX - firstX;
    final acrossDays = intraday && date(start) != date(end);
    final stride = math.max(
        1,
        ((end - start + 1) /
                math.max(1, (span / (acrossDays ? 125 : 94)).round()))
            .round());
    final tick = Paint()..strokeWidth = 0.85;
    for (var i = start; i <= end; i++) {
      final major = (end - i) % stride == 0;
      final x = viewport.focusX(i);
      tick.color = major ? const Color(0xFF808080) : const Color(0xFFB7B7B7);
      canvas.drawLine(
          Offset(x, strip.top), Offset(x, strip.top + (major ? 5 : 3)), tick);
    }
    final y = strip.center.dy - 0.5;
    if (selectedIndex case final i?) {
      if (viewport.containsBar(i)) {
        final day = date(i).replaceAll('-', '/');
        labels.draw(intraday ? '$day ${clock(i)}' : day, viewport.focusX(i), y,
            color: Colors.white, fill: _badgeBlue);
      }
      return;
    }
    final monthly = periodLabel == '月线';
    String tickDate(int i) {
      if (intraday) {
        if (i == start || acrossDays || span < 120) {
          return '${date(i).substring(5)} ${clock(i)}';
        }
        return clock(i);
      }
      if (monthly) return date(i).substring(0, 7);
      if (i == start || span < 120) return date(i);
      return date(i).substring(5);
    }

    labels.draw(tickDate(end), lastX, y,
        maxWidth: intraday
            ? 72
            : monthly
                ? 46
                : span < 120
                    ? 70
                    : 40,
        color: const Color(0xFF4D4D4D));
    if (span < 120) return;
    labels.draw(
        tickDate(start),
        firstX +
            (intraday
                ? 32
                : monthly
                    ? 18
                    : 28),
        y,
        maxWidth: intraday
            ? 72
            : monthly
                ? 46
                : 64,
        color: const Color(0xFF808080));
    for (var i = end - stride; i > start; i -= stride) {
      labels.draw(tickDate(i), viewport.focusX(i), y,
          maxWidth: intraday
              ? 72
              : monthly
                  ? 46
                  : 40,
          color: const Color(0xFF808080));
    }
  }

  void _drawPriceOverlay(Canvas canvas, Rect frame, double low, double high,
      int digits, double Function(double) yFor) {
    final labels = _PriceLabels(canvas, frame, fontFamilyFallback);
    // A focused quote keeps its own solid guide alongside the last price.
    // Suppress the latter when the two would blend into a single line.
    final last = data.last;
    final fraction = focusFraction;
    final cursorPrice =
        fraction == null ? null : high - (high - low) * fraction;
    if (viewport.containsBar(data.length - 1) && !_missing(last.close)) {
      final y = yFor(last.close);
      final selection = selectedIndex;
      final focus =
          selection == null ? null : cursorPrice ?? data[selection].close;
      if (focus == null || (yFor(focus) - y).abs() > 1) {
        final dash = Paint()
          ..color = const Color(0xFFC5A86D)
          ..strokeWidth = 0.5;
        for (var x = frame.left; x < frame.right; x += 6) {
          canvas.drawLine(
              Offset(x, y), Offset(math.min(frame.right, x + 3), y), dash);
        }
      }
    }
    if (selectedIndex != null) {
      _drawCrosshair(canvas, frame, yFor,
          labels: labels, cursorPrice: cursorPrice);
    }
    if (frame.height >= 105 && frame.width >= 130) {
      _markExtremes(labels, yFor);
    }
    final divisions = frame.height >= 80 ? 4 : 1;
    for (var i = 0; i <= divisions; i++) {
      final value = high - (high - low) * i / divisions;
      final tick = labels.draw(
          value.toStringAsFixed(digits),
          frame.left,
          i == divisions
              ? frame.bottom - 12
              : frame.top + frame.height * i / divisions - 3,
          leftInset: 2.5,
          numeric: true,
          maxWidth: frame.width * 0.4);
      if (tick == null && i == divisions && (wide || periodLabel == '月线')) {
        labels.draw(
            value.toStringAsFixed(digits), frame.left, frame.bottom - 28,
            leftInset: 2.5, numeric: true, maxWidth: frame.width * 0.4);
      }
    }
  }

  void _markExtremes(_PriceLabels labels, double Function(double) yFor) {
    int? top;
    int? bottom;
    for (var i = viewport.firstIndex; i <= viewport.lastIndex; i++) {
      final bar = data[i];
      if (!_missing(bar.high) && (top == null || bar.high > data[top].high)) {
        top = i;
      }
      if (!_missing(bar.low) &&
          (bottom == null || bar.low < data[bottom].low)) {
        bottom = i;
      }
    }
    if (top != null && bottom != null && data[top].high <= data[bottom].low) {
      return;
    }
    void mark(int index, double value, double dy) {
      final x = viewport.focusX(index);
      var y = yFor(value) + dy;
      final bottom = labels.bounds.bottom;
      if ((wide || periodLabel == '月线') &&
          x < labels.bounds.left + 60 &&
          dy < 0) {
        // Keep the upper scale value visible when a long decline starts
        // right at the left edge of the window.
        y = math.max(y, labels.bounds.top + 20.5);
      }
      if (!wide &&
          _showPriceTools(Size(
              labels.bounds.right + padding.left, bottom + padding.bottom)) &&
          x < 340 &&
          selectedIndex == null &&
          (bottom - _toolCenter - y).abs() < 20) {
        y = bottom - y < _toolCenter ? bottom - 6 : bottom - _toolCenter - 21;
      }
      final direction = x > labels.bounds.center.dx ? -1 : 1;
      const ink = Color(0xFF000000);
      final text = value.toStringAsFixed(_decimalsAt(index));
      final offset = wide ? 12 + math.min(text.length, 7) * 3 : 26;
      final box = labels.draw(text, x + direction * offset, y,
          color: ink, bold: true, numeric: true, maxWidth: 42);
      if (box == null) return;
      // Paint the pointer directly so it also works with numeric-only fonts.
      final pen = Paint()
        ..color = ink
        ..strokeWidth = 0.9;
      final tip = Offset(x, box.center.dy);
      final tail =
          Offset(direction > 0 ? box.left - 2 : box.right + 2, box.center.dy);
      labels._occupied.add(Rect.fromPoints(tip, tail).inflate(2.5));
      labels.canvas.drawLine(tip, tail, pen);
      for (final sign in [-1, 1]) {
        labels.canvas
            .drawLine(tip, tip + Offset(direction * 3.0, sign * 2.4), pen);
      }
    }

    if (top != null) mark(top, data[top].high, -11);
    if (bottom != null) mark(bottom, data[bottom].low, 11);
  }

  void _drawEmbeddedFocus(
      _PriceLabels labels, double x, double? y, String close, String ohlc) {
    final frame = labels.bounds;
    if (y != null) {
      labels.draw(close, x < frame.center.dx ? frame.right : frame.left, y,
          numeric: true, color: Colors.white, fill: _badgeBlue);
    }
    // Keep the readout away from a selected close near the upper edge.
    labels.draw(ohlc, frame.center.dx,
        y != null && y < frame.top + 28 ? frame.bottom : frame.top,
        color: const Color(0xFF263342), fill: const Color(0xF5FFFFFF));
  }
}
