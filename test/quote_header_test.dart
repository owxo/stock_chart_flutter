import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';

// Relevant minute/qt fields from the Dec 25 close, before extended prints.
Future<http.Response> _respond(http.Request request) async {
  final data = <String, Object>{};
  final symbol = request.url.queryParameters['code'];
  if (request.url.path.endsWith('/minute/query') && symbol != null) {
    final fields = List.filled(83, '')
      ..[2] = symbol.substring(2)
      ..[30] = '20261225150000';
    if (symbol == 'sz000001') {
      fields[1] = '平安银行';
      fields[3] = fields[4] = '12.06';
      fields[5] = '12.05';
      fields[6] = fields[36] = '800925';
      fields[31] = fields[32] = '0.00';
      fields[33] = '12.13';
      fields[34] = '12.01';
      fields[35] = '12.06/800925/968212327';
      fields[37] = '96821';
      fields[38] = '0.41';
      fields[39] = '5.38';
      fields[43] = '1.00';
      fields[44] = '2340.33';
      fields[45] = '2340.35';
      fields[47] = '13.27';
      fields[48] = '10.85';
      fields[49] = '0.63';
      fields[57] = '96821.2327';
      fields[61] = 'GP-A';
      fields[82] = 'CNY';
    } else if (symbol == 'hk00700') {
      fields[3] = '359.000';
      fields[4] = '360.600';
      fields[5] = '356.800';
      fields[33] = '361.600';
      fields[34] = '355.800';
    } else if (symbol == 'sh510300') {
      fields[3] = '3.978';
      fields[4] = '4.006';
      fields[61] = 'ETF';
      fields[77] = '-0.11';
      fields[78] = '3.9823';
    } else if (symbol == 'sh113052') {
      fields[1] = '兴业转债';
      fields[3] = '110.702';
      fields[4] = '110.544';
      fields[5] = '110.545';
      fields[61] = 'ZQ-KZZ';
    }
    data[symbol] = {
      'data': {
        'date': '20261225',
        'data': ['0930 ${fields[5]} 10 12050', '0931 ${fields[3]} 20 24110']
      },
      'qt': {symbol: fields},
    };
  }
  return http.Response(jsonEncode({'code': 0, 'data': data}), 200,
      headers: {'content-type': 'application/json; charset=utf-8'});
}

void main() {
  final header = find.byType(StockQuoteHeader);
  final gap = find.byWidget(StockQuoteHeader.separator);
  final page = find.byType(TencentStockChartPage);
  Future<void> mount(WidgetTester tester,
      {String symbol = 'sz000001',
      bool show = true,
      QuoteFundamentalsLoader? loader,
      double? height,
      double width = 390,
      bool embedded = true}) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: SizedBox(
              width: width,
              child: embedded
                  ? TencentStockChartPage.embedded(
                      symbol: symbol,
                      showQuoteHeader: show,
                      height: height,
                      loadQuoteFundamentals: loader)
                  : TencentStockChartPage(
                      symbol: symbol, showQuoteHeader: show))),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> run(WidgetTester tester, Future<void> Function() verify) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await http.runWithClient(() async {
      try {
        await verify();
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
      }
    }, () => MockClient(_respond));
  }

  testWidgets(
      'Header is opt-in and changing it preserves the selected period',
      (tester) => run(tester, () async {
            expect(const TencentStockChartPage().showQuoteHeader, isFalse);
            expect(const TencentStockChartPage.embedded().showQuoteHeader,
                isFalse);
            await mount(tester, show: false);
            expect(header, findsNothing);
            expect(gap, findsNothing);
            expect(tester.getSize(page).height, 517);
            await tester.tap(find.text('日K'));
            await tester.pumpAndSettle();
            final dayTab = tester.getTopLeft(find.text('日K'));
            expect(tester.getSize(page).height, 561);
            await mount(tester);
            expect(tester.getRect(header), const Rect.fromLTWH(0, 0, 390, 70));
            expect(tester.getRect(gap), const Rect.fromLTWH(0, 70, 390, 4));
            expect(
                tester.widget<ColoredBox>(gap).color, const Color(0xfff5f5f5));
            expect(tester.getSize(page).height, 635);
            expect(tester.getTopLeft(find.text('日K')).dy,
                closeTo(dayTab.dy + 74, .01));
            await tester.tap(header);
            await tester.pumpAndSettle();
            expect(find.text('行情数据'), findsOneWidget);
            expect(find.text('13.27'), findsOneWidget);
            await mount(tester, show: false);
            expect(find.text('行情数据'), findsNothing);
            expect(gap, findsNothing);
            expect(tester.getSize(page).height, 561);
            expect(tester.getTopLeft(find.text('日K')), dayTab);
            await mount(tester, height: 480);
            expect(tester.getSize(page).height, 554);
            expect(find.text('行情数据'), findsNothing);
            await tester.tap(find.text('五日'));
            await tester.pumpAndSettle();
            expect(tester.getSize(page).height, 554);
          }));

  testWidgets(
      'Daily quote and two close paths preserve the underlying chart',
      (tester) => run(tester, () async {
            await mount(tester);
            final q = tester.widget<StockQuoteHeader>(header);
            expect([q.price, q.change, q.percent], ['12.06', '0.00', '0.00%']);
            expect(q.fields.map((e) => e.value), [
              '12.13',
              '12.01',
              '12.05',
              '2340.4亿',
              '2340.3亿',
              '5.38',
              '0.63',
              '0.41%',
              '9.68亿'
            ]);
            expect(q.fields.first.direction, isPositive);
            expect(q.fields[1].direction, isNegative);
            final tabs = tester.getRect(find.byType(TabBarView));
            for (final backdrop in [false, true]) {
              await tester.tap(header);
              await tester.pumpAndSettle();
              expect(find.text('行情数据'), findsOneWidget);
              if (backdrop) {
                await tester.tapAt(const Offset(180, 525));
              } else {
                await tester.tap(header);
              }
              await tester.pumpAndSettle();
              expect(find.text('行情数据'), findsNothing);
              expect(tester.getRect(find.byType(TabBarView)), tabs);
            }
            await tester.tap(find.text('五日'));
            await tester.pumpAndSettle();
            expect(tester.widget<StockQuoteHeader>(header).price, '12.06');
            expect(tester.getSize(page).height, 519);
          }));

  testWidgets(
      'Quote pairs retain their columns, hide source and time, and explain metrics',
      (tester) => run(tester, () async {
            var calls = 0;
            Future<QuoteFundamentals?> fetch(
                String symbol, DateTime day, double last) async {
              calls++;
              expect(symbol, 'sz000001');
              expect(day, DateTime(2026, 12, 25));
              expect(last, 12.06);
              return QuoteFundamentals(
                  salesRatioTtm: 1.748,
                  bookValuePerShare: 24.5646,
                  earningsPerShareTtm: 2.24055,
                  weightedRoePercent: 8.07,
                  reportDate: DateTime(2026, 9, 30));
            }

            await mount(tester, loader: fetch);
            expect(calls, 0);
            await tester.tap(header);
            await tester.pumpAndSettle();
            expect(calls, 1);
            expect(find.textContaining('腾讯行情'), findsNothing);
            expect(find.textContaining('2026-12-25 15:00'), findsNothing);
            for (final field in [
              '涨停',
              '跌停',
              '每股收益',
              '2.24',
              '24.56',
              '8.07',
              '1.75',
              '自由流通股'
            ]) {
              expect(find.text(field), findsOneWidget);
            }
            final up = tester.getCenter(find.text('涨停'));
            expect(tester.getCenter(find.text('均价')).dy, closeTo(up.dy, 0.1));
            expect(tester.getCenter(find.text('跌停')).dy - up.dy, 24);
            expect(tester.getCenter(find.text('流通股')).dy,
                closeTo(tester.getCenter(find.text('每股收益')).dy, 0.2));
            await tester.tap(find.text('自由流通股'));
            await tester.pumpAndSettle();
            expect(find.text('我知道了'), findsOneWidget);
            await tester.tap(find.text('我知道了'));
            await tester.pumpAndSettle();
            expect(find.text('行情数据'), findsOneWidget);
            expect(calls, 1);
            await tester.tap(header);
            await tester.pumpAndSettle();
            expect(find.text('行情数据'), findsNothing);
          }));

  testWidgets(
      'Convertible terms distinguish issued and outstanding principal',
      (tester) => run(tester, () async {
            await mount(tester,
                symbol: 'sh113052',
                loader: (_, __, ___) async => const QuoteFundamentals(
                    convertibleBond: ConvertibleBondInfo(
                        stockName: '兴业银行',
                        stockCode: '601166',
                        market: '上交所',
                        issueAmount: 50000000000,
                        remainingAmount: 41351758400,
                        conversionPrice: 20.13)));
            await tester.tap(header);
            await tester.pumpAndSettle();
            expect(find.text('兴业银行'), findsOneWidget);
            expect(find.text('20.130'), findsOneWidget);
            expect(find.text('剩余规模'), findsOneWidget);
            expect(tester.getCenter(find.text('500.00亿')).dy,
                tester.getCenter(find.text('413.52亿')).dy);
            expect(find.text('每股净资产'), findsNothing);
          }));

  testWidgets(
      'A delayed supplement is discarded on a symbol change',
      (tester) => run(tester, () async {
            final response = Completer<QuoteFundamentals?>();
            await mount(tester, loader: (_, __, ___) => response.future);
            await tester.tap(header);
            await tester.pumpAndSettle();
            expect(find.text('行情数据'), findsOneWidget);
            await mount(tester, symbol: 'hk00700', width: 320);
            await tester.tap(header);
            await tester.pumpAndSettle();
            response
                .complete(const QuoteFundamentals(bookValuePerShare: 24.56));
            await tester.pumpAndSettle();
            expect(find.text('24.56'), findsNothing);
            expect(find.text('每股净资产'), findsNothing);
            expect(find.text('行情数据'), findsOneWidget);
            expect(find.textContaining('腾讯行情'), findsNothing);
          }));

  testWidgets(
      'A failed financial lookup leaves a narrow panel scrollable',
      (tester) => run(tester, () async {
            await mount(tester,
                width: 320,
                height: 320,
                loader: (_, __, ___) async => throw StateError('unavailable'));
            await tester.tap(header);
            await tester.pumpAndSettle();
            expect(find.text('13.27'), findsOneWidget);
            await tester.dragFrom(
                const Offset(125, 326), const Offset(0, -240));
            await tester.pumpAndSettle();
            expect(find.text('证券简称').hitTestable(), findsOneWidget);
            await tester.tap(header);
            await tester.pumpAndSettle();
            expect(find.text('行情数据'), findsNothing);
          }));

  testWidgets(
      'Switching listings clears open details and old quote values',
      (tester) => run(tester, () async {
            await mount(tester);
            await tester.tap(header);
            await tester.pumpAndSettle();
            await mount(tester, symbol: 'hk00700', width: 320);
            expect(find.text('行情数据'), findsNothing);
            final hk = tester.widget<StockQuoteHeader>(header);
            expect([hk.price, hk.change, hk.percent],
                ['359.000', '-1.600', '-0.44%']);
            expect(hk.fields.last.value, '--');
            await mount(tester, symbol: 'sh510300');
            final fund = tester.widget<StockQuoteHeader>(header);
            expect(fund.price, '3.978');
            expect(fund.fields[4].value, '-0.11%');
            await mount(tester, symbol: 'sh000001');
            final index = tester.widget<StockQuoteHeader>(header);
            expect(index.price, '--');
            expect(index.fields.length, 6);
            expect(index.onTap, isNull);
            await mount(tester, symbol: '');
            expect(header, findsNothing);
            expect(gap, findsNothing);
          }));

  testWidgets(
      'Standalone page can opt into compact quotes',
      (tester) => run(tester, () async {
            await mount(tester, embedded: false);
            expect(gap, findsOneWidget);
            expect(tester.widget<StockQuoteHeader>(header).price, '12.06');
            await tester.tap(header);
            await tester.pumpAndSettle();
            expect(find.text('行情数据'), findsOneWidget);
            await mount(tester, embedded: false, show: false);
            expect(header, findsNothing);
            expect(gap, findsNothing);
          }));
}
