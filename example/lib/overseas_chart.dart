import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';
// The example uses the same internal embedded pane as TencentStockChartPage.
// ignore: implementation_imports
import 'package:stock_chart_flutter/src/stock_candlestick_chart.dart'
    show CandlestickChartWithPanes;

import 'example_language.dart';
import 'overseas_data.dart';

const _theme = StockChartTheme(
  backgroundColor: Colors.white,
  gridColor: Color(0xffe8e8e8),
  textColor: Color(0xff666666),
  bullColor: Color(0xffc70100),
  bearColor: Color(0xff016701),
  crosshairColor: Color(0xff666666),
  lineColor: Colors.black,
  maColors: [
    Color(0xff505050),
    Color(0xff9901fd),
    Color(0xfffcb00a),
    Color(0xff08089b)
  ],
);

enum _Period {
  minute('分时', OverseasFeed.minute),
  five('五日', OverseasFeed.fiveDays),
  day('日K', OverseasFeed.daily),
  week('周K', OverseasFeed.daily),
  month('月K', OverseasFeed.daily);

  const _Period(this.label, this.feed);
  final String label;
  final OverseasFeed feed;
}

class OverseasChart extends StatefulWidget {
  const OverseasChart(
      {super.key,
      required this.symbol,
      this.showQuoteHeader = false,
      this.language = ExampleLanguage.zh});
  final ExampleLanguage language;
  final bool showQuoteHeader;
  final String symbol;

  @override
  State<OverseasChart> createState() => _OverseasChartState();
}

class _OverseasChartState extends State<OverseasChart> {
  ExampleLanguage get tr => widget.language;
  final _requests = <OverseasFeed, Future<OverseasSeries>>{};
  _Period _period = _Period.minute;
  OverseasSession _session = OverseasSession.post;

  @override
  void didUpdateWidget(OverseasChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.symbol != widget.symbol) {
      _requests.clear();
      _period = _Period.minute;
      _session = OverseasSession.post;
    }
  }

  void _refresh() => setState(() => _requests.clear());

  Widget _tab(String title, bool selected, VoidCallback callback,
          {bool small = false}) =>
      Expanded(
          child: Semantics(
              selected: selected,
              button: true,
              child: InkWell(
                onTap: callback,
                child: Stack(alignment: Alignment.center, children: [
                  Center(
                      child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: small && selected
                              ? BoxDecoration(
                                  color: const Color(0xffffeeee),
                                  borderRadius: BorderRadius.circular(3))
                              : null,
                          child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(tr(title),
                                  style: TextStyle(
                                      fontSize: small ? 13 : 15,
                                      color: selected
                                          ? _theme.bullColor
                                          : Colors.black87))))),
                  if (selected && !small)
                    Positioned(
                        bottom: 0,
                        child: Container(
                            height: 2.5, width: 16, color: _theme.bullColor))
                ]),
              )));

  @override
  Widget build(BuildContext context) {
    final feed = _period.feed;
    final bundle = DefaultAssetBundle.of(context);
    final request = _requests.putIfAbsent(
        feed, () => fetchOverseas(widget.symbol, feed, snapshots: bundle));
    final extended =
        hasExtendedHours(widget.symbol) && feed == OverseasFeed.minute;
    return Material(
        color: Colors.white,
        child: LayoutBuilder(builder: (context, size) {
          final height =
              (size.maxWidth * (feed == OverseasFeed.daily ? 1.45 : 1.2))
                  .clamp(420.0, 620.0);
          return SizedBox(
              height: height +
                  (extended ? 34 : 0) +
                  (widget.showQuoteHeader
                      ? StockQuoteHeader.heightWithSeparator
                      : 0),
              child: FutureBuilder<OverseasSeries>(
                key: ObjectKey(request),
                future: request,
                builder: (_, snapshot) => _content(snapshot, extended),
              ));
        }));
  }

  Widget _content(AsyncSnapshot<OverseasSeries> snapshot, bool extended) {
    final series = snapshot.data;
    final session = extended ? _session : OverseasSession.regular;
    final points = series?.points
            .where(
                (p) => session == OverseasSession.all || p.session == session)
            .toList() ??
        const <OverseasPoint>[];
    final bars = series == null
        ? const <CandleData>[]
        : switch (_period) {
            _Period.month => series.aggregate(monthly: true),
            _Period.week => series.aggregate(monthly: false),
            _ => series.bars,
          };
    final last = bars.lastOrNull?.time ?? points.lastOrNull?.time;
    return Column(children: [
      if (widget.showQuoteHeader) ...[
        _header(last == null ? null : series?.quoteFor(last),
            series?.capturedAt != null),
        StockQuoteHeader.separator,
      ],
      SizedBox(
          height: 37,
          child: Row(children: [
            for (final item in _Period.values)
              _tab(item.label, item == _period,
                  () => setState(() => _period = item)),
            SizedBox(
                width: 38,
                child: IconButton(
                    tooltip: tr('刷新行情'),
                    icon: const Icon(Icons.refresh, size: 19),
                    onPressed: _refresh))
          ])),
      Divider(height: 1, thickness: 0.5, color: _theme.gridColor),
      if (extended)
        SizedBox(
            height: 34,
            child: Row(children: [
              for (final item in OverseasSession.values)
                _tab(item.label, item == _session,
                    () => setState(() => _session = item),
                    small: true)
            ])),
      Expanded(
          child: snapshot.hasError
              ? _empty(tr('行情加载失败'))
              : series == null
                  ? const Center(child: CircularProgressIndicator.adaptive())
                  : last == null
                      ? _empty(extended
                          ? tr('暂无{0}数据', [tr(session.label)])
                          : tr('暂无行情数据'))
                      : _result(series, session, points, bars, extended))
    ]);
  }

  String _quantity(double? volume) {
    if (volume == null) return '--';
    final text = tr.chart.compactThousands(volume) ??
        (volume >= 1e8
            ? '${(volume / 1e8).toStringAsFixed(2)}${tr('亿')}'
            : volume >= 1e4
                ? '${(volume / 1e4).toStringAsFixed(2)}${tr('万')}'
                : volume.toStringAsFixed(0));
    return '$text${tr.chart.unitSuffix('股')}';
  }

  Widget _header(OverseasQuote? quote, bool historical) {
    final digits = switch (widget.symbol) {
      '005930.KS' => 0,
      'AAPL' || 'TSLA' => 3,
      _ => 2
    };
    // Some chart values are float32. Round to display precision before
    // comparing the price and previous close to avoid negative zero.
    double? rounded(double? value) =>
        value == null ? null : double.parse(value.toStringAsFixed(digits));
    final previous = rounded(quote?.previous);
    final price = rounded(quote?.price);
    final high = rounded(quote?.high);
    final low = rounded(quote?.low);
    String value(double? n) => n?.toStringAsFixed(digits) ?? '--';
    double? delta(double? n) =>
        previous == null || n == null ? null : n - previous;
    String percent(double? n) => previous == null || previous <= 0 || n == null
        ? '--'
        : '${(100 * n / previous).toStringAsFixed(2)}%';
    final change = delta(price);
    final open = rounded(quote?.open);
    final index = widget.symbol == '^N225';
    return Semantics(
      label: quote == null
          ? tr('暂无报价')
          : '${tr(historical ? "历史快照" : "可能延迟")} ${_date(quote.date)} ${tr("常规时段")}',
      child: StockQuoteHeader(
        price: value(price),
        change: value(change),
        percent: percent(change),
        direction: change,
        fields: [
          (label: tr('高'), value: value(high), direction: delta(high)),
          (label: tr('低'), value: value(low), direction: delta(low)),
          (
            label: tr(!index && quote?.firstBarOpen == true ? '首开' : '开'),
            value: value(open),
            direction: delta(open)
          ),
          if (!index)
            (label: tr('昨收'), value: value(previous), direction: null),
          (label: tr('量'), value: _quantity(quote?.volume), direction: null),
          if (!index)
            (
              label: tr('振幅'),
              value: percent(high == null || low == null ? null : high - low),
              direction: null
            ),
        ],
      ),
    );
  }

  Widget _result(OverseasSeries series, OverseasSession session,
      List<OverseasPoint> points, List<CandleData> bars, bool extended) {
    final date =
        bars.isEmpty ? _stamp(points.last.time) : _date(bars.last.time);
    final captured = series.capturedAt;
    final headerNote =
        widget.showQuoteHeader && extended && session != OverseasSession.regular
            ? ' · ${tr("顶栏为常规时段")}'
            : '';
    final note =
        series.missingDays.isEmpty ? headerNote : ' · ${tr("已跳过缺失或异常周期")}';
    final decimals = widget.symbol == '005930.KS' ? 0 : 2;
    return Column(children: [
      if (captured != null)
        Material(
            color: const Color(0xfffff2d7),
            child: InkWell(
                onTap: _refresh,
                child: SizedBox(
                    height: 36,
                    child: Row(children: [
                      const SizedBox(width: 10),
                      const Icon(Icons.cloud_off_outlined,
                          size: 16, color: Color(0xff8a4700)),
                      const SizedBox(width: 6),
                      Expanded(
                          child: FittedBox(
                              alignment: Alignment.centerLeft,
                              fit: BoxFit.scaleDown,
                              child: Text(
                                  '${tr("历史快照")}  ${date.substring(0, 10)}',
                                  style: const TextStyle(
                                      fontSize: 13,
                                      color: Color(0xff783d00),
                                      fontWeight: FontWeight.w600)))),
                      Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Text(tr('重试联网'),
                              style: const TextStyle(
                                  fontSize: 13,
                                  color: Color(0xff8a4700),
                                  fontWeight: FontWeight.w600)))
                    ])))),
      Expanded(
          child: bars.isNotEmpty
              ? _candles(bars, decimals)
              : _MinuteChart(
                  key: ValueKey((_period, session)),
                  tr: tr,
                  points: points,
                  series: series,
                  session: session,
                  decimals: extended && session != OverseasSession.regular
                      ? 4
                      : decimals,
                  five: _period == _Period.five)),
      SizedBox(
          height: 26,
          child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                  'Yahoo Finance · ${tr(captured == null ? "可能延迟" : "历史回放")} · ${tr(series.exchange)} $date ${series.currency == '点' ? tr('点') : series.currency}$note',
                  style: TextStyle(fontSize: 11, color: _theme.textColor))))
    ]);
  }

  Widget _empty(String title) => Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(title),
        Text('Yahoo Finance · ${tr("可能延迟")}',
            style: const TextStyle(color: Colors.grey, fontSize: 12)),
        TextButton(onPressed: _refresh, child: Text(tr('重试')))
      ]));

  Widget _candles(List<CandleData> bars, int decimals) {
    var fast = bars.first.close, slow = fast, signal = 0.0;
    final dif = <double>[], dea = <double>[];
    for (final bar in bars) {
      fast += (bar.close - fast) * 2 / 13;
      slow += (bar.close - slow) * 2 / 27;
      dif.add(fast - slow);
      signal += (dif.last - signal) * .2;
      dea.add(signal);
    }
    return CandlestickChartWithPanes(
        key: ValueKey(_period),
        locale: tr.locale,
        embedded: true,
        data: bars,
        theme: _theme,
        priceDecimals: decimals,
        volumeUnit: '股',
        showVolume:
            widget.symbol != '^N225' && bars.any((b) => (b.volume ?? 0) > 0),
        periodLabel: _period.label.replaceAll('K', '线'),
        priceBasis: _period == _Period.day ? null : tr('日线合并'),
        firstIndicator: dif,
        secondIndicator: dea,
        indicatorLabel: 'MACD 12/26/9 · DIF / DEA');
  }
}

String _date(DateTime t) => t.toIso8601String().substring(0, 10);
String _time(DateTime t) => t.toIso8601String().substring(11, 16);
String _stamp(DateTime t) => '${_date(t)} ${_time(t)}';

class _MinuteChart extends StatefulWidget {
  const _MinuteChart(
      {super.key,
      required this.tr,
      required this.points,
      required this.series,
      required this.session,
      required this.decimals,
      required this.five});
  final ExampleLanguage tr;
  final List<OverseasPoint> points;
  final OverseasSeries series;
  final OverseasSession session;
  final int decimals;
  final bool five;

  @override
  State<_MinuteChart> createState() => _MinuteChartState();
}

class _MinuteChartState extends State<_MinuteChart> {
  int? focus;
  Timer? timer;
  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final points = widget.points;
    final axis = _Axis(widget);
    final current = points[focus ?? points.length - 1];
    final base = widget.session == OverseasSession.post
        ? widget.series.regularClose
        : widget.series.reference;
    final color = base == null || current.price == base
        ? Colors.black
        : current.price > base
            ? _theme.bullColor
            : _theme.bearColor;
    final change = base == null
        ? ''
        : '  ${current.price >= base ? '+' : ''}${((current.price / base - 1) * 100).toStringAsFixed(2)}%';
    return Column(children: [
      SizedBox(
          height: 26,
          child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(children: [
                Text('${_stamp(current.time)}   ',
                    style: TextStyle(fontSize: 12, color: _theme.textColor)),
                Text('${current.price.toStringAsFixed(widget.decimals)}$change',
                    style: TextStyle(fontSize: 14, color: color)),
                if ((current.volume ?? 0) > 0)
                  Text(
                      '  ${current.volume!.toStringAsFixed(0)}${widget.tr.chart.unitSuffix("股")}',
                      style: TextStyle(fontSize: 11, color: _theme.textColor))
              ]))),
      Expanded(child: LayoutBuilder(builder: (context, size) {
        void select(Offset pos) {
          final f = pos.dx / size.maxWidth;
          var best = 0;
          for (var i = 1; i < points.length; i++) {
            if ((axis.fractions[i] - f).abs() <
                (axis.fractions[best] - f).abs()) {
              best = i;
            }
          }
          setState(() => focus = best);
          timer?.cancel();
          timer = Timer(
              const Duration(seconds: 3), () => setState(() => focus = null));
        }

        return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => select(d.localPosition),
            onHorizontalDragUpdate: (d) => select(d.localPosition),
            onLongPressStart: (d) => select(d.localPosition),
            onLongPressMoveUpdate: (d) => select(d.localPosition),
            child: CustomPaint(
                size: size.biggest,
                painter: _MinutePainter(widget, axis, base, focus,
                    DefaultTextStyle.of(context).style.fontFamilyFallback)));
      }))
    ]);
  }
}

// Keep gaps in the exchange clock. Missing minutes are never interpolated.
class _Axis {
  final fractions = <double>[];
  final labels = <String>[];
  final windows = <({double start, double end, OverseasSession session})>[];
  _Axis(_MinuteChart chart) {
    final days = <String, List<OverseasPoint>>{};
    for (final p in chart.points) {
      days.putIfAbsent(_date(p.time), () => []).add(p);
    }
    var index = 0;
    for (final day in days.entries) {
      var start = day.value.first.time, end = day.value.last.time;
      for (final entry in chart.series.hours.entries) {
        if (chart.session != OverseasSession.all &&
            entry.key != chart.session) {
          continue;
        }
        for (final window in entry.value) {
          if (_date(window.start) != day.key) continue;
          if (window.start.isBefore(start)) start = window.start;
          if (window.end.isAfter(end)) end = window.end;
        }
      }
      final span = end.difference(start).inSeconds;
      if (chart.session == OverseasSession.all && span > 0) {
        double position(DateTime t) =>
            (index + (t.difference(start).inSeconds / span).clamp(0.0, 1.0)) /
            days.length;
        for (final session in [OverseasSession.pre, OverseasSession.post]) {
          for (final w
              in chart.series.hours[session] ?? const <TradingHours>[]) {
            if (_date(w.start) != day.key) continue;
            windows.add((
              start: position(w.start),
              end: position(w.end),
              session: session
            ));
          }
        }
      }
      for (final point in day.value) {
        final f =
            span == 0 ? 0.5 : point.time.difference(start).inSeconds / span;
        fractions.add((index + f) / days.length);
      }
      if (chart.five || days.length > 1) {
        labels.add(day.key.substring(5));
      } else {
        labels.addAll([
          _time(start),
          _time(start.add(Duration(seconds: span ~/ 2))),
          _time(end)
        ]);
      }
      index++;
    }
  }
}

class _MinutePainter extends CustomPainter {
  const _MinutePainter(
      this.chart, this.axis, this.base, this.focus, this.fonts);
  final List<String>? fonts;
  final _MinuteChart chart;
  final _Axis axis;
  final double? base;
  final int? focus;

  @override
  void paint(Canvas canvas, Size size) {
    final tr = chart.tr;
    final points = chart.points;
    final width = size.width;
    final maxVol = points.map((p) => p.volume ?? 0.0).reduce(math.max);
    final h = (size.height - 20) * (maxVol > 0 ? 0.76 : 1);
    final low = points.map((p) => p.price).reduce(math.min),
        high = points.map((p) => p.price).reduce(math.max);
    final mid = base ?? (high + low) / 2;
    final half = math.max(math.max(high - mid, mid - low) * 1.05, mid * .0001);
    double x(int i) => axis.fractions[i] * width;
    double y(double p) => (1 - (p - mid) / half) * h / 2;
    final grid = Paint()
      ..color = _theme.gridColor
      ..strokeWidth = .5;
    void label(String text, double dx, double dy, Color color,
        {double align = 0, double? maxWidth}) {
      final t = TextPainter(
          textDirection: TextDirection.ltr,
          text: TextSpan(
              text: text,
              style: TextStyle(
                  color: color, fontSize: 11, fontFamilyFallback: fonts)))
        ..layout();
      if (maxWidth == null || t.width <= maxWidth) {
        t.paint(canvas, Offset(dx - t.width * align, dy));
      }
      t.dispose();
    }

    // On early-close days the regular session ends before 16:00. Only tint
    // windows that the provider reported for this symbol and trading date.
    for (final w in axis.windows) {
      final left = w.start * width;
      final right = w.end * width;
      final pre = w.session == OverseasSession.pre;
      canvas.drawRect(
          Rect.fromLTRB(left, 0, right, h),
          Paint()
            ..color = pre ? const Color(0xFFFFF8EE) : const Color(0xFFEFF9FD));
      if (right - left >= 48) {
        label(tr(w.session.label), (left + right) / 2, h - 32,
            pre ? const Color(0xff996725) : const Color(0xff527B92),
            align: .5, maxWidth: right - left);
      }
    }
    final count = chart.five ? axis.labels.length : 4;
    for (var i = 0; i <= count; i++) {
      final dx = i * width / count;
      canvas.drawLine(Offset(dx, 0), Offset(dx, h), grid);
      if (maxVol > 0) {
        canvas.drawLine(Offset(dx, h + 20), Offset(dx, size.height), grid);
      }
    }
    for (var i = 0; i <= 4; i++) {
      final dy = i * h / 4;
      if (i == 2 && base != null) {
        final dash = Paint()
          ..color = _theme.textColor
          ..strokeWidth = .5;
        for (double j = 0; j < width; j += 6) {
          canvas.drawLine(
              Offset(j, dy), Offset(math.min(width, j + 3), dy), dash);
        }
      } else {
        canvas.drawLine(Offset(0, dy), Offset(width, dy), grid);
      }
    }
    if (maxVol > 0) {
      canvas.drawLine(Offset(0, h + 20), Offset(width, h + 20), grid);
      label(tr('成交量（{0}）', [tr('股')]), 3, h + 21, _theme.textColor);
    }
    final line = Paint()
      ..color = Colors.black
      ..strokeWidth = 1;
    final bar = Paint()
      ..strokeWidth = math.max(.6, math.min(3, width / points.length * .75));
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      final prev = i == 0 ? null : points[i - 1];
      final here = Offset(x(i), y(p.price));
      if (prev != null &&
          p.time.difference(prev.time).inSeconds <= (chart.five ? 300 : 60)) {
        canvas.drawLine(Offset(x(i - 1), y(prev.price)), here, line);
      } else {
        canvas.drawCircle(here, .8, line);
      }
      if ((p.volume ?? 0) > 0) {
        bar.color = p.price >= (prev?.price ?? mid)
            ? _theme.bullColor
            : _theme.bearColor;
        final top = size.height - (size.height - h - 36) * p.volume! / maxVol;
        canvas.drawLine(Offset(x(i), size.height), Offset(x(i), top), bar);
      }
    }
    for (var i = 0; i <= 4; i++) {
      final p = mid + half * (1 - i / 2);
      final dy = (i * h / 4 - 7).clamp(0.0, h - 14);
      final color = base == null || i == 2
          ? _theme.textColor
          : i < 2
              ? _theme.bullColor
              : _theme.bearColor;
      label(p.toStringAsFixed(chart.decimals), 2, dy, color);
      if (base != null) {
        label('${((p / mid - 1) * 100).toStringAsFixed(2)}%', width - 2, dy,
            color,
            align: 1);
      }
    }
    for (var i = 0; i < axis.labels.length; i++) {
      final f = chart.five
          ? (i + .5) / axis.labels.length
          : i / (axis.labels.length - 1);
      label(axis.labels[i], f * width, h + 2, _theme.textColor,
          align: chart.five ? 0.5 : f);
    }
    if (focus case final i?) {
      final cursor = Paint()
        ..color = _theme.crosshairColor
        ..strokeWidth = .5;
      final dy = y(points[i].price);
      canvas.drawLine(Offset(x(i), 0), Offset(x(i), size.height), cursor);
      canvas.drawLine(Offset(0, dy), Offset(width, dy), cursor);
      canvas.drawCircle(Offset(x(i), dy), 3, Paint()..color = Colors.blue);
    }
  }

  @override
  bool shouldRepaint(_MinutePainter old) =>
      old.chart != chart || old.focus != focus || old.fonts != fonts;
}
