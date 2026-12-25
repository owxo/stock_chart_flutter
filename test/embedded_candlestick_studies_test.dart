import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_chart_flutter/src/models/candle_data.dart';
import 'package:stock_chart_flutter/src/stock_candlestick_chart.dart';
import 'package:stock_chart_flutter/src/stock_chart_theme.dart';

void main() {
  final plots = find.descendant(
      of: find.byType(CandlestickChartWithPanes),
      matching: find.byType(CustomPaint));
  Future<void> render(WidgetTester tester,
      {Set<int> resets = const {},
      double last = 39,
      bool volume = true}) async {
    final history = List.generate(30, (i) {
      final close = i == 29 ? last : 10.0 + i;
      return CandleData(
        time: DateTime(2026, 1, i + 1),
        open: close - .5,
        high: close + 1,
        low: close - 1,
        close: close,
        volume: 100.0 + i,
      );
    });
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: SizedBox(
          width: 390,
          height: 524,
          child: CandlestickChartWithPanes(
            data: history,
            embedded: true,
            showVolume: volume,
            resetIndices: resets,
            theme: const StockChartTheme(backgroundColor: Colors.white),
            indicatorLabel: 'MACD 12/26/9 · DIF / DEA',
            firstIndicator: List.generate(30, (i) => i.toDouble()),
            secondIndicator: List.filled(30, 1),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text, {int? row}) async {
    final item = row == null
        ? find.text(text)
        : find.widgetWithText(TextButton, text).at(row);
    await tester.tap(item);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  void checkPaths(WidgetTester tester, int pane, int count) {
    final plot = tester.renderObject<RenderCustomPaint>(plots.at(pane));
    expect((Canvas canvas) => plot.painter!.paint(canvas, plot.size),
        paintsExactlyCountTimes(#drawPath, count));
  }

  testWidgets(
      'Main study selection closes its sheet and updates plotted lines and prices',
      (tester) async {
    await render(tester);
    await tap(tester, '均线');
    expect(find.text('K线主图快捷设置'), findsOneWidget);
    await tap(tester, 'BOLL');
    expect(find.text('K线主图快捷设置'), findsNothing);
    expect(find.text('MA5:37.00'), findsNothing);
    for (final reading in ['MID:29.50', 'UP:41.03', 'LOW:17.97']) {
      expect(find.text(reading), findsOneWidget);
    }
    checkPaths(tester, 0, 3);
    // A refresh to the same date invalidates the cached bands.
    await render(tester, last: 40);
    expect(find.text('MID:29.55'), findsOneWidget);
    await tap(tester, 'BOLL');
    await tap(tester, '不显示指标');
    checkPaths(tester, 0, 0);
    await tap(tester, '主图');
    await tap(tester, 'EXPMA');
    checkPaths(tester, 0, 2);
    await tap(tester, 'EXPMA');
    await tap(tester, 'ENE');
    expect(find.text('ENE:34.95'), findsOneWidget);
    checkPaths(tester, 0, 3);
    await tap(tester, 'ENE');
    await tap(tester, '均线');
    expect(find.text('MA5:37.20'), findsOneWidget);
    checkPaths(tester, 0, 4);
  });

  testWidgets(
      'Both lower panes switch independently and share the candle cursor',
      (tester) async {
    await render(tester, resets: {21});
    await tap(tester, '成交量');
    expect(find.text('K线指标切换'), findsOneWidget);
    await tap(tester, 'MACD', row: 0);
    await tap(tester, 'KDJ', row: 1);
    expect(find.text('K线指标切换'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('量:129'), findsNothing);
    expect(find.text('DIF:29.000'), findsOneWidget);
    // The first complete 9-bar window since the reset has RSV=90.
    for (final reading in ['K:63.33', 'D:54.44', 'J:81.11']) {
      expect(find.text(reading), findsOneWidget);
    }
    await tester.tapAt(tester.getTopLeft(plots.last) + const Offset(372.5, 20));
    await tester.pump();
    expect(find.text('DIF:28.000'), findsOneWidget);
    expect(find.text('K:—'), findsOneWidget);
    await tap(tester, 'MACD 12/26/9');
    await tap(tester, '成交量', row: 0);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    await render(tester);
    expect(find.text('量:129'), findsOneWidget);
    expect(find.text('KDJ'), findsOneWidget);
    checkPaths(tester, 2, 3);
    await tap(tester, 'KDJ');
    await tap(tester, 'RSI', row: 0);
    await tap(tester, 'WR', row: 1);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('RSI3:100.00'), findsOneWidget);
    expect(find.text('WR1:9.09'), findsOneWidget);
    checkPaths(tester, 1, 3);
    checkPaths(tester, 2, 2);
  });

  testWidgets('A hidden volume pane stays unavailable and BOLL honors resets',
      (tester) async {
    await render(tester, resets: {11}, volume: false);
    await tap(tester, '均线');
    await tap(tester, 'BOLL');
    expect(find.text('MID:—'), findsOneWidget);
    await tap(tester, 'MACD 12/26/9');
    expect(find.text('成交量'), findsNothing);
    expect(find.text('第二副图'), findsNothing);
    await tap(tester, 'KDJ');
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('KDJ'), findsOneWidget);
    expect(plots, findsNWidgets(2));
  });
}
