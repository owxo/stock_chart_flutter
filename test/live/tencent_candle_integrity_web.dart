// Opt in with flutter test --platform chrome test/live/tencent_candle_integrity_web.dart.
import 'dart:ui' show ClipOp;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_chart_flutter/src/stock_candlestick_chart.dart';
import 'package:stock_chart_flutter/src/tencent_stock_chart_page.dart';

// Inspect the actual painter using the bars loaded by the running widget.
class _Plot implements Canvas {
  _Plot(this.crosshair);

  final Color crosshair;
  final cursors = <double>[];
  final singlePrices = <Offset>[];
  final badges = <Rect>[];
  final bodies = <Rect>[];
  final paths = <Path>[];
  Rect? clip;

  @override
  void clipRect(Rect rect,
      {ClipOp clipOp = ClipOp.intersect, bool doAntiAlias = true}) {
    clip = rect;
  }

  @override
  void drawLine(Offset from, Offset to, Paint paint) {
    if (paint.color == crosshair && from.dx == to.dx) cursors.add(from.dx);
    if (clip != null && from.dy == to.dy && paint.strokeWidth == 2) {
      singlePrices.add((from + to) / 2);
    }
  }

  @override
  void drawRRect(RRect rect, Paint paint) => badges.add(rect.outerRect);

  @override
  void drawRect(Rect rect, Paint paint) {
    if (clip != null) bodies.add(rect);
  }

  @override
  void drawPath(Path path, Paint paint) => paths.add(path);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  for (final (symbol, period, tab) in const [
    ('ukPREM', 'day', '日K'),
    ('ukPREM', 'week', '周K'),
    ('ukSYME', 'week', '周K'),
    ('ukBLOE', 'month', '月K'),
  ]) {
    testWidgets('Live $symbol $period preserves imperfect bars and selection',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final chart = find.byKey(ValueKey((period, symbol)));
      final panes =
          find.descendant(of: chart, matching: find.byType(CustomPaint));
      CandlestickChartWithPanes widget() =>
          tester.widget<CandlestickChartWithPanes>(chart);
      _Plot plot(int pane) {
        final render = tester.renderObject<RenderCustomPaint>(panes.at(pane));
        final probe = _Plot(widget().theme.crosshairColor);
        render.painter!.paint(probe, render.size);
        return probe;
      }

      Future<void> wheel(double dx, [double dy = 0]) async {
        await tester.sendEventToBinding(PointerScrollEvent(
            position: tester.getCenter(chart), scrollDelta: Offset(dx, dy)));
        await tester.pump();
      }

      try {
        await tester.pumpWidget(MaterialApp(
            home:
                TencentStockChartPage(symbol: symbol, autoRefreshSeconds: 60)));
        await tester.tap(find.text(tab));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        for (var i = 0; i < 100 && widget().data.isEmpty; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 100)));
          await tester.pump();
        }
        final view = widget();
        final bars = view.data;
        expect(bars, isNotEmpty);
        expect(view.zeroIsMissing, isTrue);
        final int index;
        var width = view.initialCandleWidth;
        if (symbol == 'ukPREM') {
          // The live window advances. Check every gap and every restart.
          index =
              bars.indexWhere((bar) => bar.close == 0 && (bar.volume ?? 0) > 0);
          expect(index, isNonNegative,
              reason: 'Choose a listing with rounded zero closes');
          for (var i = 0; i < bars.length; i++) {
            for (final line in [view.firstIndicator, view.secondIndicator]) {
              if (bars[i].close == 0) {
                expect(line[i], isNull, reason: '${bars[i].time}');
              } else if (i > 0 && bars[i - 1].close == 0) {
                expect(line[i], 0.0, reason: '${bars[i].time}');
              } else {
                expect(line[i]!.isFinite, isTrue);
              }
            }
          }
        } else {
          index = symbol == 'ukSYME'
              ? bars.lastIndexWhere((bar) =>
                  bar.high > 0 &&
                  bar.open == 0 &&
                  bar.low == 0 &&
                  bar.close == 0)
              : bars.lastIndexWhere((bar) => bar.open > bar.high);
          expect(index, isNonNegative, reason: 'No matching live record');
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          for (var i = 0; i < 12; i++) {
            await wheel(0, -80);
          }
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          width = view.maxCandleWidth;
        }

        // Move to the real record, even when it has rolled off the first screen.
        final step = width + view.candleGap;
        final bounds = plot(2).clip!;
        final offset = (index * step - bounds.width / 2)
            .clamp(0.0, bars.length * step - bounds.width);
        await wheel(bars.length * step);
        await wheel(-offset);
        final x = bounds.left + index * step + width / 2 - offset;
        await tester.tapAt(tester.getTopLeft(chart) + Offset(x, 100));
        await tester.pump();
        final price = plot(0);
        for (final pane in [price, plot(1), plot(2)]) {
          expect(pane.cursors.single, closeTo(x, 0.01));
        }
        final amount = bars[index].volume!.toStringAsFixed(0);
        expect(find.text('成交量  $amount 股'), findsOneWidget);
        if (symbol == 'ukSYME') {
          final mark =
              price.singlePrices.singleWhere((p) => (p.dx - x).abs() < 0.01);
          expect(price.clip!.contains(mark), isTrue);
          expect(price.badges, hasLength(1),
              reason: 'Date only, no closing price');
          expect(price.bodies.where((r) => r.contains(mark)), isEmpty);
        } else if (symbol == 'ukPREM') {
          // The date remains under the cursor. No price badge or MA
          // segment should be painted at the unavailable close.
          expect(view.closeNotes![index], '收盘价不可用');
          expect(price.bodies.where((r) => (r.center.dx - x).abs() < 0.01),
              isEmpty);
          expect(price.badges.single.top, closeTo(price.clip!.bottom, 0.01));
          for (final path in price.paths) {
            for (final part in path.computeMetrics()) {
              if (part.length == 0) continue;
              final first = part.getTangentForOffset(0)!.position.dx;
              final last = part.getTangentForOffset(part.length)!.position.dx;
              expect(x, isNot(inInclusiveRange(first, last)));
            }
          }
        } else {
          expect(find.textContaining('高低价异常'), findsOneWidget);
          expect(view.closeNotes![index], '高低价异常');
          expect(price.badges, hasLength(2));
          final body =
              price.bodies.singleWhere((r) => (r.center.dx - x).abs() < 0.01);
          expect(body.top, greaterThanOrEqualTo(price.clip!.top));
          expect(body.bottom, lessThanOrEqualTo(price.clip!.bottom));
        }
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 8));
      }
    });
  }
}
