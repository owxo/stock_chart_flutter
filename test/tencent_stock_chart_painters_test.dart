import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';

class _LabelCanvas implements Canvas {
  final bubbles = <Rect>[];
  final labels = <({Rect rect, int length})>[];

  @override
  void drawRRect(RRect rrect, Paint paint) => bubbles.add(rrect.outerRect);

  @override
  void drawParagraph(ui.Paragraph paragraph, Offset offset) {
    labels.add((
      rect: offset & Size(paragraph.longestLine, paragraph.height),
      length: paragraph.getLineBoundary(const TextPosition(offset: 0)).end,
    ));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  for (final width in [320.0, 390.0, 1280.0]) {
    testWidgets('ETF labels stay inside the price pane at width $width',
        (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const symbol = 'sh510300';
      final days = [
        for (var day = 14; day <= 18; day++)
          {
            'date': '202612$day',
            'data': ['0930 4.079', '1130 4.084', '1530 4.067'],
          },
      ];
      final fields = List.filled(31, '')
        ..[4] = '4.093'
        ..[30] = '20261218153000';
      final client = MockClient((request) async {
        final path = request.url.path;
        if (!path.endsWith('/query')) return http.Response('{"data":{}}', 200);
        return http.Response(
            jsonEncode({
              'data': {
                symbol: {
                  'data': path.endsWith('minute/query') ? days.last : days,
                  'qt': {symbol: fields},
                },
              },
            }),
            200);
      });
      await http.runWithClient(() async {
        await tester.pumpWidget(const MaterialApp(
          home: TencentStockChartPage(symbol: symbol, autoRefreshSeconds: 60),
        ));
        await tester.pumpAndSettle();
        final chart = find.byWidgetPredicate((widget) =>
            widget is CustomPaint &&
            widget.painter.runtimeType.toString() == '_IntradayPricePainter');
        for (final fiveDay in [false, true]) {
          if (fiveDay) {
            await tester.tap(find.text('五日'));
            await tester.pumpAndSettle();
          }
          final bounds = tester.getRect(chart);
          for (final x in [
            bounds.left + 1,
            bounds.center.dx,
            bounds.right - 1
          ]) {
            final touch =
                await tester.startGesture(Offset(x, bounds.center.dy));
            await tester.pump(const Duration(milliseconds: 200));
            final pane = tester.renderObject<RenderCustomPaint>(chart);
            final canvas = _LabelCanvas();
            pane.painter!.paint(canvas, pane.size);
            expect(canvas.bubbles, hasLength(2));
            canvas.bubbles.sort((a, b) => a.top.compareTo(b.top));
            for (final bubble in canvas.bubbles) {
              expect(bubble.intersect(Offset.zero & pane.size), bubble);
              final contained =
                  canvas.labels.where((label) => bubble.overlaps(label.rect));
              expect(contained, hasLength(1));
              final text = contained.single;
              expect(text.rect.intersect(bubble), text.rect);
              // Three-decimal prices (4.067), HH:mm or MM/DD HH:mm.
              final dateAndTime = fiveDay && bubble == canvas.bubbles.last;
              expect(text.length, dateAndTime ? 11 : 5);
            }
            final axis = canvas.labels.where((label) => label.rect.left == 4);
            expect(axis, hasLength(fiveDay ? 2 : 3));
            expect(axis.map((label) => label.length), everyElement(5));
            await touch.up();
            await tester.pump();
          }
        }
        await tester.pumpWidget(const SizedBox.shrink());
      }, () => client);
    });
  }
}
