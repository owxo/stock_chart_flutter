import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_chart_flutter/src/models/candle_data.dart';
import 'package:stock_chart_flutter/src/stock_candlestick_chart.dart';
import 'package:stock_chart_flutter/src/stock_chart_theme.dart';

void main() {
  final chart = find.byType(CandlestickChartWithPanes);
  final panes = find.descendant(of: chart, matching: find.byType(CustomPaint));

  Rect volumeBar(WidgetTester tester) {
    final pane = tester.renderObject<RenderCustomPaint>(panes.last);
    late Rect bar;
    expect(
      (Canvas canvas) => pane.painter!.paint(canvas, pane.size),
      paints
        ..something((method, args) {
          if (method != #drawRect) return false;
          final rect = args.first as Rect;
          if (rect.height != pane.size.height || rect.width > 28) return false;
          bar = rect;
          return true;
        }),
    );
    return bar;
  }

  testWidgets('Rotating back never restores an offscreen candle selection',
      (tester) async {
    const landscape = Size(844, 390);
    const portrait = Size(390, 844);
    await tester.binding.setSurfaceSize(landscape);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final candles = List.generate(
      120,
      (i) => CandleData(
        time: DateTime(2026, 1, i + 1),
        open: 10,
        high: 12,
        low: 9,
        close: 11,
      ),
    );
    await tester.pumpWidget(MaterialApp(
      home: CandlestickChartWithPanes(
        data: candles,
        theme: const StockChartTheme(),
        firstIndicator: List.filled(candles.length, 1),
        secondIndicator: List.filled(candles.length, 2),
      ),
    ));

    void expectFocus(bool focused) {
      final price = tester.renderObject<RenderCustomPaint>(panes.first);
      expect((Canvas canvas) => price.painter!.paint(canvas, price.size),
          paintsExactlyCountTimes(#drawRRect, focused ? 2 : 0));
    }

    await tester.tapAt(const Offset(110, 170));
    await tester.pump();
    expectFocus(true);
    await tester.binding.setSurfaceSize(portrait);
    await tester.pumpAndSettle();
    expectFocus(false);
    await tester.binding.setSurfaceSize(landscape);
    await tester.pumpAndSettle();
    expectFocus(false);

    // The latest candle remains visible when anchored to the right edge.
    await tester.tapAt(const Offset(795, 170));
    await tester.pump();
    await tester.binding.setSurfaceSize(portrait);
    await tester.pumpAndSettle();
    expectFocus(true);
  });

  testWidgets('Price, indicators and volume share the viewport and focus',
      (tester) async {
    const theme = StockChartTheme();
    final candles = List.generate(
      70,
      (index) => CandleData(
        time: DateTime(2026, 1, index + 1),
        open: 10,
        high: 12,
        low: 9,
        close: 11.037,
        volume: index == 10 || index == 69 ? 100 : 10,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 360,
            height: 480,
            child: CandlestickChartWithPanes(
              data: candles,
              theme: theme,
              priceDecimals: 3,
              firstIndicator: List.generate(candles.length, (i) => 3.0 + i),
              secondIndicator: List.generate(candles.length, (i) => 6.0 + i),
            ),
          ),
        ),
      ),
    );

    expect(panes, findsNWidgets(3));
    final origin = tester.getTopLeft(chart);
    Rect tallestVolumeBar() => volumeBar(tester);

    Future<void> scroll(double dx, double dy, Offset location) async {
      await tester.sendEventToBinding(
        PointerScrollEvent(position: location, scrollDelta: Offset(dx, dy)),
      );
      await tester.pump();
    }

    // The last candle is visible on first paint. Scroll back to the start.
    expect(tallestVolumeBar().center.dx, 311);
    final price = tester.renderObject<RenderCustomPaint>(panes.first);
    void paintPrice(Canvas canvas) => price.painter!.paint(canvas, price.size);
    await tester.tapAt(origin + const Offset(311, 120));
    await tester.pump();
    final axisStart = price.size.width - 42;
    expect(
      paintPrice,
      paints
        ..something((method, args) {
          if (method != #drawRRect) return false;
          final badge = args.first as RRect;
          return badge.left >= axisStart && badge.right <= price.size.width;
        }),
    );
    await scroll(900, 0, origin + const Offset(131, 445));
    // Only the two axis labels remain after moving the selected bar offscreen.
    expect(paintPrice, paintsExactlyCountTimes(#drawParagraph, 2));
    expect(tallestVolumeBar().center.dx, 131);
    await scroll(-43, 0, origin + const Offset(131, 445));
    expect(tallestVolumeBar().center.dx, 88);

    final anchor = origin + const Offset(88, 210);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await scroll(0, -40, anchor);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(tallestVolumeBar().center.dx, closeTo(88, 0.001));
    expect(tallestVolumeBar().width, closeTo(11, 0.001));

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: anchor);
    await mouse.moveTo(anchor);
    await tester.pump();
    final padding = tester.widget<CandlestickChartWithPanes>(chart).padding;
    for (var i = 0; i < 3; i++) {
      final pane = tester.renderObject<RenderCustomPaint>(panes.at(i));
      final top = i == 0 ? padding.top : 0.0;
      final bottom =
          i == 0 ? pane.size.height - padding.bottom : pane.size.height;
      expect(
        (Canvas canvas) => pane.painter!.paint(canvas, pane.size),
        paints
          ..something((method, args) {
            if (method != #drawLine) return false;
            final from = args[0] as Offset;
            final to = args[1] as Offset;
            return (from.dx - 88).abs() < 0.001 &&
                (to.dx - 88).abs() < 0.001 &&
                from.dy == top &&
                to.dy == bottom;
          }),
      );
    }

    await mouse.down(anchor);
    await mouse.moveBy(const Offset(-24, 0));
    await mouse.moveBy(const Offset(-24, 0));
    await mouse.up();
    await mouse.removePointer();
    await tester.pump();
    expect(tallestVolumeBar().center.dx, lessThan(88));

    final pinchCenter = origin + Offset(tallestVolumeBar().center.dx, 210);
    final leftFinger = await tester.startGesture(
      pinchCenter - const Offset(14, 0),
    );
    final rightFinger = await tester.startGesture(
      pinchCenter + const Offset(14, 0),
    );
    await leftFinger.moveBy(const Offset(-14, 0));
    await rightFinger.moveBy(const Offset(14, 0));
    await leftFinger.moveBy(const Offset(-8, 0));
    await rightFinger.moveBy(const Offset(8, 0));
    await leftFinger.up();
    await rightFinger.up();
    await tester.pump();
    expect(tallestVolumeBar().width, greaterThan(11));
  });
}
