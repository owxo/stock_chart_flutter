import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/src/stock_candlestick_chart.dart'
    show CandlestickChartWithPanes;
import 'package:stock_chart_flutter/stock_chart_flutter.dart';

const _shenzhen = 'sz000001';
const _shanghai = 'sh600519';
const _day = '20261225';
final _frame = find.byType(TencentStockChartPage);
final _minuteChart = find.byWidgetPredicate(
    (w) => w is CandlestickChartWithPanes && w.minutePeriod != null);

http.Response _response(Map<String, Object> data) =>
    http.Response(jsonEncode({'code': 0, 'data': data}), 200);

http.Response _bars(
  int minutes, {
  String symbol = _shenzhen,
  String quote = '140412',
  String? end,
  String close = '12.09',
  bool empty = false,
}) {
  final fields = List.filled(31, '')
    ..[2] = symbol.substring(2)
    ..[30] = '$_day$quote';
  final until = end ?? (minutes == 5 ? '1405' : '1415');
  return _response({
    symbol: {
      'm$minutes': [
        if (!empty) ...[
          ['202612241500', '12.02', '12.05', '12.06', '11.99', '400'],
          ['$_day$until', '12.08', close, '12.150', '12.07', '6638.25'],
        ],
      ],
      'qt': {symbol: fields},
    },
  });
}

// Keep each native K request unresolved until the test chooses its reply.
// The concurrent regular quote feed deliberately has a different price.
class _Periods {
  _Periods(this.tester);
  final WidgetTester tester;
  final requests = <String>[];
  final _pending = <Completer<http.Response>>[];

  Future<http.Response> send(http.Request request) async {
    final url = request.url;
    if (url.path.endsWith('/mkline')) {
      final response = Completer<http.Response>();
      requests.add(url.queryParameters['param']!);
      _pending.add(response);
      return response.future;
    }
    if (url.path.endsWith('/minute/query')) {
      final code = url.queryParameters['code']!;
      final fields = List.filled(31, '')
        ..[2] = code.substring(2)
        ..[3] = '18.41'
        ..[4] = '18.40'
        ..[30] = '${_day}093100';
      return _response({
        code: {
          'data': {
            'date': _day,
            'data': ['0930 18.40 10 18400', '0931 18.41 15 27605'],
          },
          'qt': {code: fields},
        },
      });
    }
    return _response({});
  }

  Future<void> show(String symbol) async {
    await tester.pumpWidget(MaterialApp(
      home: Center(
          child: SizedBox(
        width: 390,
        child: TencentStockChartPage.embedded(symbol: symbol),
      )),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tap(String label) async {
    await tester.tap(find.text(label));
    // pumpAndSettle would wait on the deliberately pending progress indicator.
    await tester.pump();
    await tester.pump();
  }

  Future<void> reply(int index, http.Response response) async {
    _pending[index].complete(response);
    await tester.pumpAndSettle();
  }

  CandlestickChartWithPanes get chart => tester.widget(_minuteChart);
}

Future<void> _run(
    WidgetTester tester, Future<void> Function(_Periods) check) async {
  final periods = _Periods(tester);
  await http.runWithClient(() async {
    try {
      await periods.show(_shenzhen);
      expect(periods.requests, isEmpty);
      await periods.tap('更多');
      expect(periods.requests, isEmpty);
      await check(periods);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      for (final request in periods._pending) {
        if (!request.isCompleted) request.complete(_response({}));
      }
      await tester.pump();
    }
  }, () => MockClient(periods.send));
}

void main() {
  testWidgets(
      'Native 5/15 minute prices survive late responses and menu toggles',
      (tester) async {
    await _run(tester, (periods) async {
      expect(tester.getSize(_frame), const Size(390, 517));
      for (final minutes in [120, 60, 30, 15, 5, 1]) {
        expect(find.text('$minutes分').hitTestable(), findsOneWidget);
      }
      await periods.tap('5分');
      await periods.tap('15分');
      expect(periods.requests, ['$_shenzhen,m5,,320', '$_shenzhen,m15,,320']);
      expect(_minuteChart, findsNothing);
      await periods.reply(1, _bars(15, close: '12.14'));
      expect(tester.getSize(_frame), const Size(390, 561));
      expect(periods.chart.minutePeriod, 15);
      expect(periods.chart.priceBasis, '未复权');
      expect(periods.chart.volumeUnit, '手');
      expect(periods.chart.candleDecimals, [2, 3]);
      final bar = periods.chart.data.last;
      expect(bar.time, DateTime(2026, 12, 25, 14, 15));
      expect([bar.open, bar.close, bar.high, bar.low, bar.volume],
          [12.08, 12.14, 12.15, 12.07, 6638.25]);
      expect(find.textContaining('报价 2026-12-25 14:04:12'), findsOneWidget);
      await periods.reply(0, _bars(5));
      expect(periods.chart.minutePeriod, 15);
      expect(periods.chart.data.last.close, 12.14);
      await periods.tap('更多');
      expect(find.text('5分'), findsNothing);
      expect(find.text('15分'), findsOneWidget);
      await periods.tap('15分');
      await periods.tap('5分');
      expect(periods.requests.last, '$_shenzhen,m5,,320');
      expect(_minuteChart, findsNothing);
      await periods.reply(2, _bars(5));
      expect(periods.chart.minutePeriod, 5);
      expect(periods.chart.data.last.time, DateTime(2026, 12, 25, 14, 5));
      expect(periods.chart.data.last.close, 12.09);
      await periods.tap('分时');
      await tester.pumpAndSettle();
      expect(_minuteChart, findsNothing);
      expect(tester.getSize(_frame), const Size(390, 517));
      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
      expect(periods.requests, hasLength(3));
    });
  });

  testWidgets(
      'Re-entering 5 minutes cannot revive its disposed request or 15 minute error',
      (tester) async {
    await _run(tester, (periods) async {
      await periods.tap('5分');
      await periods.tap('15分');
      await periods.tap('5分');
      expect(periods.requests,
          ['$_shenzhen,m5,,320', '$_shenzhen,m15,,320', '$_shenzhen,m5,,320']);
      await periods.reply(2, _bars(5, close: '12.14', quote: '140459'));
      await periods.reply(1, http.Response('Unavailable', 503));
      await periods.reply(0, _bars(5));
      expect(periods.chart.minutePeriod, 5);
      expect(periods.chart.data.last.close, 12.14);
      expect(find.textContaining('报价 2026-12-25 14:04:59'), findsOneWidget);
      expect(find.textContaining('失败'), findsNothing);
      await periods.tap('日K');
      await tester.pumpAndSettle();
      expect(_minuteChart, findsNothing);
      expect(find.text('5分'), findsNothing);
      expect(find.text('更多'), findsOneWidget);
      expect(tester.getSize(_frame), const Size(390, 561));
    });
  });

  testWidgets(
      'Minute polling and manual refresh share a single pending request',
      (tester) async {
    await _run(tester, (periods) async {
      await periods.tap('15分');
      await periods.reply(0, _bars(15));
      await tester.pump(const Duration(seconds: 14));
      expect(periods.requests, hasLength(1));
      await tester.pump(const Duration(seconds: 1));
      expect(periods.requests, hasLength(2));
      await periods.tap('刷新行情');
      await periods.tap('刷新行情');
      expect(periods.requests, List.filled(2, '$_shenzhen,m15,,320'));
      expect(periods.chart.data.last.close, 12.09);
      await periods.reply(1, _bars(15, quote: '140427', close: '12.10'));
      expect(periods.chart.data.last.close, 12.10);
      await tester.pump(const Duration(seconds: 15));
      expect(periods.requests, hasLength(3));
      await periods.tap('分时');
      await periods.reply(2, _bars(15, quote: '140442', close: '12.11'));
      await tester.pump(const Duration(seconds: 16));
      expect(_minuteChart, findsNothing);
      expect(periods.requests, hasLength(3));
    });
  });

  testWidgets(
      'Changing markets clears the active minute period and pending quote',
      (tester) async {
    await _run(tester, (periods) async {
      final initial = tester.state(_frame);
      await periods.tap('5分');
      await periods.show('hk00700');
      expect(tester.state(_frame), same(initial));
      expect(find.text('5分'), findsNothing);
      await periods.tap('更多');
      await tester.pumpAndSettle();
      expect(find.text('刷新行情'), findsOneWidget);
      expect(find.text('15分'), findsNothing);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await periods.show(_shanghai);
      await periods.tap('更多');
      await periods.tap('5分');
      expect(periods.requests, ['$_shenzhen,m5,,320', '$_shanghai,m5,,320']);
      await periods.reply(1, _bars(5, symbol: _shanghai, close: '12.12'));
      await periods.reply(0, _bars(5));
      expect(periods.chart.minutePeriod, 5);
      expect(periods.chart.data.last.close, 12.12);
      await periods.show('hk00700');
      expect(_minuteChart, findsNothing);
      expect(find.textContaining('报价 2026-12-25 14:04:12'), findsNothing);
    });
  });

  testWidgets(
      'Minute K distinguishes an initial error from no bars and retries in place',
      (tester) async {
    await _run(tester, (periods) async {
      await periods.tap('5分');
      await periods.reply(0, http.Response('Unavailable', 503));
      expect(_minuteChart, findsNothing);
      await periods.tap('分钟 K 加载失败，点按重试');
      await periods.reply(1, _bars(5, empty: true));
      expect(_minuteChart, findsNothing);
      await periods.tap('暂无该周期数据，点按重试');
      await periods.reply(2, _bars(5));
      expect(periods.chart.minutePeriod, 5);
      expect(periods.chart.data.last.close, 12.09);
      expect(periods.requests, List.filled(3, '$_shenzhen,m5,,320'));
      expect(find.textContaining('点按重试'), findsNothing);
    });
  });

  testWidgets(
      'Refresh protects the last bar and quotation clock against regression',
      (tester) async {
    await _run(tester, (periods) async {
      await periods.tap('15分');
      await periods.reply(0, _bars(15));
      final stale = [
        http.Response('Unavailable', 503),
        _bars(15, empty: true),
        _bars(15, quote: '135905', end: '1400', close: '12.10'),
        _bars(15, quote: '140411', close: '12.11'),
      ];
      for (final (index, response) in stale.indexed) {
        await periods.tap('刷新行情');
        await periods.reply(index + 1, response);
        expect(find.textContaining('刷新失败，保留上次行情'), findsOneWidget);
        expect(find.textContaining('报价 2026-12-25 14:04:12'), findsOneWidget);
        expect(periods.chart.data.last.close, 12.09);
      }
      await periods.tap('刷新行情');
      await periods.reply(
          stale.length + 1, _bars(15, quote: '140413', close: '12.12'));
      expect(periods.chart.data.last.close, 12.12);
      expect(find.textContaining('报价 2026-12-25 14:04:13'), findsOneWidget);
      expect(find.textContaining('刷新失败'), findsNothing);
    });
  });
}
