import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';

void main() {
  for (final size in [const Size(390, 844), const Size(800, 180)]) {
    testWidgets('Tencent quote page fits ${size.width} × ${size.height}',
        (tester) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        const MaterialApp(home: TencentStockChartPage()),
      );

      final chart = find.byType(TabBarView);
      expect(tester.getBottomLeft(chart).dy, size.height);

      await tester.tap(find.text('成交'));
      await tester.pumpAndSettle();

      expect(find.text('暂无成交数据'), findsOneWidget);
      expect(find.textContaining('成交统计'), findsNothing);
      expect(find.text('11.05万'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Phone layout shows provider order levels and trade details',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    const symbol = 'sh510300';
    final fields = List.filled(31, '')
      ..[4] = '123.410'
      ..[9] = '123.420'
      ..[10] = '137.5'
      ..[27] = '123.440'
      ..[28] = '56'
      ..[30] = '20261204150000';
    final minuteSnapshot = {
      'data': {
        symbol: {
          'data': {
            'date': '20261204',
            'data': ['0930 123.420 10 123420.00'],
          },
          'qt': {symbol: fields},
        },
      },
    };
    final recentTrades = {
      'data': {
        'date': '20261204',
        'data': ['9/14:59:57/123.430/0.01/17.50/216002.50/B'],
      },
    };

    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          const MaterialApp(
            home: TencentStockChartPage(
              symbol: symbol,
              autoRefreshSeconds: 60,
            ),
          ),
        );
        await tester.pumpAndSettle();

        void checkTradeTimes() {
          expect(find.text('2026-12-04 15:00:00'), findsNothing);
          expect(find.text('2026-12-04'), findsNothing);
          expect(find.text('时间'), findsOneWidget);
          expect(find.text('14:59:57'), findsOneWidget);
        }

        checkTradeTimes();
        expect(find.text('档位'), findsOneWidget);
        expect(find.text('卖5'), findsOneWidget);
        expect(find.text('买1'), findsOneWidget);
        expect(find.text('卖4'), findsNothing);
        expect(find.text('123.420'), findsOneWidget);
        expect(find.text('137.5'), findsOneWidget);
        expect(find.text('大单'), findsNothing);

        await tester.tap(find.text('成交'));
        await tester.pumpAndSettle();

        checkTradeTimes();
        expect(find.text('123.430'), findsOneWidget);
        expect(find.text('17.5'), findsOneWidget);
        expect(find.text('量（手）'), findsOneWidget);
        expect(find.textContaining('成交统计'), findsNothing);
        await tester.tap(find.text('明细'));
        await tester.pumpAndSettle();
        expect(find.text('五档'), findsNothing);
        checkTradeTimes();
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
      },
      () => MockClient((request) async {
        final payload = switch (request.url.path) {
          '/appstock/app/minute/query' => minuteSnapshot,
          '/appstock/app/dealinfo/getMingxiV2' => recentTrades,
          _ => {'data': <String, Object?>{}},
        };
        return http.Response(jsonEncode(payload), 200);
      }),
    );
  });

  testWidgets('Trade details expand, load older rows by touch, and collapse',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    const symbol = 'sh600519';
    final orderBook = List.filled(31, '')
      ..[4] = '1512.00'
      ..[9] = '1513.00'
      ..[10] = '5'
      ..[19] = '1513.03'
      ..[20] = '8'
      ..[30] = '20261204150000';
    final minuteSnapshot = {
      'data': {
        symbol: {
          'data': {
            'date': '20261204',
            'data': ['0930 1513.00 10 1513000.00'],
          },
          'qt': {symbol: orderBook},
        },
      },
    };

    String tradeTime(int index) => DateTime(2026, 12, 4, 14, 59, 59)
        .subtract(Duration(seconds: index))
        .toIso8601String()
        .substring(11, 19);
    final tape = List.generate(
      125,
      (index) => '${300 - index}/${tradeTime(index)}/1513.00/0/1/151300/B',
    );
    final historyRequests = <Uri>[];

    await http.runWithClient(
      () async {
        await tester.pumpWidget(const MaterialApp(
          home: TencentStockChartPage(symbol: symbol, autoRefreshSeconds: 60),
        ));
        await tester.pumpAndSettle();

        final details = find.text('明细');
        final fiveLevels = find.text('五档');
        final trades = find.text('成交');
        final bestBuy = find.text('买1');
        final expandedList =
            find.byKey(const ValueKey('tencent-expanded-trades'));
        final firstTrade = find.text(tradeTime(0));
        final fourthTrade = find.text(tradeTime(3));
        final fifthTrade = find.text(tradeTime(4));

        Future<void> tap(Finder target) async {
          await tester.tap(target);
          await tester.pumpAndSettle();
        }

        expect(bestBuy, findsOneWidget);
        expect(firstTrade, findsOneWidget);
        expect(fourthTrade, findsOneWidget);
        expect(fifthTrade, findsNothing);
        expect(historyRequests, isEmpty);
        final compactHeader = tester.getTopLeft(details);

        await tap(details);
        expect(fiveLevels, findsNothing);
        expect(trades, findsNothing);
        expect(bestBuy, findsNothing);
        expect(fifthTrade.hitTestable(), findsOneWidget);
        expect(historyRequests, hasLength(1));
        final expandedHeader = tester.getTopLeft(details);
        expect(expandedHeader.dy, lessThan(compactHeader.dy));

        final scrollable = find.descendant(
          of: expandedList,
          matching: find.byType(Scrollable),
        );
        final older = find.text(tradeTime(108));
        expect(older, findsNothing);
        for (var swipe = 0;
            swipe < 10 && older.hitTestable().evaluate().isEmpty;
            swipe++) {
          await tester.drag(scrollable, const Offset(0, -400));
          await tester.pumpAndSettle();
        }

        expect(older.hitTestable(), findsOneWidget);
        expect(tester.getTopLeft(details), expandedHeader);
        expect(historyRequests, hasLength(2));
        expect(historyRequests.last.queryParameters['id'], isNotNull);

        await tap(details);
        expect(fiveLevels, findsOneWidget);
        expect(bestBuy, findsOneWidget);
        expect(firstTrade, findsOneWidget);
        expect(fourthTrade, findsOneWidget);
        expect(fifthTrade, findsNothing);

        await tap(trades);
        expect(bestBuy, findsNothing);
        expect(fourthTrade, findsOneWidget);
        expect(fifthTrade, findsNothing);
        await tap(details);
        expect(trades, findsNothing);
        await tap(details);
        expect(trades, findsOneWidget);
        expect(bestBuy, findsNothing);
        expect(fourthTrade, findsOneWidget);
        expect(fifthTrade, findsNothing);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
      },
      () => MockClient((request) async {
        if (request.url.path.endsWith('/minute/query')) {
          return http.Response(jsonEncode(minuteSnapshot), 200);
        }
        if (request.url.path.endsWith('/getMingxiV2')) {
          final query = request.url.queryParameters;
          final limit = int.parse(query['limit']!);
          final cursor = int.tryParse(query['id'] ?? '');
          if (limit > 20) historyRequests.add(request.url);
          final rows = cursor == null ? tape : tape.skip(300 - cursor);
          return http.Response(
            jsonEncode({
              'code': 0,
              'data': {
                'date': '20261204',
                'data': rows.take(limit).toList(),
              },
            }),
            200,
          );
        }
        return http.Response('{"data":{}}', 200);
      }),
    );
  });
}
