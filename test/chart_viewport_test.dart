import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';

Widget _frame(Widget chart) => MaterialApp(
      home: Center(
        child: SizedBox(width: 360, height: 320, child: chart),
      ),
    );

Future<void> _scroll(WidgetTester tester, Finder chart, double dx) async {
  await tester.sendEventToBinding(PointerScrollEvent(
    position: tester.getCenter(chart),
    scrollDelta: Offset(dx, 0),
  ));
  await tester.pump();
}

void main() {
  final points = List.generate(
    200,
    (i) =>
        LinePoint(time: DateTime(2026, 1, 1, 9, 30 + i), value: i.toDouble()),
  );
  final line = find.byType(StockLineChart);
  final candles = [
    for (final point in points)
      CandleData(time: point.time, open: 1, high: 2, low: 1, close: 2),
  ];

  for (final isLine in [true, false]) {
    final name = isLine ? 'Line' : 'Candlestick';
    testWidgets('$name clears only out-of-view selections on resize',
        (tester) async {
      const wide = Size(844, 390);
      const narrow = Size(390, 844);
      await tester.binding.setSurfaceSize(wide);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final changes = <Object?>[];
      await tester.pumpWidget(MaterialApp(
        home: isLine
            ? StockLineChart(data: points, onSelected: changes.add)
            : StockCandlestickChart(data: candles, onSelected: changes.add),
      ));

      Future<void> resize(Size size) async {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpAndSettle();
      }

      await tester.tapAt(const Offset(630, 100));
      await tester.pump();
      // Keep a selection touching the right edge until its center is clipped.
      await resize(const Size(682, 390));
      expect(changes, [isNotNull]);
      await resize(const Size(680, 390));
      expect(changes, [isNotNull, null]);
      await resize(narrow);
      await resize(wide);
      expect(changes, [isNotNull, null]);

      await tester.tapAt(const Offset(120, 100));
      await tester.pump();
      await resize(narrow);
      await resize(wide);
      expect(changes, [isNotNull, null, isNotNull]);
    });
  }

  testWidgets(
      'Line chart selects the painted point and reaches the final sample',
      (tester) async {
    final selections = <LinePoint?>[];
    Widget build(List<LinePoint> data) =>
        _frame(StockLineChart(data: data, onSelected: selections.add));
    await tester.pumpWidget(build(points));
    final origin = tester.getTopLeft(line);
    await tester.tapAt(origin + const Offset(72, 120));
    await tester.pump();
    expect(selections, [points[10]]);
    await _scroll(tester, line, -5000);
    expect(selections.last, isNull);
    await tester.tapAt(origin + const Offset(308, 120));
    await tester.pump();
    expect(selections.last, points.last);

    final pane = tester.renderObject<RenderCustomPaint>(
      find.descendant(of: line, matching: find.byType(CustomPaint)),
    );
    expect(
      (Canvas canvas) => pane.painter!.paint(canvas, pane.size),
      paints
        ..clipRect(rect: const Rect.fromLTRB(12, 16, 308, 296))
        ..something((method, args) =>
            method == #drawPath &&
            (args.first as Path).getBounds().right == 308)
        ..restore()
        ..line(p1: const Offset(308, 16), p2: const Offset(308, 296)),
    );
    await tester.pumpWidget(build(const []));
    expect(selections, [points[10], null, points.last, null]);
  });

  testWidgets('Mouse drag moves line data by the pointer distance once',
      (tester) async {
    final selections = <LinePoint?>[];
    await tester.pumpWidget(
        _frame(StockLineChart(data: points, onSelected: selections.add)));
    final start = tester.getCenter(line);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: start);
    await mouse.down(start);
    for (var i = 0; i < 10; i++) {
      await mouse.moveBy(const Offset(-10, 0));
      await tester.pump();
    }
    await mouse.up();
    await mouse.removePointer();
    await tester.pump();
    await tester.tapAt(start - const Offset(100, 0));
    expect(selections.last, points[28]);
  });

  for (final steps in [5, 60]) {
    testWidgets('Line pinch keeps its anchor and scale over $steps steps',
        (tester) async {
      final selections = <LinePoint?>[];
      await tester.pumpWidget(
          _frame(StockLineChart(data: points, onSelected: selections.add)));
      final center = tester.getCenter(line);
      final left = await tester.startGesture(center - const Offset(100, 0));
      final right = await tester.startGesture(center + const Offset(100, 0));
      for (var i = 0; i < steps; i++) {
        await left.moveBy(Offset(-30 / steps, 0));
        await right.moveBy(Offset(30 / steps, 0));
        await tester.pump();
      }
      await left.up();
      await right.up();
      await tester.pump();
      await tester.tapAt(center);
      expect(selections.last, points[28]);
      await tester.tapAt(center + const Offset(78, 0));
      expect(selections.last, points[38]);
    });
  }

  testWidgets('Candle pan and data clearing reset the selection exactly once',
      (tester) async {
    final selections = <CandleData?>[];
    Widget build(List<CandleData> data) =>
        _frame(StockCandlestickChart(data: data, onSelected: selections.add));
    await tester.pumpWidget(build(candles));
    final chart = find.byType(StockCandlestickChart);
    final first = tester.getTopLeft(chart) + const Offset(17, 80);
    await tester.tapAt(first);
    await tester.pump();
    expect(selections, [candles.first]);
    await _scroll(tester, chart, -600);
    expect(selections.last, isNull);
    await tester.tapAt(first);
    await tester.pump();
    expect(selections.last, candles[50]);
    await tester.pumpWidget(build(const []));
    await tester.pumpWidget(build(const []));
    expect(selections, [candles.first, null, candles[50], null]);
  });
}
