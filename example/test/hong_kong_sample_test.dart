import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';
import 'package:stock_chart_flutter_example/hong_kong_sample.dart';

void main() {
  test('Sample lookup is scoped to the captured HK listing', () {
    expect(hongKongSample('sz000001'), isNull);
    expect(hongKongSample('hk00005'), isNull);
    expect(hongKongSample('hk700')!.asks.first.shares, isNull);
    expect(hongKongSample('hk700')!.asks.first.quantityText, '10.50万');
    expect(hongKongSample('hk01211')!.bids[3].quantityText, '10.00万');
  });
  for (final (symbol, time, ask, bid, amount, last) in [
    ('hk00700', '15:02', '360.800', '357.000', '232.74', '47.57万'),
    ('hk01211', '15:01', '57.500', '56.550', '214.16', '42.91万'),
    ('hk00941', '15:03', '79.650', '78.700', '262.90', '39.10万'),
  ]) {
    testWidgets(
        '$symbol opens the marked capture and returns to native minutes',
        (tester) async {
      await http.runWithClient(() async {
        Future<void> tap(String label) async {
          await tester.tap(find.text(label));
          await tester.pumpAndSettle();
        }

        await tester.pumpWidget(MaterialApp(
            home: Center(
                child: SizedBox(
                    width: 390,
                    child: TencentStockChartPage.embedded(
                        symbol: symbol,
                        height: 457,
                        hongKongDepth: hongKongSample(symbol))))));
        await tester.pumpAndSettle();
        expect(find.text('十档'), findsNothing);
        expect(find.text('分时明细'), findsOneWidget);
        await tap('查看十档样本');
        expect(find.text('分时明细'), findsNothing);
        expect(find.text('同花顺样本 · 非实时'), findsOneWidget);
        expect(find.text('2026-12-25 $time 采集'), findsOneWidget);
        for (final name in ['卖10', '买10', ask, bid, last]) {
          expect(find.text(name).hitTestable(), findsOneWidget);
        }
        await tap('卖1');
        expect(find.text('买1'), findsOneWidget);
        expect(find.text('买10'), findsNothing);
        expect(find.text('12:01'), findsWidgets);
        await tap('成交');
        expect(find.text('单位：万股'), findsOneWidget);
        expect(find.text(amount), findsOneWidget);
        await tap('样本明细 ▴');
        expect(find.byKey(const ValueKey('trade-pie')), findsOneWidget);
        expect(find.text(amount), findsNothing);
        expect(find.text('12:08'), findsOneWidget);
        expect(find.text('查看逐笔明细'), findsNothing);
        await tap('退出样本');
        expect(find.text('分时明细'), findsOneWidget);
        expect(find.text('同花顺样本 · 非实时'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      },
          () => MockClient((request) async => http.Response(
              jsonEncode({
                'code': 0,
                'data': {
                  if (request.url.path.endsWith('/minute/query'))
                    symbol: {
                      'data': {
                        'date': '20261224',
                        'data': ['0930 17.0 100 1700', '0931 17.1 200 3410']
                      }
                    }
                }
              }),
              200)));
    });
  }
}
