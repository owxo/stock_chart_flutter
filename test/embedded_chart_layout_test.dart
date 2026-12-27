import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/src/tencent_intraday_scale.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';

class _IntradayCanvas implements Canvas {
  final lines = <({Offset from, Offset to, int color, double width})>[];
  final paths = <(int, double)>[];

  @override
  void drawLine(Offset from, Offset to, Paint paint) {
    lines.add((
      from: from,
      to: to,
      color: paint.color.toARGB32(),
      width: paint.strokeWidth
    ));
  }

  @override
  void drawPath(Path path, Paint paint) {
    if (paint.style == PaintingStyle.stroke &&
        path.computeMetrics().isNotEmpty) {
      paths.add((paint.color.toARGB32(), paint.strokeWidth));
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void _checkIntradayStrokes(RenderCustomPaint plot) {
  final canvas = _IntradayCanvas();
  plot.painter!.paint(canvas, plot.size);
  final grid = canvas.lines.where((line) => line.color == 0xFFE8E8E8);
  final rows = grid.where((line) => line.from.dy == line.to.dy).toList();
  expect(rows, hasLength(5));
  expect(grid.where((line) => line.from.dx == line.to.dx), isNotEmpty);
  expect(grid.map((line) => line.width), everyElement(.5));

  void checkDashes(int color, double y) {
    final segments = canvas.lines.where((line) => line.color == color).toList();
    final left = rows.first.from.dx;
    final right = rows.first.to.dx;
    expect(segments, hasLength(((right - left) / 6).ceil()));
    for (var i = 0; i < segments.length; i++) {
      final segment = segments[i];
      final x = left + i * 6;
      expect(segment.width, .5);
      expect(segment.from.dx, x);
      expect(segment.to.dx, (x + 3).clamp(left, right));
      expect(segment.from.dy, closeTo(y, 1e-6));
      expect(segment.to.dy, segment.from.dy);
    }
  }

  final middle = rows[2].from.dy;
  checkDashes(0xFF666666, middle);
  // The last trade is 1.23 above yesterday's close, below the 1.25 high.
  checkDashes(0xFFBEA174, middle - (middle - rows.first.from.dy) * 1.23 / 1.25);
  expect(canvas.paths, containsAll([(0xFF000000, 1.0), (0xFFFFA31E, 1.0)]));
}

void main() {
  final frame = find.byType(TencentStockChartPage);
  final chart = find.byType(TabBarView);

  test('Price ticks and returns use the same unpadded intraday range', () {
    final range = intradayHalfRange(12.06, 12.13 - 12.06, 2);
    expect((12.06 + range).toStringAsFixed(2), '12.13');
    expect((12.06 - range).toStringAsFixed(2), '11.99');
    expect((range / 12.06 * 100).toStringAsFixed(2), '0.58');
    expect(intradayHalfRange(4.079, 4.084 - 4.079, 3), closeTo(.005, 1e-12));
    expect(intradayHalfRange(.0001, 0, 4), closeTo(.000001, 1e-12));
    final five = intradayHalfRange(11.70, 12.12 - 11.70, 2, fiveMinute: true);
    expect((11.70 + five).toStringAsFixed(2), '12.15');
    expect((five / 11.70 * 100).toStringAsFixed(2), '3.85');
  });

  Future<void> select(WidgetTester tester, String period) async {
    await tester.tap(find.text(period));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  testWidgets('Embedded tabs and plots fit inside a scrolling detail page',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: SizedBox(
          width: 390,
          child: ListView(children: const [
            TencentStockChartPage.embedded(),
            Text('资讯'),
          ]),
        ),
      ),
    ));

    void check(double height) {
      final bounds = tester.getRect(frame);
      expect(bounds.size, Size(390, height));
      expect(tester.getTopLeft(chart).dy - bounds.top, 37);
      expect(tester.getTopLeft(find.text('资讯')).dy, bounds.bottom);
    }

    expect(find.byType(Scaffold), findsNothing);
    check(517);
    final rightColumn =
        find.byKey(const PageStorageKey(('tencent-market', '', true)));
    expect(tester.getTopLeft(rightColumn).dx - tester.getTopLeft(frame).dx,
        closeTo(271, 1));
    await select(tester, '成交');
    await select(tester, '明细');
    expect(find.text('五档'), findsNothing);
    check(517);

    for (final period in ['日K', '周K', '月K']) {
      await select(tester, period);
      check(561);
    }
    await select(tester, '五日');
    check(445);
    await select(tester, '分时');
    check(517);
    expect(find.text('五档'), findsNothing);
    await select(tester, '明细');
    expect(find.text('五档'), findsOneWidget);
  });

  testWidgets('Parent width, fixed height and available space are respected',
      (tester) async {
    Future<void> resize(double width,
        {double? height, double limit = 600}) async {
      await tester.pumpWidget(MaterialApp(
        home: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: limit, maxWidth: width),
            child: TencentStockChartPage.embedded(height: height),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    await resize(360);
    expect(tester.getSize(frame), const Size(360, 360 * 517 / 390));
    await select(tester, '日K');
    expect(tester.getSize(frame), const Size(360, 360 * 561 / 390));
    await resize(320, height: 380);
    expect(tester.getSize(frame), const Size(320, 380));
    await select(tester, '五日');
    expect(tester.getSize(frame), const Size(320, 380));
    await select(tester, '分时');
    expect(tester.getSize(frame), const Size(320, 380));
    await resize(568, limit: 240);
    expect(tester.getSize(frame), const Size(568, 240));
    await select(tester, '日K');
    expect(tester.getSize(frame), const Size(568, 240));
  });

  testWidgets('Embedded stock chart uses actual quote precision and no strip',
      (tester) async {
    const symbol = 'bj920982';
    final fields = List.filled(31, '')
      ..[1] = '测试证券'
      ..[4] = '100.00'
      ..[9] = '101.23'
      ..[10] = '12'
      ..[30] = '20261204100000';
    final snapshot = {
      'data': {
        symbol: {
          'data': {
            'date': '20261204',
            'data': ['0930 101.25 5 50625.00', '0931 101.23 10 101240.00'],
          },
          'qt': {symbol: fields},
        },
      },
    };
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(
        home: Center(
          child: SizedBox(
            width: 390,
            child: TencentStockChartPage.embedded(symbol: symbol),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.getSize(frame), const Size(390, 517));
      final tabs =
          find.ancestor(of: find.text('分时'), matching: find.byType(InkWell));
      expect(tester.getTopLeft(tabs).dy, tester.getTopLeft(frame).dy);
      expect(tester.getSize(tabs).height, 36);
      expect(find.textContaining('测试证券'), findsNothing);
      expect(find.textContaining('最新: 101.23'), findsOneWidget);
      expect(find.textContaining('1.23%'), findsOneWidget);
      expect(find.text('买1'), findsOneWidget);
      final plot = find.byWidgetPredicate((widget) =>
          widget is CustomPaint &&
          widget.painter.runtimeType.toString() == '_IntradayPricePainter');
      _checkIntradayStrokes(tester.renderObject<RenderCustomPaint>(plot));
      await tester.tapAt(tester.getCenter(plot));
      await tester.pump(const Duration(milliseconds: 1400));
      expect(find.textContaining('数值: 101.23'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.textContaining('最新: 101.23'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('收起右栏'));
      await tester.pumpAndSettle();
      expect(find.text('买1'), findsNothing);
      await tester.tap(find.bySemanticsLabel('展开右栏'));
      await tester.pumpAndSettle();
      expect(find.text('买1'), findsOneWidget);
      await tester.tap(find.byTooltip('横屏查看'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('退出全屏'), findsOneWidget);
      expect(tester.getSize(plot).width, greaterThan(390));
      await tester.tap(find.byTooltip('退出全屏'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('退出全屏'), findsNothing);
      expect(tester.getSize(frame), const Size(390, 517));
      await tester.tap(find.byTooltip('图表设置'));
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(find.text('五档与成交')));
      await tester.pumpAndSettle();
      expect(find.text('买1'), findsNothing);
      expect(tester.getSize(plot).width, greaterThan(380));
      await tester.tap(find.text('更多'));
      await tester.pumpAndSettle();
      expect(find.textContaining('分时截至 2026-12-04 09:31'), findsOneWidget);
      await tester.tap(find.text('刷新行情'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
        () => MockClient((request) async {
              final payload = request.url.path.endsWith('/minute/query')
                  ? snapshot
                  : {'data': <String, Object?>{}};
              return http.Response.bytes(utf8.encode(jsonEncode(payload)), 200);
            }));
  });
}
