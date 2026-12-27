part of 'futures_comparison.dart';

class _TimeChart extends StatefulWidget {
  const _TimeChart(
      this.instrument, this.points, this.snapshot, this.tr, this.session);
  final FuturesSession? session;
  final ExampleLanguage tr;
  final Future<FuturesQuote>? snapshot;
  final Instrument instrument;
  final List<MinutePrice> points;
  @override
  State<_TimeChart> createState() => _TimeChartState();
}

class _TimeChartState extends State<_TimeChart> {
  int? _active;
  bool _side = true;
  @override
  Widget build(BuildContext context) {
    final tr = widget.tr;
    final instrument = widget.instrument;
    final points = widget.points;
    final index = _active ?? points.length - 1;
    final point = points[index];
    final session = widget.session;
    final length = session != null
        ? session.end - session.start
        : instrument.forex
            ? instrument.forexSpan
            : math.max(1, points.last.slot);
    return LayoutBuilder(builder: (_, box) {
      final sidebar = instrument.domestic && _side && box.maxWidth >= 310;
      final sideWidth = sidebar ? box.maxWidth * .305 : 0.0;
      void focus(Offset pos) {
        final slot = (session?.start ?? 0) +
            (pos.dx - _Plot.inset) /
                (box.maxWidth - sideWidth - _Plot.inset * 2) *
                length;
        var lo = 0, hi = points.length - 1;
        while (lo < hi) {
          final mid = (lo + hi) ~/ 2;
          if (points[mid].slot < slot) {
            lo = mid + 1;
          } else {
            hi = mid;
          }
        }
        if (lo > 0 && slot - points[lo - 1].slot < points[lo].slot - slot) lo--;
        if (lo != _active) setState(() => _active = lo);
      }

      Widget step(bool forward) => SizedBox(
          width: 30,
          height: 30,
          child: IconButton(
            tooltip: tr(forward ? '下一条报价' : '上一条报价'),
            onPressed: (forward ? index == points.length - 1 : index == 0)
                ? null
                : () => setState(() => _active = index + (forward ? 1 : -1)),
            padding: EdgeInsets.zero,
            icon: Icon(forward ? Icons.chevron_right : Icons.chevron_left,
                size: 18),
          ));
      final delta =
          point.price - (points.first.previousClose ?? points.first.price);
      final sign = delta > 0 ? '+' : '';
      final change =
          '$sign${instrument.format(delta)}  $sign${(100 * delta / points.first.price).toStringAsFixed(instrument.forex ? 4 : 3)}%';
      final when = _active == null
          ? tr('最新')
          : stamp(point.time, 16).substring(instrument.domestic ? 5 : 11);
      final details = instrument.domestic
          ? tr('{0}  价 {1}  量 {2}手  仓 {3}手', [
              stamp(point.time, 16).substring(11),
              instrument.format(point.price),
              point.volume,
              point.interest ?? '--'
            ])
          : '$when  ${instrument.format(point.price)}   ${tr('较首价')}  $change';
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
              child: InkWell(
                  onTap: () => setState(() => _active = null),
                  child: Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(details,
                                style: TextStyle(
                                    fontSize: 12.5, color: _direction(delta)))),
                      )))),
          step(false),
          step(true),
          if (instrument.domestic && box.maxWidth >= 310)
            SizedBox(
                width: 26,
                height: 28,
                child: IconButton(
                  tooltip: tr(sidebar ? '收起分钟明细' : '展开分钟明细'),
                  onPressed: () => setState(() => _side = !_side),
                  padding: EdgeInsets.zero,
                  icon: Icon(sidebar ? Icons.last_page : Icons.first_page,
                      size: 17),
                )),
        ]),
        Expanded(
            child:
                Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
              child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => focus(d.localPosition),
                  onDoubleTap: () => setState(() => _active = null),
                  onHorizontalDragUpdate: (d) => focus(d.localPosition),
                  onLongPressMoveUpdate: (d) => focus(d.localPosition),
                  child: CustomPaint(
                      painter: _Plot(
                          instrument,
                          points,
                          point,
                          length,
                          session,
                          _active != null,
                          tr,
                          DefaultTextStyle.of(context)
                              .style
                              .fontFamilyFallback)))),
          if (sidebar)
            SizedBox(
                width: sideWidth,
                child: _MinuteTable(
                    tr: tr,
                    instrument: instrument,
                    points: points,
                    quote: widget.snapshot!,
                    active: _active,
                    onSelect: (i) => setState(() => _active = i))),
        ])),
      ]);
    });
  }
}

class _Plot extends CustomPainter {
  _Plot(this.instrument, this.points, this.focus, this.length, this.session,
      this.active, this.tr, this.fonts);
  final ExampleLanguage tr;
  final List<String>? fonts;
  final bool active;
  static const inset = 4.0;
  final Instrument instrument;
  final List<MinutePrice> points;
  final MinutePrice focus;
  final int length;
  final FuturesSession? session;

  Map<int, String> _labels() {
    if (session case final hours?) {
      final result = {0: clock(hours.segments.first.$1)};
      var slot = 0;
      for (final (a, b) in hours.segments) {
        if (b - a >= 240) result[slot + 180] = '00:00';
        slot += b - a;
        if (instrument.exchange == 'SHFE' && slot < length) slot++;
        result[slot] = clock(b);
      }
      return result;
    }
    final start = instrument.forex
        ? instrument.forexStart
        : points.first.time.hour * 60 + points.first.time.minute;
    // Six equal grid segments. Interior ticks intentionally have no time label.
    final labels = {
      0: clock(start),
      for (int i = 1; i < 6; i++) (i * length / 6).round(): ''
    };
    if (points.length > 1 || instrument.forex) {
      labels[length] = clock(start + length);
    }
    return labels;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, bottom = size.height - 22;
    final volume = instrument.domestic;
    final height = volume ? bottom * .7 : bottom;
    final maxVol =
        volume ? points.map((e) => e.volume ?? 0).reduce(math.max) : 0;
    final prices = points
        .map((e) => e.price)
        .followedBy(points.map((e) => e.average).whereType<double>());
    final lo = prices.reduce(math.min), hi = prices.reduce(math.max);
    final tick = math.pow(10, -instrument.digits).toDouble();
    final reference = points.first.previousClose ?? points.first.price;
    final spread = math.max(tick, math.max(hi - reference, reference - lo));
    final low = reference - spread, high = reference + spread;
    double y(double price) => height * (high - price) / (high - low);
    double x(int slot) => inset + (w - 2 * inset) * slot / length;
    double quoteX(int slot) => x(slot - (session?.start ?? 0));
    void label(String text, double dx, double dy, {Color? color}) {
      final p = TextPainter(
        text: TextSpan(
            text: text,
            style: TextStyle(
                color: color ?? const Color(0xff999999),
                fontSize: 11.5,
                fontFamilyFallback: fonts,
                backgroundColor: Colors.white54)),
        textDirection: TextDirection.ltr,
      )..layout();
      p.paint(
          canvas,
          Offset(
              (dx - p.width / 2).clamp(2, math.max(2, w - p.width - 2)), dy));
      p.dispose();
    }

    final paint = Paint()
      ..strokeWidth = .5
      ..color = _colors.gridColor;
    for (final sy in {
      0.0,
      height / 4,
      height / 2,
      height * .75,
      height,
      bottom
    }) {
      canvas.drawLine(Offset(inset, sy), Offset(w - inset, sy), paint);
    }
    var prevLabel = -100.0;
    for (final tick in _labels().entries) {
      final dx = x(tick.key);
      canvas.drawLine(Offset(dx, 0), Offset(dx, bottom), paint);
      if (tick.value.isEmpty) continue;
      if (tick.key != length && (dx - prevLabel < 46 || w - dx < 54)) continue;
      label(tick.value, dx, bottom + 2);
      prevLabel = dx;
    }

    void dashed(double dy, Color color) {
      final brush = Paint()
        ..strokeWidth = .5
        ..color = color;
      for (double i = inset; i < w - inset; i += 6) {
        canvas.drawLine(
            Offset(i, dy), Offset(math.min(i + 3, w - inset), dy), brush);
      }
    }

    dashed(y(reference), const Color(0xff888888));
    dashed(y(points.last.price), const Color(0xffcfaa76));
    final average = Path();
    final path = Path();
    final dotPaint = Paint()..color = Colors.black;
    for (var i = 0; i < points.length; i++) {
      final point = points[i];
      final dx = quoteX(point.slot), dy = y(point.price);
      final prev = i > 0 ? points[i - 1] : null;
      if (point.average != null) {
        final sy = y(point.average!);
        if (prev != null &&
            prev.average != null &&
            point.slot == prev.slot + 1) {
          average.lineTo(dx, sy);
        } else {
          average.moveTo(dx, sy);
        }
      }
      if (prev != null && point.slot == prev.slot + 1) {
        path.lineTo(dx, dy);
      } else {
        path.moveTo(dx, dy);
        if (i + 1 == points.length || points[i + 1].slot != point.slot + 1) {
          canvas.drawCircle(Offset(dx, dy), .8, dotPaint);
        }
      }
      if (maxVol > 0 && point.volume != null) {
        paint.color = prev == null
            ? _colors.textColor
            : _direction(point.price - prev.price);
        canvas.drawLine(
            Offset(dx, bottom),
            Offset(
                dx, bottom - (bottom - height - 14) * point.volume! / maxVol),
            paint);
      }
    }
    canvas.drawPath(
        average,
        Paint()
          ..strokeWidth = 1
          ..color = const Color(0xffffa125)
          ..style = PaintingStyle.stroke);
    canvas.drawPath(
        path,
        paint
          ..color = Colors.black
          ..strokeWidth = 1
          ..style = PaintingStyle.stroke);
    const up = Color(0xffdf3333), down = Color(0xff009900);
    final percent = '${(100 * spread / reference).toStringAsFixed(2)}%';
    label(instrument.format(high), 6, 1, color: up);
    label(instrument.format(low), 6, height - 15, color: down);
    label(percent, w - 6, 1, color: up);
    label('-$percent', w - 6, height - 15, color: down);
    label(
        '${tr(points.first.previousClose == null ? '首' : '昨收')} ${instrument.format(reference)}',
        6,
        height / 2 - 14);
    label('0.00%', w - 6, height / 2 - 14);
    if (active) {
      final fx = quoteX(focus.slot), fy = y(focus.price);
      paint
        ..color = _colors.crosshairColor
        ..strokeWidth = .5;
      canvas.drawLine(Offset(fx, 0), Offset(fx, bottom), paint);
      canvas.drawLine(Offset(inset, fy), Offset(w - inset, fy), paint);
      canvas.drawCircle(
          Offset(fx, fy),
          2.5,
          paint
            ..color = Colors.blue
            ..style = PaintingStyle.fill);
    }
    if (volume) {
      label('${tr('量(手)')} $maxVol', 0, height);
      if (focus.average != null) {
        label('${tr('均价')} ${instrument.format(focus.average)}', w - 4, height,
            color: const Color(0xffff9a00));
      }
    }
  }

  @override
  bool shouldRepaint(_Plot old) =>
      old.tr != tr ||
      old.fonts != fonts ||
      old.points != points ||
      old.focus != focus ||
      old.active != active ||
      old.instrument != instrument;
}

/// A table of sampled minute prices and volume. Neither tick executions nor
/// position opening/closing flags are present in this public response.
class _MinuteTable extends StatelessWidget {
  const _MinuteTable(
      {required this.tr,
      required this.instrument,
      required this.points,
      required this.quote,
      required this.active,
      required this.onSelect});
  final Instrument instrument;
  final List<MinutePrice> points;
  final ExampleLanguage tr;
  final Future<FuturesQuote> quote;
  final int? active;
  final ValueChanged<int> onSelect;

  Widget _row(String time, String price, String volume, {Color? color}) {
    Widget cell(String text, int flex, Color? tint, Alignment alignment) =>
        Expanded(
            flex: flex,
            child: Align(
                alignment: alignment,
                child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(text,
                        style: TextStyle(
                            fontSize: 11.5,
                            color: tint ?? _colors.textColor)))));
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: Row(children: [
          cell(time, 33, null, Alignment.centerLeft),
          cell(price, 42, color, Alignment.center),
          cell(volume, 25, color, Alignment.centerRight),
        ]));
  }

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
        decoration: BoxDecoration(
            border: Border.all(width: .5, color: _colors.gridColor)),
        child: Column(children: [
          FutureBuilder<FuturesQuote>(
              future: quote,
              builder: (_, state) {
                final snap = state.data;
                if (snap == null) return const SizedBox.shrink();
                return Column(children: [
                  _note('${tr('快照')} ${stamp(snap.time, 19).substring(11)}'),
                  for (final bid in [false, true])
                    Builder(builder: (_) {
                      final entry = snap.depth(bid, 1);
                      return SizedBox(
                          height: 19,
                          child: _row(
                              tr(bid ? '买{0}' : '卖{0}', [1]),
                              instrument.format(entry?.$1),
                              entry?.$2.toString() ?? '--',
                              color: entry == null
                                  ? null
                                  : _direction(
                                      entry.$1 - snap.previousSettlement)));
                    }),
                ]);
              }),
          Container(
              color: const Color(0xfff4f4f4),
              height: 23,
              child: _row(tr('分钟'), tr('价格'), tr('量/手'))),
          Expanded(
              child: ListView.builder(
                  primary: false,
                  padding: EdgeInsets.zero,
                  itemCount: points.length,
                  itemExtent: 21,
                  itemBuilder: (_, row) {
                    final i = points.length - 1 - row;
                    final point = points[i];
                    final color = _direction(point.price -
                        (points.first.previousClose ?? points.first.price));
                    return InkWell(
                        onTap: () => onSelect(i),
                        child: ColoredBox(
                            color: active == i
                                ? const Color(0xffedf4ff)
                                : Colors.transparent,
                            child: _row(
                                stamp(point.time, 16).substring(11),
                                instrument.format(point.price),
                                '${point.volume}',
                                color: color)));
                  })),
        ]));
  }
}
