// Opt in with flutter test --platform chrome test/live/tencent_viewport_web.dart.
import 'dart:ui' show ClipOp, Paragraph;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_chart_flutter/src/stock_candlestick_chart.dart';
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';
import 'package:stock_chart_flutter/src/tencent_stock_chart_page.dart';

class _Plot implements Canvas {
  Rect? clip;
  final bars = <Rect>[];
  final opacity = <double>[];
  final badges = <Rect>[];
  final paths = <Path>[];
  double? firstTextBottom;
  double _top = 0;
  double _scaleY = 1;

  // The selected OHLC is the first price paragraph, drawn with one
  // translation and one scale. Measure in the same coordinates as the clip.
  @override
  void translate(double dx, double dy) => _top = dy;

  @override
  void scale(double sx, [double? sy]) => _scaleY = sy ?? sx;

  @override
  void drawParagraph(Paragraph paragraph, Offset offset) {
    firstTextBottom ??= _top + (offset.dy + paragraph.height) * _scaleY;
  }

  @override
  void clipRect(Rect rect,
      {ClipOp clipOp = ClipOp.intersect, bool doAntiAlias = true}) {
    clip = rect;
  }

  @override
  void drawRect(Rect rect, Paint paint) {
    if (clip != null) {
      bars.add(rect);
      opacity.add(paint.color.a);
    }
  }

  @override
  void drawRRect(RRect rect, Paint paint) => badges.add(rect.outerRect);

  @override
  void drawPath(Path path, Paint paint) => paths.add(path);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;

  void checkLines() {
    final bounds = clip!;
    for (final path in paths) {
      for (final metric in path.computeMetrics()) {
        for (var d = 0.0; d < metric.length; d += 3) {
          final p = metric.getTangentForOffset(d)!.position;
          if (p.dx < bounds.left || p.dx > bounds.right) continue;
          expect(
              p.dy, inInclusiveRange(bounds.top - 0.01, bounds.bottom + 0.01));
        }
      }
    }
  }
}

void main() {
  testWidgets('Live ukBCE tiny volumes and selected OHLC fit in landscape',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(568, 320));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final chart = find.byKey(const ValueKey(('month', 'ukBCE')));
    final panes =
        find.descendant(of: chart, matching: find.byType(CustomPaint));
    _Plot plot(int index) {
      final render = tester.renderObject<RenderCustomPaint>(panes.at(index));
      final probe = _Plot();
      render.painter!.paint(probe, render.size);
      return probe;
    }

    try {
      await tester.pumpWidget(const MaterialApp(
          home:
              TencentStockChartPage(symbol: 'ukBCE', autoRefreshSeconds: 60)));
      await tester.tap(find.text('月K'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      CandlestickChartWithPanes widget() =>
          tester.widget<CandlestickChartWithPanes>(chart);
      for (var i = 0; i < 100 && widget().data.isEmpty; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump();
      }
      final candles = widget();
      final volume = plot(2);
      final area = volume.clip!;
      final step = candles.initialCandleWidth + candles.candleGap;
      final count = ((area.width - candles.candleGap) / step).ceil();
      final values = candles.data.reversed
          .take(count)
          .map((c) => c.volume)
          .whereType<double>()
          .where((v) => v > 0)
          .toList()
          .reversed
          .toList();
      expect(volume.bars, hasLength(values.length));
      final peak = values.reduce((a, b) => a > b ? a : b);
      final tiny = values.lastIndexWhere((v) => v / peak * area.height < 1);
      expect(tiny, isNonNegative);
      for (final (i, rect) in volume.bars.indexed) {
        final h = values[i] / peak * area.height;
        expect(rect.height, closeTo(h < 1 ? 1 : h, 0.001));
        expect(rect.bottom, closeTo(area.bottom, 0.001));
        expect(
            volume.opacity[i], closeTo(h < 1 ? 0.35 + 0.65 * h : 1, 1 / 255));
      }

      final before = plot(0);
      final position =
          tester.getTopLeft(panes.at(2)) + volume.bars[tiny].center;
      await tester.tapAt(position);
      await tester.pump();
      expect(find.text('成交量  ${values[tiny].toStringAsFixed(0)} 股'),
          findsOneWidget);
      final percent = values[tiny] / peak * 100;
      final share = percent < 0.0001 ? '<0.0001' : percent.toStringAsFixed(4);
      expect(find.textContaining('占可见峰值 $share%'), findsOneWidget);
      final selected = plot(0);
      expect(selected.clip, before.clip);
      expect(selected.firstTextBottom, lessThan(selected.clip!.top));
      selected.checkLines();

      // Choosing a full-height bar should remove the extra subpixel readout.
      final tallest = volume.bars[values.indexOf(peak)];
      await tester.tapAt(tester.getTopLeft(panes.at(2)) + tallest.center);
      await tester.pump();
      expect(find.textContaining('占可见峰值'), findsNothing);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 8));
    }
  });

  testWidgets('Live ukSYN folds only the MA squeezing post-gap monthly bars',
      (tester) async {
    const portrait = Size(390, 844);
    await tester.binding.setSurfaceSize(portrait);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final chart = find.byKey(const ValueKey(('month', 'ukSYN')));
    final price = find.descendant(
        of: chart,
        matching: find.byWidgetPredicate((widget) =>
            widget is CustomPaint &&
            widget.painter.runtimeType.toString() == '_CandlestickPainter'));
    _Plot plot() {
      final render = tester.renderObject<RenderCustomPaint>(price);
      final probe = _Plot();
      render.painter!.paint(probe, render.size);
      probe.checkLines();
      return probe;
    }

    Future<void> tab(String name) async {
      await tester.tap(find.text(name));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
    }

    try {
      await tester.pumpWidget(const MaterialApp(
        home: TencentStockChartPage(symbol: 'ukSYN', autoRefreshSeconds: 60),
      ));
      await tab('月K');
      CandlestickChartWithPanes widget() =>
          tester.widget<CandlestickChartWithPanes>(chart);
      for (var i = 0; i < 100 && widget().data.isEmpty; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump();
      }
      final candles = widget();
      expect(candles.zeroIsMissing, isTrue);
      // Hold the left edge in the same part of the actual history as new
      // months arrive. MA30 still includes pre-gap closes here, MA20 does not.
      final gap = candles.data
          .indexWhere((bar) => bar.time.year == 2022 && bar.time.month == 7);
      expect(gap, greaterThan(0));
      final step = candles.initialCandleWidth + candles.candleGap;
      final scroll =
          (candles.data.length - gap - 25) * step - plot().clip!.width;
      expect(scroll, greaterThanOrEqualTo(0));
      await tester.sendEventToBinding(PointerScrollEvent(
          position: tester.getCenter(chart), scrollDelta: Offset(scroll, 0)));
      await tester.pump();

      final fitted = plot();
      expect(fitted.paths, hasLength(3));
      expect(find.text('MA20'), findsOneWidget);
      expect(find.text('MA30'), findsNothing);
      final span = fitted.bars.reduce((a, b) => a.expandToInclude(b));
      expect(span.height, greaterThan(fitted.clip!.height * 0.5));
      await tester.tap(find.text('显示 MA30'));
      await tester.pump();
      final full = plot();
      expect(full.paths, hasLength(4));
      expect(
          full.bars.map((bar) => bar.left), fitted.bars.map((bar) => bar.left));
      expect(full.bars.reduce((a, b) => a.expandToInclude(b)).height,
          lessThan(full.clip!.height * 0.1));

      await tab('日K');
      await tab('月K');
      expect(find.text('收起 MA30'), findsOneWidget);
      await tester.tap(find.text('收起 MA30'));
      await tester.pump();
      expect(plot().bars, fitted.bars);
      await tester.binding.setSurfaceSize(const Size(844, 390));
      await tester.pump();
      expect(plot().paths, hasLength(4));
      expect(find.text('显示 MA30'), findsNothing);
      await tester.binding.setSurfaceSize(portrait);
      await tester.pump();
      expect(plot().paths, hasLength(3));
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 8));
    }
  });

  testWidgets('Live HK five-day volume focus fits a short landscape panel',
      (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final volume = find.byWidgetPredicate((w) =>
        w is CustomPaint &&
        w.painter.runtimeType.toString() == '_IntradayVolumePainter');
    try {
      // The example toolbar occupies 64 px of a 568 × 320 viewport.
      await tester.binding.setSurfaceSize(const Size(568, 256));
      await tester.pumpWidget(const MaterialApp(
        home: TencentStockChartPage(symbol: 'hk80388', autoRefreshSeconds: 60),
      ));
      await tester.tap(find.text('五日'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      for (var i = 0; i < 100; i++) {
        if (volume.evaluate().isNotEmpty &&
            (tester.widget<CustomPaint>(volume).painter as dynamic)
                .points
                .isNotEmpty) {
          break;
        }
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump();
      }
      final touch = await tester
          .startGesture(tester.getTopLeft(volume) + const Offset(38, 4));
      await tester.pump(const Duration(milliseconds: 300));
      final render = tester.renderObject<RenderCustomPaint>(volume);
      final probe = _Plot();
      render.painter!.paint(probe, render.size);
      expect(probe.badges, hasLength(1));
      expect(probe.badges.single.top, greaterThanOrEqualTo(0));
      expect(probe.badges.single.bottom, lessThanOrEqualTo(render.size.height));
      await touch.up();
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 8));
    }
  });

  for (final symbol in ['usTXN', 'hkHSI', 'hk01398']) {
    testWidgets('Live $symbol draws only positive minute increments',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final volume = find.byWidgetPredicate((w) =>
          w is CustomPaint &&
          w.painter.runtimeType.toString() == '_IntradayVolumePainter');

      Future<(List<TencentMinutePoint>, double?)> inspect(String tab) async {
        await tester.tap(find.text(tab));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        for (var i = 0; i < 100 && volume.evaluate().isEmpty; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 100)));
          await tester.pump();
        }
        final render = tester.renderObject<RenderCustomPaint>(volume);
        final dynamic painter = render.painter!;
        final points = (painter.points as List).cast<TencentMinutePoint>();
        final total = painter.closingTotal as double?;
        final increments = points
            .take(total == null ? points.length : points.length - 1)
            .map((p) => p.volume)
            .whereType<double>()
            .where((v) => v > 0)
            .toList();
        final probe = _Plot();
        render.painter!.paint(probe, render.size);
        expect(probe.bars, hasLength(increments.length));
        if (increments.isNotEmpty) {
          final peak = increments.reduce((a, b) => a > b ? a : b);
          for (final (i, bar) in probe.bars.indexed) {
            final h = increments[i] / peak * probe.clip!.height;
            expect(bar.height, closeTo(h < 1 ? 1 : h, 0.001));
          }
        }
        return (points, total);
      }

      try {
        await tester.pumpWidget(MaterialApp(
          home: TencentStockChartPage(symbol: symbol, autoRefreshSeconds: 60),
        ));
        await inspect('分时');
        final (five, fiveTotal) = await inspect('五日');
        final (minute, total) = await inspect('分时');
        if (symbol.startsWith('hk') &&
            five.length > 1 &&
            minute.length > 1 &&
            DateUtils.isSameDay(five.last.time, minute.last.time) &&
            five.last.time.hour == 16 &&
            five.last.time.minute == 0 &&
            minute.last.time.isAfter(five.last.time) &&
            five.last.value == minute.last.value &&
            five.last.cumulativeVolume == minute.last.cumulativeVolume &&
            five[five.length - 2].time == minute[minute.length - 2].time &&
            five[five.length - 2].cumulativeVolume ==
                minute[minute.length - 2].cumulativeVolume &&
            (five.last.volume ?? 0) > 0) {
          expect(total, five.last.volume);
          expect(fiveTotal, total);
          expect(find.textContaining('收盘汇总'), findsOneWidget);
        } else {
          expect(total, isNull);
          expect(fiveTotal, isNull);
        }
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 8));
      }
    });
  }

  for (final (symbol, period, tab) in [
    ('usAMC', 'week', '周K'),
    ('sh601919', 'month', '月K'),
  ]) {
    testWidgets('Live $symbol $period scales to visible bars and line segments',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final chart = find.byKey(ValueKey((period, symbol)));
      final panes =
          find.descendant(of: chart, matching: find.byType(CustomPaint));
      _Plot plot(int pane) {
        final render = tester.renderObject<RenderCustomPaint>(panes.at(pane));
        final probe = _Plot();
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
          home: TencentStockChartPage(symbol: symbol, autoRefreshSeconds: 60),
        ));
        await tester.tap(find.text(tab));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        // A raw weekly chart can show candles before the daily history
        // needed for the MACD paths has arrived.
        for (var i = 0; i < 180; i++) {
          final current = tester.widget<CandlestickChartWithPanes>(chart);
          if (current.data.isNotEmpty && current.indicatorStatus == null) break;
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 100)));
          await tester.pump();
        }
        final widget = tester.widget<CandlestickChartWithPanes>(chart);
        expect(widget.indicatorStatus, isNull);
        final data = widget.data;
        expect(data.length, greaterThan(45));
        if (symbol == 'usAMC') {
          // Find a volume peak in the actual response, even as history rolls.
          final step = widget.initialCandleWidth + widget.candleGap;
          final count = (plot(2).clip!.width / step).ceil();
          var peak = 0;
          for (; peak + count < data.length; peak++) {
            final volume = data[peak].volume ?? 0;
            final nextBars = data.skip(peak + 1).take(count);
            if (nextBars.every((next) => (next.volume ?? 0) < volume)) break;
          }
          expect(peak + count, lessThan(data.length));
          await wheel(10000);
          await wheel(-(peak * step + widget.initialCandleWidth - 1));
          // A one-pixel slice is still visible and must set the scale.
          final partial = plot(2);
          expect(
              partial.bars.first.right, closeTo(partial.clip!.left + 1, 0.01));
          expect(partial.bars.first.top, closeTo(0, 0.01));
          for (var i = 0; i <= widget.candleGap; i++) {
            await wheel(-1);
            final volume = plot(2);
            expect(volume.bars.any((r) => r.top.abs() < 0.01), isTrue);
            for (final pane in [plot(0), volume]) {
              expect(pane.bars.first.right, greaterThan(pane.clip!.left));
              expect(pane.bars.last.left, lessThan(pane.clip!.right));
            }
            plot(1).checkLines();
          }
        } else {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          for (var i = 0; i < 12; i++) {
            await wheel(0, -40);
          }
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await wheel(10000);
          final step = widget.maxCandleWidth + widget.candleGap;
          final count = (plot(0).clip!.width / step).ceil();
          // Positive candles can have a negative MA30 after adjustment.
          var start = 29;
          for (; start + count <= data.length; start++) {
            final window = data.skip(start).take(count);
            final recent = data.skip(start - 29).take(30);
            if (window.every((c) => c.low > 0) &&
                recent.fold(0.0, (total, c) => total + c.close) < 0) {
              break;
            }
          }
          expect(start + count, lessThanOrEqualTo(data.length));
          await wheel(-start * step);
          final price = plot(0);
          expect(price.paths, hasLength(4));
          price.checkLines();
          plot(1).checkLines();
        }
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 8));
      }
    });
  }
}
