import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';

void main() {
  testWidgets('empty responses from all feeds display a no-quote status',
      (tester) async {
    final requests = <Uri>[];
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(
        home: TencentStockChartPage(symbol: 'sz999999'),
      ));
      await tester.pumpAndSettle();
      expect(requests, hasLength(6));
      expect(find.text('未查询到行情，请核对股票代码'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
        () => MockClient((request) async {
              requests.add(request.url);
              return http.Response('{"data":{}}', 200);
            }));
  });

  testWidgets('clearing a symbol stops the old load from progressing',
      (tester) async {
    final requests = <Uri>[];
    final firstResponse = Completer<http.Response>();
    await http.runWithClient(() async {
      await tester.pumpWidget(const MaterialApp(
        home: TencentStockChartPage(symbol: 'sh600519'),
      ));
      // The two charts, latest trades and all three K periods start in parallel.
      expect(requests.toSet(), hasLength(6));
      await tester.pumpWidget(const MaterialApp(
        home: TencentStockChartPage(symbol: ''),
      ));
      firstResponse.complete(http.Response(
          '{"data":{"date":"20261218","data":["1/15:00:01/123.00/0/1/12300/B"]}}',
          200));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 4));
      expect(requests, hasLength(6));
      expect(find.text('15:00:01'), findsNothing);
      expect(find.text('未查询到行情，请核对股票代码'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
        () => MockClient((request) {
              requests.add(request.url);
              return firstResponse.future;
            }));
  });

  testWidgets('uses the five-day snapshot when the minute endpoint fails',
      (tester) async {
    const symbol = 'sh600519';
    final quote = List<String>.filled(31, '')
      ..[4] = '1485.00'
      ..[9] = '1513.00'
      ..[10] = '5'
      ..[30] = '20261204161453';
    await http.runWithClient(
      () async {
        await tester.pumpWidget(const MaterialApp(
          home: TencentStockChartPage(symbol: symbol),
        ));
        await tester.pumpAndSettle();
        expect(find.text('买1'), findsOneWidget);
        expect(find.text('1513.00'), findsOneWidget);
        expect(find.text('2026-12-04 16:14:53'), findsNothing);
        expect(find.text('腾讯数据加载失败，暂无可展示行情'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      },
      () => MockClient((request) async {
        if (request.url.path.endsWith('/minute/query')) {
          return http.Response('Unavailable', 503);
        }
        if (request.url.path.endsWith('/day/query')) {
          return http.Response(
            jsonEncode({
              'data': {
                symbol: {
                  'qt': {symbol: quote},
                  'data': [
                    {
                      'date': '20261204',
                      'data': ['0930 1513.00 5 756500'],
                    },
                  ],
                },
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
