import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';

// Exercise the example's actual reload button without a circular dev dependency.
// ignore: avoid_relative_lib_imports
import '../example/lib/main.dart';

const _symbol = 'sh600519';

String _feed(Uri uri) => switch (uri.path) {
      '/appstock/app/minute/query' => 'minute',
      '/appstock/app/day/query' => 'fiveDay',
      '/appstock/app/dealinfo/getMingxiV2' => 'trades',
      '/ifzqgtimg/appstock/app/newfqkline/get' =>
        uri.queryParameters['param']!.split(',')[1],
      _ => throw StateError('Unexpected request $uri'),
    };

http.Response _success(String feed, {int close = 1512}) {
  const day = {
    'date': '20261218',
    'data': ['0930 1512.00 10 1512000.00'],
  };
  final data = switch (feed) {
    'minute' || 'fiveDay' => {
        _symbol: {
          'data': feed == 'minute' ? day : [day]
        },
      },
    'trades' => {
        'date': '20261218',
        'data': ['20/09:30:05/1512.00/0.01/2/302400/B'],
      },
    _ => {
        _symbol: {
          feed: [
            ['2026-12-18', 1510, close, 1513, 1500, 20],
          ],
        },
      },
  };
  return http.Response(jsonEncode({'code': 0, 'data': data}), 200);
}

Future<void> _withExample(
  WidgetTester tester,
  Future<http.Response> Function(String feed) respond,
  Future<void> Function() verify,
) async {
  await http.runWithClient(
    () async {
      await tester.pumpWidget(const ExampleApp(initialSymbol: _symbol));
      try {
        await verify();
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
    () => MockClient((request) => respond(_feed(request.url))),
  );
}

double _visibleClose(WidgetTester tester) => tester
    .widget<StockCandlestickChart>(find.bySubtype<StockCandlestickChart>())
    .data
    .single
    .close;

void main() {
  testWidgets('An old candle request cannot overwrite a rollover reload',
      (tester) async {
    final late = Completer<http.Response>();
    var days = 0;
    var tomorrow = false;
    await _withExample(tester, (feed) async {
      if (feed == 'day' && ++days == 1) return late.future;
      final response = _success(feed);
      if (!tomorrow) return response;
      return http.Response(
          response.body
              .replaceAll('20261218', '20261221')
              .replaceAll('2026-12-18', '2026-12-21'),
          200);
    }, () async {
      await tester.pumpAndSettle();
      tomorrow = true;
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(days, 2);
      await tester.tap(find.text('日K'));
      await tester.pumpAndSettle();
      expect(_visibleClose(tester), 1512);
      late.complete(_success('day', close: 1501));
      await tester.pumpAndSettle();
      expect(_visibleClose(tester), 1512);
    });
  });

  testWidgets('Failed reload keeps prior monthly prices and labels their date',
      (tester) async {
    var fail = false;
    await _withExample(tester, (feed) async {
      if (feed == 'month' && fail) return http.Response('Unavailable', 503);
      return _success(feed, close: feed == 'month' ? 1505 : 1512);
    }, () async {
      await tester.pumpAndSettle();
      await tester.tap(find.text('月K'));
      await tester.pumpAndSettle();
      fail = true;
      await tester.tap(find.byTooltip('加载行情'));
      await tester.pumpAndSettle();
      expect(_visibleClose(tester), 1505);
      expect(find.textContaining('月K行情加载失败'), findsOneWidget);
      expect(find.textContaining('2026-12-18'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);
    });
  });

  for (final (period, label) in [('week', '周K'), ('month', '月K')]) {
    testWidgets('$period failure never substitutes partial daily history',
        (tester) async {
      final calls = <String>[];
      await _withExample(tester, (feed) async {
        calls.add(feed);
        if (feed == period && calls.where((v) => v == period).length == 1) {
          return http.Response('Unavailable', 503);
        }
        return _success(feed, close: feed == period ? 1505 : 1512);
      }, () async {
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(find.textContaining('$label行情加载失败'), findsOneWidget);
        expect(
            tester
                .widget<StockCandlestickChart>(
                    find.bySubtype<StockCandlestickChart>())
                .data,
            isEmpty);
        await tester.tap(find.text('重试'));
        await tester.pumpAndSettle();
        expect(_visibleClose(tester), 1505);
        expect(calls.where((feed) => feed == 'day'), hasLength(1));
      });
    });
  }

  testWidgets(
      'all feeds start together and a slow month does not block polling',
      (tester) async {
    final calls = <String>[];
    final release = Completer<void>();
    final month = Completer<http.Response>();
    await _withExample(tester, (feed) async {
      calls.add(feed);
      await release.future;
      if (feed == 'month') return month.future;
      return _success(feed);
    }, () async {
      expect(
          calls,
          unorderedEquals([
            'minute',
            'fiveDay',
            'trades',
            'day',
            'week',
            'month',
          ]));
      release.complete();
      await tester.pumpAndSettle();
      await tester.tap(find.text('日K'));
      await tester.pumpAndSettle();
      expect(_visibleClose(tester), 1512);

      calls.clear();
      for (var tick = 0; tick < 2; tick++) {
        await tester.pump(const Duration(seconds: 3));
        expect(calls, unorderedEquals(['minute', 'fiveDay', 'trades']));
        calls.clear();
      }
      month.complete(_success('month', close: 1511));
      await tester.pumpAndSettle();
      await tester.tap(find.text('月K'));
      await tester.pumpAndSettle();
      expect(_visibleClose(tester), 1511);
    });
  });

  for (final action in ['重试', '加载行情']) {
    testWidgets(
        'recovers a failed daily chart using $action on the same symbol',
        (tester) async {
      var dayRequests = 0;
      await _withExample(tester, (feed) async {
        if (feed == 'day' && ++dayRequests == 1) {
          return http.Response('Unavailable', 503);
        }
        return _success(feed);
      }, () async {
        await tester.pumpAndSettle();
        await tester.tap(find.text('日K'));
        await tester.pumpAndSettle();
        expect(find.textContaining('日K行情加载失败'), findsOneWidget);
        expect(dayRequests, 1);

        await tester
            .tap(action == '重试' ? find.text(action) : find.byTooltip(action));
        await tester.pumpAndSettle();
        expect(dayRequests, 2);
        expect(find.textContaining('失败'), findsNothing);
        expect(_visibleClose(tester), 1512);
      });
    });
  }

  testWidgets('reloading ignores a late result for the same symbol',
      (tester) async {
    final original = Completer<http.Response>();
    var dayRequests = 0;
    await _withExample(tester, (feed) async {
      if (feed == 'day' && ++dayRequests == 1) return original.future;
      return _success(feed);
    }, () async {
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('加载行情'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('日K'));
      await tester.pumpAndSettle();
      expect(dayRequests, 2);
      expect(_visibleClose(tester), 1512);
      original.complete(_success('day', close: 1509));
      await tester.pumpAndSettle();
      expect(_visibleClose(tester), 1512);
    });
  });
}
