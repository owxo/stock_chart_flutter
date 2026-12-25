import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_chart_flutter/src/models/candle_data.dart';
import 'package:stock_chart_flutter/src/stock_candlestick_chart.dart';
import 'package:stock_chart_flutter/src/stock_chart_theme.dart';

class _PriceCanvas implements Canvas {
  final labels = <Rect>[];
  final lengths = <int>[];
  final horizontal = <double>[];
  final badges = <Rect>[];
  final badgeColors = <int>[];
  final ticks = <Offset>[];
  final dashes = <Offset>[];
  final dashWidths = <double>[];
  final bodies = <Rect>[];
  final hollows = <Rect>[];
  Offset _origin = Offset.zero;
  double _scaleX = 1;
  double _scaleY = 1;

  @override
  void drawRect(Rect rect, Paint paint) {
    if (rect.width == 5) bodies.add(rect);
    if (rect.width == 3) hollows.add(rect);
  }

  @override
  void drawLine(Offset a, Offset b, Paint paint) {
    if (a.dy == b.dy && b.dx - a.dx > 270) horizontal.add(a.dy);
    if (a.dx == b.dx && [3.0, 5.0].contains(b.dy - a.dy)) ticks.add(a);
    if (a.dy == b.dy && b.dx - a.dx == 3) {
      dashes.add(a);
      dashWidths.add(paint.strokeWidth);
    }
  }

  @override
  void translate(double dx, double dy) => _origin = Offset(dx, dy);

  @override
  void scale(double x, [double? y]) {
    _scaleX = x;
    _scaleY = y ?? x;
  }

  @override
  void drawRRect(RRect rect, Paint paint) {
    badges.add(rect.outerRect);
    badgeColors.add(paint.color.toARGB32());
  }

  @override
  void drawParagraph(ui.Paragraph paragraph, Offset offset) {
    lengths.add(paragraph.getLineBoundary(const TextPosition(offset: 0)).end);
    labels.add(_origin &
        Size(paragraph.longestLine * _scaleX, paragraph.height * _scaleY));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  final history = List.generate(
    96,
    (i) => CandleData(
      time: DateTime(2026, 1, i + 1),
      open: i.isEven ? 11 : 12,
      high: i == 80 ? 14 : 12,
      low: i == 49 ? 8 : 10,
      close: i == 95 ? 12 : 11.5,
      volume: 500,
    ),
  );

  Future<Finder> render(WidgetTester tester, double width,
      {String? period, double height = 505}) async {
    await tester.pumpWidget(MaterialApp(
      home: Center(
          child: SizedBox(
        width: width,
        height: height,
        child: CandlestickChartWithPanes(
          embedded: true,
          periodLabel: period,
          data: period == null
              ? history
              : List.generate(
                  history.length,
                  (i) => CandleData(
                        time: period == '月线'
                            ? DateTime(2019, 1 + i, 1)
                            : DateTime(2025, 1, 3 + 7 * i),
                        open: 11,
                        high: 13,
                        low: 9,
                        close: 12,
                      )),
          theme: const StockChartTheme(),
          firstIndicator: const [],
          secondIndicator: const [],
        ),
      )),
    ));
    return find
        .descendant(
            of: find.byType(CandlestickChartWithPanes),
            matching: find.byType(CustomPaint))
        .first;
  }

  _PriceCanvas draw(WidgetTester tester, Finder price) {
    final pane = tester.renderObject<RenderCustomPaint>(price);
    final canvas = _PriceCanvas();
    pane.painter!.paint(canvas, pane.size);
    for (final (i, rect) in canvas.labels.indexed) {
      expect(rect.intersect((Offset.zero & pane.size).inflate(0.01)), rect);
      expect(canvas.labels.skip(i + 1).any(rect.overlaps), isFalse);
    }
    return canvas;
  }

  testWidgets(
      'Embedded prices cover the chart, with dates, extremes and latest close',
      (tester) async {
    final price = await render(tester, 390);
    final plotBottom = tester.getSize(price).height - 28;
    final canvas = draw(tester, price);
    final prices = canvas.labels.where((r) => r.top < plotBottom);
    expect(canvas.bodies, hasLength(63));
    expect(canvas.bodies.first.center.dx, 6.5);
    expect(canvas.bodies.last.center.dx, 378.5);
    expect(canvas.hollows, [
      for (var i = 1; i < 63; i += 2) canvas.bodies[i].deflate(1),
    ]);
    expect(prices.where((r) => r.left == 6), hasLength(5));
    expect(prices.where((r) => r.left > 6), hasLength(2));
    expect(canvas.ticks.where((tick) => tick.dy == plotBottom), hasLength(63));
    expect(canvas.labels.where((r) => r.top >= plotBottom), hasLength(5));
    expect(canvas.dashes.first.dx, 3.5);
    expect(canvas.dashes[1].dx - canvas.dashes.first.dx, 6);
    expect(canvas.dashWidths, everyElement(0.5));
    expect(canvas.dashes.last.dx, greaterThan(380));
    expect(canvas.dashes.map((p) => p.dy).toSet(), hasLength(1));

    // The last historical candle must not acquire a latest-price guide.
    await tester.drag(price, const Offset(130, 0));
    await tester.pump();
    expect(draw(tester, price).dashes, isEmpty);
  });

  testWidgets('Week and month axes remain compact across years',
      (tester) async {
    for (final period in ['周线', '月线']) {
      final price = await render(tester, 390, period: period);
      final chart = draw(tester, price);
      final bottom = tester.getSize(price).height - 28;
      final dates = chart.labels.indexed
          .where((entry) => entry.$2.top >= bottom)
          .toList()
        ..sort((a, b) => a.$2.left.compareTo(b.$2.left));
      expect(dates.map((entry) => chart.lengths[entry.$1]),
          period == '月线' ? [7, 7, 7, 7, 7] : [10, 5, 5, 5, 5]);
    }
  });

  testWidgets('Monthly opening high leaves room for the top price tick',
      (tester) async {
    final price = await render(tester, 390, period: '月线', height: 524);
    final chart = draw(tester, price);
    final bottom = tester.getSize(price).height - 28;
    expect(chart.bodies, hasLength(63));
    expect(chart.labels.where((box) => box.left == 6 && box.top < bottom),
        hasLength(5));
    expect(
        chart.labels.where((box) => box.top < 22 && box.left > 6), isNotEmpty);
  });

  testWidgets(
      'Zoom anchors the latest candle and controls move through history',
      (tester) async {
    final price = await render(tester, 390);
    Future<_PriceCanvas> tap(IconData tool) async {
      await tester.tap(find.byIcon(tool));
      await tester.pump();
      return draw(tester, price);
    }

    final zoom = await tap(Icons.add);
    expect(zoom.ticks, hasLength(47));
    expect(zoom.ticks.last.dx - zoom.ticks[zoom.ticks.length - 2].dx, 8);
    expect(zoom.dashes, isNotEmpty);
    expect((await tap(Icons.remove)).bodies, hasLength(63));
    expect((await tap(Icons.chevron_left)).dashes, isEmpty);
    expect((await tap(Icons.chevron_right)).dashes, isNotEmpty);
    expect((await tap(Icons.keyboard_double_arrow_left)).dashes, isEmpty);
    expect((await tap(Icons.keyboard_double_arrow_right)).dashes, isNotEmpty);
    await render(tester, 320);
    expect(find.byIcon(Icons.add), findsNothing);
    await render(tester, 720, height: 260);
    expect(find.byIcon(Icons.add), findsNothing);
  });

  testWidgets('Finger prices track vertical motion on one candle',
      (tester) async {
    final price = await render(tester, 390);
    final finger = await tester
        .startGesture(tester.getTopLeft(price) + const Offset(95, 65));
    await tester.pump(const Duration(milliseconds: 650));
    expect(draw(tester, price).horizontal.last, closeTo(65, 0.01));
    await finger.moveBy(const Offset(0, 47));
    await tester.pump();
    expect(draw(tester, price).horizontal.last, closeTo(112, 0.01));
    await finger.up();
    await tester.pump(const Duration(milliseconds: 1900));
    expect(draw(tester, price).horizontal.last, closeTo(112, 0.01));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byIcon(Icons.add), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final width in [320.0, 390.0]) {
    testWidgets('Focused price, date and OHLC stay separate at width $width',
        (tester) async {
      final price = await render(tester, width);
      final bounds = tester.getRect(price);
      for (final x in [6.5, width / 2, width - 11.5]) {
        await tester.tapAt(Offset(bounds.left + x, bounds.center.dy));
        await tester.pump();
        final focused = draw(tester, price);
        expect(tester.getRect(price), bounds);
        expect(focused.badges, hasLength(3));
        expect(focused.labels.where((r) => r.top >= bounds.height - 28),
            hasLength(1));
        expect(focused.badgeColors.where((c) => c == 0xFF4691ED), hasLength(2));
        expect(focused.dashes, isNotEmpty);
      }
    });
  }
}
