import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';

const _symbol = 'sz000001';
final _session = DateTime(2026, 12, 25);
final _quote = TencentSnapshot(
    name: '',
    code: '000001',
    last: 12.06,
    time: DateTime(2026, 12, 25, 15, 5),
    currency: '',
    decimals: 2,
    delayed: false,
    open: 12.05,
    high: 12.13,
    low: 12.01,
    volume: 1000);
const _rows = [
  '09:15:00,12.08,111,0,4',
  '09:25:00,12.05,20,1,2',
  '09:30:03,12.13,600,30,2',
  '10:00:06,12.12,200,3,4',
  '13:02:03,12.01,100,2,1',
  '14:57:00,12.05,25,1,1',
  '15:00:00,12.06,55,4,2',
  '15:05:00,12.06,1,1,2',
];
http.Response _payload(
        {List<String> rows = _rows, int market = 0, int full = 1}) =>
    http.Response(
        jsonEncode({
          'rc': 0,
          'full': full,
          'data': {
            'market': market,
            'code': '000001',
            'decimal': 2,
            'prePrice': 12.06,
            'details': rows,
          }
        }),
        200);

// IDs represent provider groups, each of which may contain several trades.
final _tape = [
  '0/09:25:00/12.05/0/100/120500/S',
  '1/09:30:00/12.13/0/100/121300/B',
  for (int i = 2; i <= 96; i++)
    '$i/10:${(i ~/ 60).toString().padLeft(2, "0")}:${(i % 60).toString().padLeft(2, "0")}/12.06/0/5/6030/B',
  '97/13:00:06/12.03/0/100/120300/S',
  '98/14:57:00/12.05/0/125/150625/S',
  '99/15:00:01/12.06/0/100/120600/M',
  '100/15:05:00/12.06/0/5/6030/B'
];
const _amount = 120500 + 121300 + 95 * 6030 + 120300 + 150625 + 120600;
http.Response _page(List<String> rows, {String date = '20261225'}) =>
    http.Response(
        jsonEncode({
          'code': 0,
          'data': {'date': date, 'data': rows}
        }),
        200);

void main() {
  test('Only dated post-close domestic stock records qualify', () {
    expect(canCompareDayPrints(_symbol, _quote, 12.06, _session), isTrue);
    expect(canCompareDayPrints(_symbol, _quote, null, _session), isFalse);
    expect(canCompareDayPrints(_symbol, _quote, 12.06, DateTime(2026, 12, 24)),
        isFalse);
    for (final code in [
      'sz000002',
      'hk00001',
      'sh000001',
      'sh510300',
      'sh113052'
    ]) {
      expect(canCompareDayPrints(code, _quote, 12.06, _session), isFalse);
    }
  });

  test(
      'Uses a single response, rejects crossed identities, gaps and incompatible totals',
      () async {
    int count = 0;
    var response = _payload();
    final client = TencentQuoteDataSource(client: MockClient((request) async {
      count++;
      expect(request.url.host, 'push2.eastmoney.com');
      expect(request.url.path, '/api/qt/stock/details/get');
      expect(request.url.queryParameters['secid'], '0.000001');
      return response;
    }));
    addTearDown(client.close);
    Future<DailyPrintSummary> load() => client.fetchDayPrints(_symbol,
        quote: _quote, session: _session, previousClose: 12.06);
    final result = await load();
    expect(count, 1);
    expect(result.volume, 1000);
    expect(result.difference, 0);
    expect(result.excluded, 2);
    expect(result.auction, 2);
    expect(result.rows.map((r) => r.side), [
      TencentTradeSide.unknown,
      TencentTradeSide.buy,
      TencentTradeSide.neutral,
      TencentTradeSide.sell,
      TencentTradeSide.sell,
      TencentTradeSide.unknown
    ]);
    response = _payload(rows: [..._rows]..[4] = '13:02:03,12.03,100,2,1');
    final insideRange = await load();
    expect(insideRange.label, '东财分组');
    expect(insideRange.rangeNotice, '未覆盖最低价');
    for (final bad in [
      _payload(market: 1),
      _payload(full: 0),
      _payload(rows: _rows.reversed.toList()),
      _payload(rows: _rows.skip(2).toList()),
      _payload(rows: _rows.take(6).toList()),
      _payload(rows: [..._rows]..removeAt(3)),
      _payload(rows: [..._rows]..[2] = '09:30:03,12.10,600,30,2'),
      _payload(rows: [..._rows]..[4] = '13:02:03,12.00,100,2,1'),
      _payload(rows: [..._rows]..[2] = '09:30:03,12.13,-1,30,2'),
    ]) {
      response = bad;
      final before = count;
      await expectLater(load(), throwsFormatException);
      expect(count, before + 1);
    }
  });

  test(
      'Tencent checks all IDs and exact regular-session yuan while exposing uncovered extremes',
      () async {
    int requests = 0;
    final first = _tape.reversed.take(100).toList();
    var response = _page(first);
    var last = _page([_tape.first]);
    final progress = <(int, int)>[];
    final client = TencentQuoteDataSource(client: MockClient((request) async {
      requests++;
      final query = request.url.queryParameters;
      expect(query['limit'], '100');
      expect(query['direction'], '1');
      if (!query.containsKey('id')) return response;
      expect(query['id'], '0');
      return last;
    }));
    addTearDown(client.close);
    Future<DailyPrintSummary> load({int amount = _amount}) =>
        client.fetchTencentDayPrints(_symbol,
            quote: _quote,
            previousClose: 12.06,
            session: _session,
            closingAmount: amount,
            cancelled: () => false,
            progress: (n, total) => progress.add((n, total)));
    final result = await load();
    expect(result.tencentAmount, _amount);
    expect(result.excluded, 1);
    expect(result.auction, 2);
    expect(result.volume, 1000);
    expect(result.rows.length, 100);
    expect(result.rangeNotice, '未覆盖最低价');
    expect(result.rangeDetail, contains('12.03'));
    expect(result.rows.first.side, TencentTradeSide.unknown);
    expect(result.rows.last.side, TencentTradeSide.unknown);
    expect(progress, [(1, 2), (2, 2)]);
    expect(requests, 2);
    await expectLater(load(amount: _amount + 1), throwsFormatException);
    last = _page([_tape.first], date: '20261224');
    await expectLater(load(), throwsFormatException);
    last = _page([_tape.first.replaceFirst('/100/', '/110/')]);
    await expectLater(load(), throwsFormatException);
    last = _page([_tape.first.replaceFirst('12.05', '12.04')]);
    await expectLater(load(), throwsFormatException);
    last = _page([_tape.first]);
    for (final bad in [
      [...first]..removeAt(5),
      [...first]..[3] = first[4],
      [...first]..[3] = 'bad',
      [...first]..[3] = first[3].replaceFirst('12.03', '12.00'),
      [...first]..[1] = first[1].replaceFirst('12.06', '12.05'),
      [first.first.replaceFirst('100/', '5500/')],
    ]) {
      response = _page(bad);
      await expectLater(load(), throwsFormatException);
    }
  });

  testWidgets(
      'Tencent paging is opt-in, cancellable and stops when leaving the tab',
      (tester) async {
    int pages = 0;
    final fields = List.filled(36, '')
      ..[2] = '000001'
      ..[3] = '12.06'
      ..[4] = '12.06'
      ..[5] = '12.05'
      ..[6] = '1000'
      ..[30] = '20261225150501'
      ..[33] = '12.13'
      ..[34] = '12.01'
      ..[35] = '12.06/1000/$_amount';
    Future<http.Response> respond(http.Request req) async {
      if (req.url.path.endsWith('/getMingxiV2')) {
        final params = req.url.queryParameters;
        if (params['limit'] == '100') {
          pages++;
          return _page(params['id'] == '0'
              ? [_tape.first]
              : _tape.reversed.take(100).toList());
        }
        return _page(_tape.reversed.take(2).toList());
      }
      return http.Response(
          jsonEncode({
            'code': 0,
            'data': {
              if (req.url.path.endsWith('/minute/query'))
                _symbol: {
                  'data': {
                    'date': '20261225',
                    'data': ['0930 12.05 20 24100', '1500 12.06 1000 $_amount']
                  },
                  'qt': {_symbol: fields}
                }
            }
          }),
          200);
    }

    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump();
    }

    await http.runWithClient(() async {
      try {
        await tester.pumpWidget(const MaterialApp(
            home: Center(
                child: SizedBox(
                    width: 390,
                    child: TencentStockChartPage.embedded(symbol: _symbol)))));
        await tester.pumpAndSettle();
        await tap('成交');
        expect(pages, 0);
        expect(find.text('东财当日分笔'), findsOneWidget);
        await tap('腾讯当日分笔');
        expect(find.text('腾讯 1/2 页'), findsOneWidget);
        await tap('取消加载');
        await tester.pump(const Duration(milliseconds: 300));
        expect(pages, 1);
        await tap('腾讯当日分笔');
        await tap('五档');
        await tester.pump(const Duration(milliseconds: 300));
        expect(pages, 2);
        await tap('成交');
        await tap('腾讯当日分笔');
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(pages, 4);
        expect(find.text('未覆盖最低价'), findsOneWidget);
        await tap('腾讯分组 100 条');
        await tester.pumpAndSettle();
        expect(find.textContaining('成交额 $_amount 元'), findsOneWidget);
        expect(find.textContaining('12.03–12.13'), findsOneWidget);
        await tester.tap(find.byTooltip('关闭'));
        await tester.pumpAndSettle();
        await tap('返回近期分笔');
        await tap('腾讯当日分笔');
        expect(pages, 4);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
      }
    }, () => MockClient(respond));
  });

  testWidgets(
      'Daily comparison is opt-in, handles failure and switches back without refetching',
      (tester) async {
    int daily = 0;
    final pending = Completer<http.Response>();
    Future<http.Response> respond(http.Request req) async {
      if (req.url.path.endsWith('/details/get')) {
        daily++;
        if (daily == 1) return http.Response('Offline', 503);
        return pending.future;
      }
      final fields = List.filled(35, '')
        ..[2] = '000001'
        ..[3] = '12.06'
        ..[4] = '12.06'
        ..[5] = '12.05'
        ..[6] = '1000'
        ..[30] = '20261225150501'
        ..[33] = '12.13'
        ..[34] = '12.01';
      final data = <String, Object>{
        if (req.url.path.endsWith('/minute/query'))
          _symbol: {
            'data': {
              'date': '20261225',
              'data': ['0930 12.05 20 24100', '1500 12.06 1000 1206000']
            },
            'qt': {_symbol: fields}
          },
        if (req.url.path.endsWith('/getMingxiV2')) ...{
          'date': '20261225',
          'data': [
            '2/15:00:01/12.06/0.01/55/66330/M',
            '1/14:57:00/12.05/-0.01/25/30125/S'
          ]
        },
      };
      return http.Response(jsonEncode({'code': 0, 'data': data}), 200);
    }

    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await http.runWithClient(() async {
      try {
        await tester.pumpWidget(const MaterialApp(
            home: Center(
                child: SizedBox(
                    width: 390,
                    child: TencentStockChartPage.embedded(symbol: _symbol)))));
        await tester.pumpAndSettle();
        await tap('成交');
        expect(find.text('近期 2 笔'), findsOneWidget);
        expect(daily, 0);
        await tap('当日分笔');
        expect(find.text('东财暂不可用'), findsOneWidget);
        expect(find.text('近期 2 笔'), findsOneWidget);
        await tap('重试当日分笔');
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
        expect(daily, 2);
        expect(find.text('核对当日分笔…'), findsOneWidget);
        pending.complete(_payload());
        await tester.pumpAndSettle();
        expect(find.text('2026-12-25 · 09:25–15:00'), findsOneWidget);
        expect(find.text('东财 6 条'), findsOneWidget);
        expect(find.text('600'), findsOneWidget);
        expect(find.text('100'), findsOneWidget);
        await tap('方向');
        expect(find.text('125'), findsOneWidget);
        expect(find.text('75'), findsOneWidget);
        await tap('东财 6 条');
        expect(find.textContaining('东方财富分笔'), findsOneWidget);
        expect(find.textContaining('无法排除缺笔'), findsOneWidget);
        await tester.tap(find.byTooltip('关闭'));
        await tester.pumpAndSettle();
        await tap('返回近期分笔');
        expect(find.text('近期 2 笔'), findsOneWidget);
        await tap('当日分笔');
        expect(find.text('东财 6 条'), findsOneWidget);
        expect(daily, 2);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
      }
    }, () => MockClient(respond));
  });
}
