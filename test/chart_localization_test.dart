import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_chart_flutter/src/models/candle_data.dart';
import 'package:stock_chart_flutter/src/stock_candlestick_chart.dart';
import 'package:stock_chart_flutter/src/stock_chart_theme.dart';

void main() {
  final candles = List.generate(
    30,
    (i) => CandleData(
      time: DateTime(2026, 1, i + 1),
      open: 10,
      high: 12,
      low: 9,
      close: 11,
      volume: i == 28 ? 12500 : 100000000,
    ),
  );

  Widget chart([Locale? locale]) => MaterialApp(
        locale: const Locale('en'),
        home: Center(
          child: SizedBox(
            width: 390,
            height: 524,
            child: CandlestickChartWithPanes(
              data: candles,
              locale: locale,
              embedded: true,
              theme: const StockChartTheme(),
              priceBasis: '前复权',
              periodLabel: '周线',
              volumeUnit: '手',
              firstIndicator: const [],
              secondIndicator: const [],
              indicatorLabel: 'MACD',
            ),
          ),
        ),
      );

  testWidgets('Locale changes preserve the selected candle and exact quantity',
      (tester) async {
    await tester.pumpWidget(chart());
    expect(find.text('量:1.00亿手'), findsOneWidget);
    await tester.pumpWidget(chart(const Locale('zh', 'HK')));
    expect(find.text('量:1.00億手'), findsOneWidget);

    final frame = tester.getRect(find.byType(CandlestickChartWithPanes));
    await tester.tapAt(frame.topRight + const Offset(-17.5, 100));
    await tester.pump();
    expect(find.text('量:1.25萬手'), findsOneWidget);

    await tester.pumpWidget(chart(const Locale('en', 'GB')));
    expect(find.text('Vol:12.50K lots'), findsOneWidget);
    expect(find.byTooltip('Volume  12500 lots'), findsOneWidget);
    expect(find.text('Weekly'), findsOneWidget);
    expect(find.text('Forward adj.'), findsOneWidget);
    await tester.pumpWidget(chart(const Locale('ja', 'JP')));
    expect(find.text('出来高:1.25万単元'), findsOneWidget);
    expect(find.text('週足'), findsOneWidget);
    await tester.pumpWidget(chart(const Locale('ko', 'KR')));
    expect(find.text('거래량:1.25만로트'), findsOneWidget);
    expect(find.text('주봉'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Localized study menus keep the active overlay on locale change',
      (tester) async {
    await tester.pumpWidget(chart(const Locale('en')));
    expect(find.bySemanticsLabel('Zoom in'), findsOneWidget);
    await tester.tap(find.text('Volume'));
    await tester.pumpAndSettle();
    expect(find.text('Candle indicators'), findsOneWidget);
    expect(find.text('Pane 2'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('MA'));
    await tester.pumpAndSettle();
    expect(find.text('Price chart settings'), findsOneWidget);
    await tester.tap(find.text('BOLL'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(chart());
    expect(find.text('周线'), findsOneWidget);
    expect(find.text('BOLL'), findsOneWidget);
    expect(find.text('MID:11.00'), findsOneWidget);
  });
}
