import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_chart_flutter/src/models/candle_data.dart';
import 'package:stock_chart_flutter/src/stock_candlestick_chart.dart';
import 'package:stock_chart_flutter/src/stock_chart_theme.dart';

void main() {
  final candles = List.generate(
    60,
    (i) => CandleData(
      time: DateTime(2026, 1, i + 1),
      open: i.isEven ? 10 : 12,
      high: 12,
      low: 9,
      close: 11,
      volume: 100.0 + i,
    ),
  );
  final chart = CandlestickChartWithPanes(
    data: candles,
    theme: const StockChartTheme(),
    embedded: true,
    volumeUnit: '手',
    priceBasis: '前复权',
    indicatorLabel: 'MACD 12/26/9 · DIF / DEA',
    firstIndicator: List.filled(candles.length, 1.0)
      ..[2] = 3
      ..[58] = 3,
    secondIndicator: List.filled(candles.length, 2),
  );

  for (final height in [202.0, 402.0, 524.0]) {
    testWidgets(
        'Embedded price, volume and MACD share ${height}px at 318:96:108',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Center(child: SizedBox(width: 360, height: height, child: chart)),
      ));

      final view = find.byWidget(chart);
      final panes =
          find.descendant(of: view, matching: find.byType(CustomPaint));
      final dividers =
          find.descendant(of: view, matching: find.byType(Divider));
      expect(panes, findsNWidgets(3));
      expect(dividers, findsNWidgets(2));
      final bounds = tester.getRect(view);
      final first = tester.getRect(dividers.first);
      final second = tester.getRect(dividers.last);
      final available = height - first.height - second.height;
      expect(first.top - bounds.top, closeTo(available * 318 / 522, 0.01));
      expect(second.top - first.bottom, closeTo(available * 96 / 522, 0.01));
      expect(
          bounds.bottom - second.bottom, closeTo(available * 108 / 522, 0.01));
      expect(tester.getBottomLeft(panes.first).dy, first.top);
      expect(tester.getCenter(find.text('量:159手')).dy,
          inInclusiveRange(first.bottom, second.top));
      expect(tester.getBottomLeft(panes.at(1)).dy,
          second.top - (height == 202 ? 0 : 2));
      expect(tester.getTopLeft(panes.last).dy, second.bottom + 20);
      final macd = tester.renderObject<RenderCustomPaint>(panes.last);
      expect((Canvas canvas) => macd.painter!.paint(canvas, macd.size),
          paintsExactlyCountTimes(#drawPath, 2));

      for (final text in [
        '均线',
        'MA5:11.00',
        '10:11.00',
        '20:11.00',
        '30:11.00',
        '前复权',
        'MA5:157手',
        '10:154.50手',
        'DIF:1.000',
        'DEA:2.000',
        'MACD:-2.000'
      ]) {
        expect(find.text(text), findsOneWidget);
      }
      expect(
          (Canvas canvas) => macd.painter!.paint(canvas, macd.size),
          paints
            ..rect(color: chart.theme.backgroundColor)
            ..rect(color: chart.theme.bullColor)
            ..rect(color: chart.theme.bearColor));
      final volume = tester.renderObject<RenderCustomPaint>(panes.at(1));
      expect((Canvas canvas) => volume.painter!.paint(canvas, volume.size),
          paintsExactlyCountTimes(#drawPath, 2));
      expect(
          (Canvas canvas) => volume.painter!.paint(canvas, volume.size),
          paints
            ..rect(color: chart.theme.backgroundColor)
            ..rect(color: chart.theme.bullColor)
            ..rect(color: chart.theme.backgroundColor)
            ..rect(color: chart.theme.bearColor)
            ..path(color: chart.theme.maColors[0], strokeWidth: 1)
            ..path(color: chart.theme.maColors[1], strokeWidth: 1));

      // Selecting the penultimate candle from MACD updates all three panes.
      final step = chart.initialCandleWidth + chart.candleGap;
      final x = bounds.width -
          chart.padding.right -
          2 * step +
          chart.initialCandleWidth / 2;
      await tester
          .tapAt(Offset(bounds.left + x, tester.getCenter(panes.last).dy));
      await tester.pump();
      for (final text in [
        '量:158手',
        'MA5:156手',
        '10:153.50手',
        'DIF:3.000',
        'MACD:2.000'
      ]) {
        expect(find.text(text), findsOneWidget);
      }
      for (var i = 0; i < 3; i++) {
        final pane = tester.renderObject<RenderCustomPaint>(panes.at(i));
        final top = i == 0 ? chart.padding.top : 0.0;
        final bottom = pane.size.height - (i == 0 ? chart.padding.bottom : 0.0);
        expect(
          (Canvas canvas) => pane.painter!.paint(canvas, pane.size),
          paints
            ..something((method, args) {
              if (method != #drawLine) return false;
              return args[0] == Offset(x, top) && args[1] == Offset(x, bottom);
            }),
        );
      }
    });
  }

  testWidgets('Zooming on a volume bar keeps its timestamp under the pointer',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Center(child: SizedBox(width: 360, height: 524, child: chart)),
    ));
    final panes = find.descendant(
        of: find.byWidget(chart), matching: find.byType(CustomPaint));
    final anchor = tester.getTopLeft(panes.at(1)) + const Offset(342.5, 30);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendEventToBinding(PointerScrollEvent(
        position: anchor, scrollDelta: const Offset(0, -40)));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.tapAt(anchor);
    await tester.pump();
    expect(find.text('量:158手'), findsOneWidget);
    expect(find.text('MACD:2.000'), findsOneWidget);
    final pane = tester.renderObject<RenderCustomPaint>(panes.at(1));
    expect(
        (Canvas canvas) => pane.painter!.paint(canvas, pane.size),
        paints
          ..something((method, args) {
            if (method != #drawRect) return false;
            final rect = args.first as Rect;
            return (rect.width - 5.5).abs() < 0.001 &&
                (rect.center.dx - 342.5).abs() < 0.001;
          }));
  });

  Future<void> show(
    WidgetTester tester,
    List<double?> volumes, {
    Set<int> resets = const {},
    bool pending = false,
    String unit = '手',
    String? period,
  }) async {
    await tester.pumpWidget(MaterialApp(
      home: Center(
          child: SizedBox(
              width: 390,
              height: 524,
              child: CandlestickChartWithPanes(
                data: [
                  for (var i = 0; i < volumes.length; i++)
                    CandleData(
                        time: DateTime(2026, 1, i + 1),
                        open: 10,
                        high: 12,
                        low: 9,
                        close: 11,
                        volume: volumes[i]),
                ],
                theme: const StockChartTheme(backgroundColor: Colors.white),
                embedded: true,
                periodLabel: period,
                volumeUnit: unit,
                volumeLabel: unit == '港元' ? '成交额' : '成交量',
                resetIndices: resets,
                firstIndicator: const [],
                secondIndicator: const [],
                indicatorStatus: pending ? '正在核对历史股本变动' : null,
                indicatorLabel: pending ? '均线和 MACD 暂不显示' : 'MACD',
              ))),
    ));
    expect(tester.takeException(), isNull);
  }

  testWidgets('The period sits between the legend and the first MA',
      (tester) async {
    for (final label in ['日线', '周线', '月线']) {
      await show(tester, List.filled(10, 100), period: label);
      final period = find.text(label);
      final tag = tester.widget<Text>(find.text('均线')).style!;
      expect(tag.color, const Color(0xFF323232));
      for (final text in ['均线', 'MA5:11.00', '成交量', '量:100手', 'MA5:100手']) {
        final style = tester.widget<Text>(find.text(text)).style!;
        expect(style.fontSize, 12);
        expect(style.fontWeight, FontWeight.w500);
        expect(style.letterSpacing, 0);
      }
      final color = tester.widget<Text>(period).style!.color;
      expect(color, label == '日线' ? Colors.black : const Color(0xFFFDAE1D));
      expect(tester.getTopLeft(period).dx,
          greaterThan(tester.getTopRight(find.text('均线')).dx));
      expect(tester.getTopRight(period).dx,
          lessThan(tester.getTopLeft(find.text('MA5:11.00')).dx));
    }
  });

  testWidgets(
      'The half-volume guide tracks bars when an offscreen spike raises the MA',
      (tester) async {
    // 63 visible 100-unit bars and one clipped 600-unit bar. The MA5 high
    // of 200 sets the scale, so half of the visible peak sits 3/4 down.
    await show(tester, [600, ...List<double>.filled(63, 100)]);
    final volume = find
        .descendant(
            of: find.byType(CandlestickChartWithPanes),
            matching: find.byType(CustomPaint))
        .at(1);
    final pane = tester.renderObject<RenderCustomPaint>(volume);
    void draw(Canvas canvas) => pane.painter!.paint(canvas, pane.size);
    final y = pane.size.height * 0.75;
    expect(draw, paints..line(p1: Offset(4, y), p2: Offset(382, y)));
    expect(draw, paintsExactlyCountTimes(#drawParagraph, 1));
    await tester.tapAt(tester.getTopLeft(volume) + const Offset(6.5, 20));
    await tester.pump();
    expect(draw, paintsExactlyCountTimes(#drawParagraph, 0));
    expect(
        draw,
        paints
          ..something((method, args) =>
              method == #drawLine &&
              args.first == const Offset(6.5, 0) &&
              args[1] == Offset(6.5, pane.size.height)));
  });

  testWidgets(
      'Volume windows respect resets, missing observations and actual units',
      (tester) async {
    await show(tester, List.filled(15, 457816), resets: {10});
    expect(find.text('量:45.78万手'), findsOneWidget);
    expect(find.byTooltip('成交量  457816 手'), findsOneWidget);
    expect(find.text('MA5:45.78万手'), findsOneWidget);
    expect(find.text('MA5:11.00'), findsOneWidget);
    expect(find.text('10:—'), findsNWidgets(2));
    expect(find.text('MACD:—'), findsOneWidget);

    await show(tester, [...List<double>.filled(10, 100), null, 0, 0, 0, 0],
        unit: '股');
    expect(find.text('量:0股'), findsOneWidget);
    expect(find.text('MA5:—'), findsOneWidget);
    expect(find.text('MA5:11.00'), findsOneWidget);
    await show(tester, [1e9], unit: '港元');
    expect(find.text('成交额'), findsOneWidget);
    expect(find.text('额:10.00亿港元'), findsOneWidget);
    await show(tester, [1e10, 1]);
    expect(find.text('占可见峰值 <0.0001%'), findsOneWidget);
    await show(tester, [double.nan]);
    expect(find.text('量:—'), findsOneWidget);
    await show(tester, []);
    expect(find.text('均线'), findsNothing);
    expect(find.text('成交量'), findsNothing);
  });

  testWidgets('Pending history leaves only the raw quantity and status',
      (tester) async {
    await show(tester, List.filled(10, 550), pending: true);
    expect(find.text('正在核对历史股本变动'), findsOneWidget);
    expect(find.text('均线和 MACD 暂不显示'), findsOneWidget);
    expect(find.textContaining('MA5:'), findsNothing);
    expect(find.text('量:550手'), findsOneWidget);
  });
}
