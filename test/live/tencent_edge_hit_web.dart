// Opt in with flutter test --platform chrome test/live/tencent_edge_hit_web.dart.
import 'dart:ui' show Paragraph;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_chart_flutter/src/stock_candlestick_chart.dart';
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';
import 'package:stock_chart_flutter/src/tencent_stock_chart_page.dart';

class _FocusProbe implements Canvas {
  _FocusProbe(this.color);

  final Color color;
  final verticalLines = <double>[];
  final badgeLengths = <int>[];
  int? readoutLength;

  @override
  void drawLine(Offset from, Offset to, Paint paint) {
    if (paint.color == color && from.dx == to.dx) verticalLines.add(from.dx);
  }

  @override
  void drawParagraph(Paragraph paragraph, Offset offset) {
    // The date and price badges are painted centered around a translated
    // origin. Check their character counts without relying on a fixed font.
    final end = Offset(paragraph.maxIntrinsicWidth + 1, paragraph.height / 2);
    final length = paragraph.getPositionForOffset(end).offset;
    if (offset.dx < 0) {
      badgeLengths.add(length);
    } else {
      // With a selection the first normal paragraph is the OHLC readout.
      readoutLength ??= length;
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  for (final size in [const Size(390, 844), const Size(1280, 800)]) {
    testWidgets('Live clipped bars keep their own date and volume at $size',
        (tester) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final mobile = size.width < 500;
      final symbol = mobile ? 'sh601088' : 'sh600028';
      final chart = find.byKey(ValueKey(('day', symbol)));
      try {
        await _open(tester, symbol, '日K', chart);
        final widget = tester.widget<CandlestickChartWithPanes>(chart);
        final area = tester.getRect(chart);
        final right = area.width - widget.padding.right;
        final panes =
            find.descendant(of: chart, matching: find.byType(CustomPaint));

        Future<void> wheel(double dx, [double dy = 0]) async {
          await tester.sendEventToBinding(PointerScrollEvent(
              position: area.center, scrollDelta: Offset(dx, dy)));
          await tester.pump();
        }

        _FocusProbe paint(int i) {
          final pane = tester.renderObject<RenderCustomPaint>(panes.at(i));
          final probe = _FocusProbe(widget.theme.crosshairColor);
          pane.painter!.paint(probe, pane.size);
          return probe;
        }

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        if (!mobile) await mouse.addPointer(location: area.topLeft);
        Future<void> point(double x) async {
          final position = area.bottomLeft + Offset(x, -15);
          if (mobile) {
            await tester.tapAt(position);
          } else {
            await mouse.moveTo(position);
          }
          await tester.pump();
        }

        void expectBar(int fromEnd, double left, double right) {
          final bar = widget.data[widget.data.length - fromEnd];
          final amount = bar.volume!.toStringAsFixed(0);
          expect(find.text('成交量  $amount 手'), findsOneWidget);
          final price = paint(0);
          expect(price.badgeLengths, hasLength(2));
          final x = price.verticalLines.single;
          expect(x, inInclusiveRange(left, right));
          expect(paint(1).verticalLines.single, closeTo(x, 0.01));
          expect(paint(2).verticalLines.single, closeTo(x, 0.01));
        }

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        for (var n = 0; n < 12; n++) {
          await wheel(0, -80);
        }
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await wheel(-10000);
        if (mobile) {
          // The leftmost visible bar spans x = 6..16, with center x = 2.
          await point(10);
          expectBar(12, 6, 16);
        }
        await wheel(18);
        final latest = widget.data.last.volume!.toStringAsFixed(0);
        expect(find.text('成交量  $latest 手'), findsOneWidget);
        await point(right - 6);
        expectBar(1, right - 12, right);
        await wheel(11);
        await point(right - 0.5);
        expectBar(1, right - 1, right);
        await point(right + 2);
        expect(paint(0).badgeLengths, isEmpty);
        await wheel(1);
        // The last bar has fully left the plot. The quantity now refers to
        // the previous trading date, even before another pointer event.
        final previous = widget.data[widget.data.length - 2];
        expect(
            find.textContaining(
                previous.time.toIso8601String().split('T').first),
            findsOneWidget);
        if (!mobile) await mouse.removePointer();
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 8));
      }
    });
  }

  testWidgets(
      'Live monthly close retains its own precision and left blank area',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final chart = find.byKey(const ValueKey(('month', 'usFFAI')));
    try {
      await _open(tester, 'usFFAI', '月K', chart);
      final widget = tester.widget<CandlestickChartWithPanes>(chart);
      final pane = tester.renderObject<RenderCustomPaint>(
          find.descendant(of: chart, matching: find.byType(CustomPaint)).first);
      Future<_FocusProbe> select(double x) async {
        await tester.tapAt(tester.getTopLeft(chart) + Offset(x, 90));
        await tester.pump();
        final probe = _FocusProbe(widget.theme.crosshairColor);
        pane.painter!.paint(probe, pane.size);
        return probe;
      }

      final index = widget.data.lastIndexWhere(
          (c) => c is TencentCandle && c.closeDecimals == 2,
          widget.data.length - 2);
      expect(index, isNonNegative);
      final bar = widget.data[index] as TencentCandle;
      final step = widget.initialCandleWidth + widget.candleGap;
      final x = pane.size.width -
          widget.padding.right -
          (widget.data.length - index) * step +
          widget.initialCandleWidth / 2;
      final price = await select(x);
      expect(price.badgeLengths,
          [10, bar.close.toStringAsFixed(bar.closeDecimals).length]);
      final note = widget.closeNotes?[index];
      final text = 'O:${bar.open.toStringAsFixed(bar.priceDecimals)} '
          'H:${bar.high.toStringAsFixed(bar.priceDecimals)} '
          'L:${bar.low.toStringAsFixed(bar.priceDecimals)} '
          'C:${bar.close.toStringAsFixed(bar.closeDecimals)}'
          '${note == null ? '' : ' · $note'}';
      expect(price.readoutLength, text.length);
      final blank = await select(20);
      expect(blank.verticalLines, isEmpty);
      expect(blank.badgeLengths, isEmpty);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 8));
    }
  });
}

Future<void> _open(
    WidgetTester tester, String symbol, String tab, Finder chart) async {
  await tester.pumpWidget(MaterialApp(
    home: TencentStockChartPage(symbol: symbol, autoRefreshSeconds: 60),
  ));
  await tester.tap(find.text(tab));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  for (var i = 0; i < 100; i++) {
    if (tester.widget<CandlestickChartWithPanes>(chart).data.isNotEmpty) return;
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
  }
  fail('No real $tab response for $symbol');
}
