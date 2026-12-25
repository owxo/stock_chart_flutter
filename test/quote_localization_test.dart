import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';

Future<http.Response> _respond(http.Request request) async {
  final symbol = request.url.queryParameters['code'];
  if (symbol == null || !request.url.path.endsWith('/minute/query')) {
    return http.Response('{"code":0,"data":{}}', 200);
  }
  final fields = List.filled(83, '')
    ..[1] = symbol == 'sz000001' ? '平安银行' : 'Toyota'
    ..[2] = symbol.substring(2)
    ..[3] = '12.06'
    ..[4] = '12.06'
    ..[5] = '12.05'
    ..[6] = '800925'
    ..[30] = '20261225150000'
    ..[33] = '12.13'
    ..[34] = '12.01'
    ..[45] = '2340.33'
    ..[61] = 'GP-A'
    ..[82] = 'CNY';
  return http.Response(
      jsonEncode({
        'code': 0,
        'data': {
          symbol: {
            'qt': {symbol: fields}
          }
        }
      }),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'});
}

void main() {
  testWidgets('Changing locale updates the open panel without reloading it',
      (tester) async {
    var calls = 0;
    Future<QuoteFundamentals?> load(
        String symbol, DateTime day, double last) async {
      calls++;
      return const QuoteFundamentals(bookValuePerShare: 24.56);
    }

    Future<void> show(Locale? locale) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: TencentStockChartPage.embedded(
              locale: locale,
              symbol: 'sz000001',
              showQuoteHeader: true,
              loadQuoteFundamentals: load,
              autoRefreshSeconds: 0,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    await http.runWithClient(() async {
      try {
        await show(null);
        expect(find.text('2340.3亿'), findsOneWidget);
        await tester.tap(find.byType(StockQuoteHeader));
        await tester.pumpAndSettle();
        expect(find.text('行情数据'), findsOneWidget);
        await show(const Locale('en', 'GB'));
        expect(find.text('Quote details'), findsOneWidget);
        expect(find.text('234.03B'), findsNWidgets(2));
        expect(find.text('24.56'), findsOneWidget);
        expect(find.text('平安银行'), findsOneWidget);
        expect(find.text('涨停'), findsNothing);
        await tester.tap(find.text('Free float'));
        await tester.pumpAndSettle();
        expect(
            find.textContaining('Exclusions vary by provider'), findsOneWidget);
        await tester.tap(find.text('Got it'));
        await tester.pumpAndSettle();
        await show(const Locale('zh', 'TW'));
        expect(find.text('行情數據'), findsOneWidget);
        expect(find.text('2340.3億'), findsNWidgets(2));
        expect(find.text('平安银行'), findsOneWidget);
        expect(calls, 1);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
      }
    }, () => MockClient(_respond));
  });

  testWidgets('Single-session overview keeps the original timestamp and unit',
      (tester) async {
    await http.runWithClient(() async {
      try {
        await tester.pumpWidget(const MaterialApp(
          home: TencentStockChartPage(
              symbol: 'jp7203', locale: Locale('en'), autoRefreshSeconds: 0),
        ));
        await tester.pumpAndSettle();
        expect(find.textContaining('2026-12-25 15:00:00'), findsOneWidget);
        expect(find.text('Price unit'), findsOneWidget);
        expect(find.text('JPY'), findsOneWidget);
        expect(find.text('Volume (shares)'), findsOneWidget);
        expect(
            find.textContaining('did not specify a time zone'), findsOneWidget);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
      }
    }, () => MockClient(_respond));
  });
}
