import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';

Future<void> _run(WidgetTester tester,
    {required bool inactive,
    required Future<void> Function() check,
    String? dailyClose = '0.165'}) async {
  final code = inactive ? 'sh900953' : 'sh900921';
  final client = MockClient((request) async {
    final path = request.url.path;
    final period = request.url.queryParameters['param']?.split(',')[1];
    final minute = {
      'date': '20261218',
      'data': inactive
          ? ['0900 0.030 0']
          : ['0930 0.163 0 0.000', '0931 0.166 1 17.00']
    };
    final fiveDay = inactive
        ? {
            'date': '20240704',
            'data': ['0930 0.030 0 0.000', '1500 0.030 0 0.000']
          }
        : minute;
    final quote = <String, Object>{
      if (path.endsWith('/query'))
        'data': path.endsWith('/day/query') ? [fiveDay] : minute,
      if (period != null && (period != 'day' || dailyClose != null))
        period: [
          if (inactive)
            ['2024-06-11', '0.029', '0.030', '0.030', '0.029', '45']
          else
            [
              '2026-12-18',
              '0.166',
              period == 'month' ? '0.17' : dailyClose,
              '0.176',
              '0.160',
              '90'
            ],
        ],
    };
    return http.Response(
        jsonEncode({
          'data': {code: quote}
        }),
        200);
  });
  await http.runWithClient(() async {
    await tester.pumpWidget(MaterialApp(
        home: TencentStockChartPage(symbol: code, autoRefreshSeconds: 60)));
    try {
      await tester.pumpAndSettle();
      await check();
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
    }
  }, () => client);
}

void main() {
  testWidgets(
      'A pre-open zero placeholder is not a live chart and old periods show full dates',
      (tester) async {
    await _run(tester, inactive: true, check: () async {
      expect(find.textContaining('暂无当日分时'), findsOneWidget);
      for (final (label, day) in [
        ('五日', '2024-07-04'),
        ('日K', '2024-06-11'),
        ('月K', '2024-06-11')
      ]) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(find.textContaining(day), findsOneWidget);
      }
    });
  });

  testWidgets(
      'An imprecise monthly close uses only a consistent same-date daily close',
      (tester) async {
    await _run(tester, inactive: false, check: () async {
      expect(find.textContaining('均价'), findsOneWidget);
      await tester.tap(find.text('月K'));
      await tester.pumpAndSettle();
      final candle = tester
          .widget<StockCandlestickChart>(
              find.bySubtype<StockCandlestickChart>())
          .data
          .single;
      expect(candle.close, 0.165);
      expect(candle.open, 0.166);
      expect(candle.volume, 90);
      expect(find.textContaining('日K收盘价'), findsOneWidget);
    });
  });

  testWidgets('Without precise confirmation the original price is labelled',
      (tester) async {
    await _run(tester, inactive: false, dailyClose: null, check: () async {
      await tester.tap(find.text('月K'));
      await tester.pumpAndSettle();
      expect(find.textContaining('精度'), findsOneWidget);
      expect(
          tester
              .widget<StockCandlestickChart>(
                  find.bySubtype<StockCandlestickChart>())
              .data
              .single
              .close,
          0.17);
    });
  });
}
