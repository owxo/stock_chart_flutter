// Opt in with flutter test --platform chrome test/live/tencent_averages_web.dart.
import 'dart:ui' show ClipOp;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_chart_flutter/src/stock_candlestick_chart.dart';
import 'package:stock_chart_flutter/src/tencent_stock_chart_page.dart';

class _AverageProbe implements Canvas {
  late Rect plot;
  final colors = <Color>{};

  @override
  void clipRect(Rect rect,
      {ClipOp clipOp = ClipOp.intersect, bool doAntiAlias = true}) {
    plot = rect;
  }

  @override
  void drawPath(Path path, Paint paint) {
    // The painter extends by one sample on either side for smooth panning.
    // Only points inside the horizontal clip should set the price limits.
    for (final metric in path.computeMetrics()) {
      for (var distance = 0.0; distance < metric.length; distance += 3) {
        final point = metric.getTangentForOffset(distance)!.position;
        if (point.dx < plot.left || point.dx > plot.right) continue;
        colors.add(paint.color);
        expect(point.dy, inInclusiveRange(plot.top, plot.bottom));
      }
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  testWidgets('Live HK averages fit the zoomed price pane and match the legend',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const symbol = 'hk00941';
    try {
      await tester.pumpWidget(const MaterialApp(
        home: TencentStockChartPage(symbol: symbol, autoRefreshSeconds: 60),
      ));
      await tester.tap(find.text('日K'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final chart = find.byKey(const ValueKey(('day', symbol)));
      for (var i = 0; i < 100; i++) {
        if (tester.widget<CandlestickChartWithPanes>(chart).data.isNotEmpty) {
          break;
        }
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump();
      }
      final candles = tester.widget<CandlestickChartWithPanes>(chart);
      expect(candles.data.length, greaterThan(45));
      final anchor = tester.getCenter(chart);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      for (var i = 0; i < 12; i++) {
        await tester.sendEventToBinding(PointerScrollEvent(
            position: anchor, scrollDelta: const Offset(0, -40)));
        await tester.pump();
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendEventToBinding(PointerScrollEvent(
          position: anchor, scrollDelta: const Offset(-1000, 0)));
      await tester.pump();
      final price =
          find.descendant(of: chart, matching: find.byType(CustomPaint)).first;
      for (final period in [5, 10, 20, 30]) {
        final label =
            find.descendant(of: chart, matching: find.text('MA$period'));
        expect(tester.getRect(label).bottom,
            lessThanOrEqualTo(tester.getRect(price).top));
      }
      final pane = tester.renderObject<RenderCustomPaint>(price);
      final probe = _AverageProbe();
      pane.painter!.paint(probe, pane.size);
      expect(probe.colors, hasLength(4));
      expect(probe.colors, unorderedEquals(candles.theme.maColors));
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 8));
    }
  });
}
