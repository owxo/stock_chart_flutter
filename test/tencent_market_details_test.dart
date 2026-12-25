import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/src/tencent_quote_data_source.dart';

void main() {
  test('Renumbering bj920670 does not announce a new execution', () async {
    // The two replicas on 2026-12-21 also disagree on the fourth time.
    final pages = [
      [
        '1028/14:09:52/10.34/-0.03/1/1355/S',
        '1027/14:06:01/10.37/-0.01/1/1037/B',
        '1026/14:05:07/10.38/0.00/19/19722/B',
        '1025/14:03:52/10.38/0.03/18/18684/B',
      ],
      [
        '1034/14:09:52/10.34/-0.03/1/1355/S',
        '1033/14:06:01/10.37/-0.01/1/1037/B',
        '1032/14:05:07/10.38/0.00/19/19722/B',
        '1031/14:03:55/10.38/0.03/18/18684/B',
      ],
      [
        '1029/14:11:13/10.34/0.00/10/10349/S',
        '1028/14:09:52/10.34/-0.03/1/1355/S',
      ],
    ];
    final client = MockClient(
        (_) async => _tradePageResponse(pages.removeAt(0), date: '20261221'));
    addTearDown(client.close);
    final source = TencentQuoteDataSource(client: client);
    final original = await source.fetchTrades('bj920670');
    final replica = await source.fetchTrades('bj920670');
    final next = await source.fetchTrades('bj920670');
    expect(replica.hasNewTradesSince(original), isFalse);
    expect(next.hasNewTradesSince(replica), isTrue);
    expect(replica.hasNewTradesSince(next), isFalse);
  });

  test('A repeated same-second execution must extend a known leading run',
      () async {
    const print = '14:09:52/10.34/-0.03/1/1355/S';
    final pages = [
      ['12/$print', '11/14:06:01/10.37/-0.01/1/1037/B'],
      ['13/$print', '12/$print', '11/14:06:01/10.37/-0.01/1/1037/B'],
      ['14/$print', '13/$print', '12/$print'],
    ];
    final client =
        MockClient((_) async => _tradePageResponse(pages.removeAt(0)));
    addTearDown(client.close);
    final source = TencentQuoteDataSource(client: client);
    final first = await source.fetchTrades('bj920670');
    final repeated = await source.fetchTrades('bj920670');
    expect(repeated.hasNewTradesSince(first), isTrue);
    final preview = TencentTradeBatch(
        date: first.date, trades: [first.trades.first], nextSequence: 12);
    final longer = await source.fetchTrades('bj920670');
    expect(longer.hasNewTradesSince(preview), isFalse);
  });

  test('parses latest actual prints and keeps the reported trade direction',
      () async {
    final source = TencentQuoteDataSource(client: MockClient((request) async {
      expect(request.url.host, 'web.ifzq.gtimg.cn');
      expect(request.url.path, '/appstock/app/dealinfo/getMingxiV2');
      expect(request.url.queryParameters, {
        'code': 'sh510300',
        'limit': '20',
        'direction': '1',
      });
      return http.Response(
        jsonEncode({
          'code': 0,
          'data': {
            'date': '20261204',
            'data': [
              '100/15:27:47/4.08/0.00/2/816/B',
              '99/15:24:41/4.080/0.00/1/408/S',
              '98/15:21:29/4.080/0.00/2/816/M',
              '97/15:21:11/4.080/0.00/3/1224/',
              '96/15:21:01/NaN/0.00/2/816/B',
              '95/99:21:01/4.080/0.00/2/816/B',
              'invalid',
            ],
          },
        }),
        200,
      );
    }));

    final batch = await source.fetchTrades('sh510300');

    expect(batch.date, DateTime(2026, 12, 4));
    expect(batch.trades.map((trade) => trade.time), [
      '15:27:47',
      '15:24:41',
      '15:21:29',
      '15:21:11',
    ]);
    expect(batch.trades.map((trade) => trade.side), [
      TencentTradeSide.buy,
      TencentTradeSide.sell,
      TencentTradeSide.neutral,
      TencentTradeSide.unknown,
    ]);
    expect(batch.trades.first.priceText, '4.080');
    expect(batch.trades.first.volume, 2);
    expect(batch.trades.first.sequence, 100);
  });

  test('loads older pages and reconciles consecutive prints across replicas',
      () async {
    final calls = <String?>[];
    final source = TencentQuoteDataSource(client: MockClient((request) async {
      final params = request.url.queryParameters;
      expect(params['limit'], '100');
      expect(params['direction'], '1');
      calls.add(params['id']);
      return _tradePageResponse(
        switch (params['id']) {
          null => _tradeRows(220, 121),
          '141' => _tradeRows(139, 40, sequenceOffset: 2),
          '62' => _tradeRows(60, 0),
          _ => throw StateError('Unexpected page request: ${params['id']}'),
        },
      );
    }));

    final latest = await source.fetchTrades('sz001896', limit: 100);
    expect(latest.nextSequence, 141);
    final older = await source.fetchTrades(
      'sz001896',
      limit: 100,
      throughSequence: latest.nextSequence,
    );
    final partial = latest.appendOlder(older);
    expect(partial.trades.length, 181);
    expect(partial.nextSequence, 62);
    final opening = await source.fetchTrades(
      'sz001896',
      limit: 100,
      throughSequence: partial.nextSequence,
    );
    final full = partial.appendOlder(opening);
    expect(full.trades.length, 221);
    expect(full.trades.map((trade) => trade.time).toSet(), hasLength(221));
    expect(full.trades.last.sequence, 0);
    expect(full.nextSequence, isNull);
    expect(calls, [null, '141', '62']);
  });

  test('advances a truncated page only after five verified matches', () async {
    final source = TencentQuoteDataSource(client: MockClient((request) async {
      final cursor = request.url.queryParameters['id'];
      return _tradePageResponse(switch (cursor) {
        null => _tradeRows(149, 144),
        '148' => _tradeRows(148, 50),
        '147' => _tradeRows(147, 50),
        _ => throw StateError('Unexpected page request: $cursor'),
      });
    }));

    final initial = await source.fetchTrades('sh600519', limit: 100);
    expect(initial.nextSequence, 148);
    final older = await source.fetchTrades('sh600519',
        limit: 100, throughSequence: initial.nextSequence);
    final merged = initial.appendOlder(older);
    expect(merged.trades.map((row) => row.sequence),
        List.generate(100, (i) => 149 - i));
    expect(merged.nextSequence, 70);
    final tooFew =
        await source.fetchTrades('sh600519', limit: 100, throughSequence: 147);
    expect(() => initial.appendOlder(tooFew), throwsFormatException);
  });

  test('keeps all five matching prints when the first page is truncated',
      () async {
    final source = TencentQuoteDataSource(client: MockClient((request) async {
      final cursor = request.url.queryParameters['id'];
      return _tradePageResponse(
        cursor == null
            ? _tradeRows(200, 196)
            : _tradeRows(int.parse(cursor), 101),
      );
    }));

    final initial = await source.fetchTrades('sh688256', limit: 100);
    expect(initial.nextSequence, 200);
    final older = await source.fetchTrades('sh688256',
        limit: 100, throughSequence: initial.nextSequence);
    final merged = initial.appendOlder(older);
    expect(merged.trades.map((trade) => trade.sequence),
        List.generate(100, (i) => 200 - i));
    expect(merged.nextSequence, 121);
    expect(() => initial.appendOlder(initial), throwsFormatException);
  });

  test('a shorter preview can only be replaced with its exact extension',
      () async {
    var corruptNextPage = true;
    final source = TencentQuoteDataSource(client: MockClient((request) async {
      final cursor = request.url.queryParameters['id'];
      final rows = switch (cursor) {
        null => _tradeRows(7, 5),
        '7' => _tradeRows(7, 0),
        _ => throw StateError('Unexpected page request: $cursor'),
      };
      if (cursor != null && corruptNextPage) {
        rows[1] = rows[1].replaceFirst('10.05', '10.06');
        corruptNextPage = false;
      }
      return _tradePageResponse(rows);
    }));

    final initial = await source.fetchTrades('sh600519', limit: 100);
    expect(initial.nextSequence, 7);
    final invalid = await source.fetchTrades('sh600519',
        limit: 100, throughSequence: initial.nextSequence);
    expect(() => initial.appendOlder(invalid), throwsFormatException);
    final full = await source.fetchTrades('sh600519',
        limit: 100, throughSequence: initial.nextSequence);
    final replaced = initial.appendOlder(full);
    expect(replaced.trades.map((trade) => trade.sequence),
        List.generate(8, (i) => 7 - i));
    expect(replaced.nextSequence, isNull);
  });

  test('refuses to join a different session or unverified overlap', () async {
    final source = TencentQuoteDataSource(client: MockClient((request) async {
      final cursor = request.url.queryParameters['id'];
      return switch (cursor) {
        null => _tradePageResponse(_tradeRows(220, 121)),
        '141' => _tradePageResponse(_tradeRows(141, 42), date: '20261207'),
        '120' => _tradePageResponse(_tradeRows(120, 21)),
        _ => throw StateError('Unexpected page request: $cursor'),
      };
    }));

    final latest = await source.fetchTrades('sh600519', limit: 100);
    final nextSession = await source.fetchTrades(
      'sh600519',
      limit: 100,
      throughSequence: 141,
    );
    final unmatched = await source.fetchTrades(
      'sh600519',
      limit: 100,
      throughSequence: 120,
    );

    expect(() => latest.appendOlder(nextSession), throwsFormatException);
    expect(() => latest.appendOlder(unmatched), throwsFormatException);
    expect(latest.trades, hasLength(100));
  });

  test('uses the actual quoted depth without filling unavailable levels',
      () async {
    final fields = List<String>.filled(49, '')
      ..[4] = '4.129'
      ..[9] = '4.08'
      ..[10] = '29227'
      ..[11] = '0.000'
      ..[12] = '0'
      ..[13] = '4.078'
      ..[14] = '2274'
      ..[19] = '4.081'
      ..[20] = '13577'
      ..[27] = '4.085'
      ..[28] = '3471'
      ..[30] = '20261204161453'
      ..[47] = '4.542'
      ..[48] = '-1';
    final source = TencentQuoteDataSource(client: MockClient((request) async {
      expect(request.url.path, '/appstock/app/minute/query');
      return http.Response(
        jsonEncode({
          'code': 0,
          'data': {
            'sh510300': {
              'qt': {'sh510300': fields},
              'data': {
                'date': '20261204',
                'data': ['0930 4.080 26 10608.00'],
              },
            },
          },
        }),
        200,
      );
    }));

    final quote = await source.fetchMinuteQuote('sh510300');
    final orderBook = quote.orderBook!;

    expect(orderBook.quoteTime, DateTime(2026, 12, 4, 16, 14, 53));
    expect(orderBook.previousClose, 4.129);
    expect(orderBook.buys.map((level) => level.level), [1, 3]);
    expect(orderBook.buys.map((level) => level.priceText), ['4.080', '4.078']);
    expect(orderBook.buys.map((level) => level.volume), [29227, 2274]);
    expect(orderBook.sells.map((level) => level.level), [1, 5]);
    expect(orderBook.sells.map((level) => level.priceText), ['4.081', '4.085']);
    expect(orderBook.sells.map((level) => level.volume), [13577, 3471]);
  });
}

List<String> _tradeRows(int newest, int oldest, {int sequenceOffset = 0}) {
  return [
    for (var index = newest; index >= oldest; index--)
      '${index + sequenceOffset}/'
          '${DateTime(2026, 12, 4, 15, 0, index).toIso8601String().substring(11, 19)}'
          '/10.05/0.00/5/5025/B',
  ];
}

http.Response _tradePageResponse(List<String> rows,
    {String date = '20261204'}) {
  return http.Response(
    jsonEncode({
      'code': 0,
      'data': {'date': date, 'data': rows},
    }),
    200,
  );
}
