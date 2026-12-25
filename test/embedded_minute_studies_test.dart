import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';

class _MinuteInk implements Canvas {
  final cursors = <double>[];
  final bars = <({int color, Offset from, Offset to})>[];
  final paths = <int, int>{};
  final captions = <int>[];

  @override
  void drawLine(Offset a, Offset b, Paint paint) {
    if (a.dx != b.dx) return;
    final color = paint.color.toARGB32();
    if (color == 0xFF666666 && paint.strokeWidth == 1) cursors.add(a.dx);
    if (color == 0xFFFC191A || color == 0xFF2EB222) {
      bars.add((color: color, from: a, to: b));
    }
  }

  @override
  void drawPath(Path path, Paint paint) {
    paths[paint.color.toARGB32()] = path.computeMetrics().length;
  }

  @override
  void drawParagraph(ui.Paragraph paragraph, Offset offset) {
    captions.add(paragraph.getLineBoundary(const TextPosition(offset: 0)).end);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Finder _plot(String name) => find.byWidgetPredicate((widget) =>
    widget is CustomPaint &&
    widget.painter.runtimeType.toString() == '_Intraday${name}Painter');

final _price = _plot('Price');
final _volume = _plot('Volume');
final _macd = _plot('Macd');

_MinuteInk _paint(WidgetTester tester, Finder plot) {
  final render = tester.renderObject<RenderCustomPaint>(plot);
  final ink = _MinuteInk();
  render.painter!.paint(ink, render.size);
  return ink;
}

Future<void> _withChart(
  WidgetTester tester,
  Future<void> Function() verify, {
  double width = 390,
  String symbol = 'sz000001',
  List<String> minutes = const [
    '1129 10.00 2 2000',
    '1130 11.00 5 5300',
    '1300 9.00 9 8900',
    '1301 11.00 15 15500',
  ],
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 740);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await http.runWithClient(() async {
    try {
      await tester.pumpWidget(MaterialApp(
        home: Center(
            child: TencentStockChartPage.embedded(
          symbol: symbol,
          autoRefreshSeconds: 60,
        )),
      ));
      await tester.pumpAndSettle();
      expect(_price, findsOneWidget);
      expect(_volume, findsOneWidget);
      expect(_macd, findsNothing);
      await verify();
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
    }
  },
      () => MockClient((request) async {
            final path = request.url.path;
            final data = <String, Object>{};
            if (path.endsWith('/minute/query') ||
                path.endsWith('/UsMinute/query')) {
              final fields = List.filled(36, '')
                ..[2] = symbol.startsWith('us') ? 'AAPL.OQ' : '000001'
                ..[3] = '11.00'
                ..[4] = '10.00'
                ..[9] = '10.99'
                ..[10] = '100'
                ..[19] = '11.01'
                ..[20] = '130'
                ..[30] = '20261225130100';
              data[symbol] = {
                'data': {'date': '20261225', 'data': minutes},
                'qt': {symbol: fields},
              };
            }
            return http.Response(jsonEncode({'code': 0, 'data': data}), 200);
          }));
}

Future<void> _tap(WidgetTester tester, Finder control) async {
  await tester.tap(control);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Finder _option(String text) =>
    find.descendant(of: find.byType(BottomSheet), matching: find.text(text));

void main() {
  for (final width in [390.0, 320.0]) {
    testWidgets('Minute study picker and tap cycling at width $width',
        (tester) async {
      await _withChart(tester, () async {
        await _tap(tester, find.text('分时量'));
        expect(find.text('分时指标切换'), findsOneWidget);
        expect(find.text('第二副图'), findsNothing);
        await _tap(tester, _option('MACDFS'));
        await _tap(tester, find.byTooltip('关闭'));
        expect(_volume, findsNothing);
        expect(_macd, findsOneWidget);
        expect(find.text('MACDFS'), findsOneWidget);
        await _tap(tester, _macd);
        expect(_volume, findsOneWidget);
        expect(_macd, findsNothing);
        await _tap(tester, _volume);
        expect(_macd, findsOneWidget);
        await _tap(tester, find.text('MACDFS'));
        await _tap(tester, _option('2'));
        expect(find.text('第二副图'), findsOneWidget);
        await _tap(tester, _option('MACDFS').last);
        await _tap(tester, find.byTooltip('关闭'));
        expect(tester.getBottomLeft(_volume).dy,
            closeTo(tester.getTopLeft(_macd).dy, .01));
        await _tap(tester, _volume);
        expect(tester.getBottomLeft(_macd).dy,
            closeTo(tester.getTopLeft(_volume).dy, .01));
        await _tap(tester, find.text('MACDFS'));
        await _tap(tester, _option('1'));
        await _tap(tester, find.byTooltip('关闭'));
        expect(_volume, findsNothing);
        expect(_macd, findsOneWidget);
      }, width: width);
    });
  }

  testWidgets('Price, volume and MACDFS share the trading clock across lunch',
      (tester) async {
    await _withChart(tester, () async {
      await _tap(tester, find.text('分时量'));
      await _tap(tester, _option('2'));
      await _tap(tester, find.byTooltip('关闭'));
      final ink = _paint(tester, _macd);
      expect(ink.paths, {0xFF323232: 1, 0xFFFA7F18: 1});
      expect(ink.bars, hasLength(3));
      final step = tester.getSize(_price).width / 241;
      expect(ink.bars[0].color, 0xFFFC191A);
      expect(ink.bars[0].to.dy, lessThan(ink.bars[0].from.dy));
      expect(ink.bars[1].color, 0xFF2EB222);
      expect(ink.bars[1].to.dy, greaterThan(ink.bars[1].from.dy));
      for (final (slot, value, volume) in [
        (120, '11.00', 3),
        (121, '9.00', 4)
      ]) {
        final x = slot * step;
        await tester.tapAt(tester.getTopLeft(_price) + Offset(x, 45));
        await tester.pump();
        expect(find.textContaining('数值: $value'), findsOneWidget);
        expect(find.textContaining('量: $volume'), findsOneWidget);
        for (final plot in [_price, _volume, _macd]) {
          expect(_paint(tester, plot).cursors.single, closeTo(x, .001));
        }
        expect(_paint(tester, _macd).bars, ink.bars);
        expect(_paint(tester, _macd).captions.length, ink.captions.length + 1);
      }
      await tester.pump(const Duration(milliseconds: 2100));
      for (final plot in [_price, _volume, _macd]) {
        expect(_paint(tester, plot).cursors, isEmpty);
      }
    });
  });

  testWidgets(
      'Reference quotes, missing prices and skipped minutes break MACDFS paths',
      (tester) async {
    await _withChart(tester, () async {
      await _tap(tester, _volume);
      final ink = _paint(tester, _macd);
      // The large pre-trade quote must never seed either EMA. Each genuine
      // price after a break starts with zero DIF and zero histogram.
      expect(ink.paths, {0xFF323232: 3, 0xFFFA7F18: 3});
      expect(ink.bars, hasLength(2));
      final step = tester.getSize(_price).width / 390;
      expect(ink.bars.first.from.dx, closeTo(2 * step, .001));
      expect(ink.bars.last.from.dx, closeTo(5 * step, .001));
      expect(ink.bars.first.color, 0xFFFC191A);
      expect(ink.bars.last.color, 0xFF2EB222);
      for (final (slot, label) in [(0, '参考: 99.00'), (3, '数值: —')]) {
        await tester
            .tapAt(tester.getTopLeft(_price) + Offset(slot * step + .1, 35));
        await tester.pump();
        expect(find.textContaining(label), findsOneWidget);
        final focused = _paint(tester, _macd);
        expect(focused.cursors.single, closeTo(slot * step, .001));
        expect(focused.captions, contains('DIF:—  DEA:—  MACD:—'.length));
      }
    }, symbol: 'usAAPL', minutes: const [
      '0930 99.00 0 0',
      '0931 10.00 2 20',
      '0932 11.00 5 53',
      '0933 0.00 6 53',
      '0934 13.00 9 92',
      '0935 11.00 10 103',
      '0937 11.00 12 125',
      '0938 11.00 13 136',
    ]);
  });
}
