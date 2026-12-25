import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';

const _symbol = 'sh600519';

String _time(int sequence) =>
    DateTime(2026, 12, 18, 9, 30, sequence).toIso8601String().substring(11, 19);

class _Quotes {
  String date = '20261218';
  String? tradeDate;
  int? minute = 1;
  int fiveDayMinute = 1;
  int latest = 0;
  String? bookDate;
  final candleCalls = <String>[];
  bool tradeError = false;
  Completer<http.Response>? delayedHistory;

  http.Response trades(int newest, int limit, String date) {
    return http.Response(
        jsonEncode({
          'code': 0,
          'data': {
            'date': date,
            'data': [
              for (var n = newest; n >= 0 && n > newest - limit; n--)
                '$n/${_time(n)}/10.00/0/1/1000/B',
            ],
          },
        }),
        200);
  }

  Future<http.Response> respond(http.Request request) async {
    final path = request.url.path;
    final params = request.url.queryParameters;
    if (path.endsWith('/getMingxiV2')) {
      final limit = int.parse(params['limit']!);
      if (limit == 100 && delayedHistory != null) return delayedHistory!.future;
      if (tradeError) return http.Response('{"code":-1,"data":null}', 200);
      return trades(
          int.tryParse(params['id'] ?? '') ?? latest, limit, tradeDate ?? date);
    }
    if (path.endsWith('/query')) {
      final fiveDay = path.endsWith('/day/query');
      final end = fiveDay ? fiveDayMinute : minute;
      if (end == null) return http.Response('Unavailable', 503);
      final block = {
        'date': date,
        'data': [for (var i = 0; i <= end; i++) '093$i 10.00 $i ${i * 1000}'],
      };
      return http.Response(
          jsonEncode({
            'data': {
              _symbol: {
                if (bookDate != null)
                  'qt': {
                    _symbol: List.filled(31, '')
                      ..[9] = '10.00'
                      ..[10] = '2'
                      ..[30] = '${bookDate}092535'
                  },
                'data': fiveDay ? [block] : block
              }
            },
          }),
          200);
    }
    final period = params['param']!.split(',')[1];
    candleCalls.add(period);
    return http.Response(
        jsonEncode({
          'data': {
            _symbol: {
              period: [
                for (var i = 0; i < 120; i++)
                  [
                    DateTime(2026, 1, 1 + i).toIso8601String(),
                    10,
                    10,
                    11,
                    9,
                    10
                  ],
              ]
            }
          },
        }),
        200);
  }

  Future<void> run(WidgetTester tester, Future<void> Function() verify) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await http.runWithClient(() async {
      try {
        await tester.pumpWidget(const MaterialApp(
          home: TencentStockChartPage(symbol: _symbol),
        ));
        await tester.pumpAndSettle();
        await verify();
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
      }
    }, () => MockClient(respond));
  }
}

Future<void> _tick(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('New book and trades precede the first minute, refresh K once',
      (tester) async {
    final feed = _Quotes()..latest = 120;
    await feed.run(tester, () async {
      await _tap(tester, '明细');
      expect(find.text(_time(120)), findsOneWidget);
      feed.bookDate = feed.tradeDate = '20261221';
      feed.latest = 2;
      await _tick(tester);
      expect(find.text(_time(120)), findsNothing);
      expect(find.text(_time(2)), findsOneWidget);
      expect(find.text(_time(3)), findsNothing);
      await _tap(tester, '明细');
      expect(find.text('买1'), findsOneWidget);
      expect(find.text('2026-12-21 09:25:35'), findsNothing);
      feed.date = '20261221';
      await _tick(tester);
      await _tick(tester);
      for (final key in ['day', 'week', 'month']) {
        expect(feed.candleCalls.where((period) => period == key), hasLength(2));
      }
    });
  });

  testWidgets('Slow first detail page freezes the preview while reading',
      (tester) async {
    final feed = _Quotes()..latest = 180;
    await feed.run(tester, () async {
      await tester.binding.setSurfaceSize(const Size(844, 390));
      await tester.pumpAndSettle();
      final delayed = feed.delayedHistory = Completer<http.Response>();
      await _tap(tester, '成交');
      await _tap(tester, '明细');
      final list = find.byKey(const ValueKey('tencent-expanded-trades'));
      await tester.drag(list, const Offset(0, -180));
      await tester.pumpAndSettle();
      final row = find.text(_time(172));
      final before = tester.getTopLeft(row);
      feed.latest += 4;
      await _tick(tester);
      expect(tester.getTopLeft(row), before);
      expect(find.text('回到最新'), findsOneWidget);
      delayed.complete(feed.trades(184, 100, feed.date));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(row), before);
      await _tap(tester, '回到最新');
      expect(find.text(_time(184)), findsOneWidget);
      expect(tester.widget<ListView>(list).controller!.offset, 0);
      expect(tester.widget<ListView>(list).semanticChildCount, greaterThan(90));
    });
  });

  testWidgets('Hover selects the intraday and five-day graphs until exit',
      (tester) async {
    await _Quotes().run(tester, () async {
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      for (final label in ['分时', '五日']) {
        if (label == '五日') await _tap(tester, label);
        final chart = find.byWidgetPredicate((w) =>
            w is CustomPaint &&
            w.painter.runtimeType.toString() == '_IntradayPricePainter');
        int? focus() =>
            (tester.widget<CustomPaint>(chart).painter as dynamic).focusIndex
                as int?;
        // The five-day fixture has a single populated session.
        final rect = tester.getRect(chart);
        final center = label == '五日'
            ? rect.centerLeft + Offset(rect.width / 10, 0)
            : rect.center;
        final finger = await tester.startGesture(center);
        await tester.pump(const Duration(milliseconds: 300));
        expect(focus(), isNotNull);
        await finger.up();
        await tester.pump();
        expect(focus(), isNull);
        // Web may synthesize a mouse move at the rounded touch position.
        await mouse.moveTo(center + const Offset(0.5, 0));
        await tester.pump();
        expect(focus(), isNull);
        await mouse.moveTo(center + const Offset(12, 0));
        await tester.pump();
        expect(focus(), isNotNull);
        if (label == '五日') {
          await mouse.moveTo(rect.center);
          await tester.pump();
          expect(focus(), isNull);
        }
        await mouse.moveTo(Offset.zero);
        await tester.pump();
        expect(focus(), isNull);
      }
      await mouse.removePointer();
    });
  });

  testWidgets('Same-day five-day fallback progresses and cannot rewind',
      (tester) async {
    final feed = _Quotes()..minute = null;
    await feed.run(tester, () async {
      DateTime latestTime() {
        final dynamic painter = tester
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .firstWhere((p) =>
                p.painter.runtimeType.toString() == '_IntradayPricePainter')
            .painter;
        return (painter.points as List<LinePoint>).last.time;
      }

      expect(latestTime().minute, 31);
      feed.fiveDayMinute = 2;
      await _tick(tester);
      expect(latestTime().minute, 32);
      feed.minute = 3;
      await _tick(tester);
      expect(latestTime().minute, 33);
      feed.minute = 0;
      feed.fiveDayMinute = 1;
      await _tick(tester);
      expect(latestTime().minute, 33);
      await _tap(tester, '五日');
      expect(latestTime().minute, 32);
    });
  });

  testWidgets(
      'Expanded details recover from empty, follow live trades, and reject old data',
      (tester) async {
    final feed = _Quotes()..latest = -1;
    await feed.run(tester, () async {
      await _tap(tester, '明细');
      expect(find.text('暂无成交数据'), findsOneWidget);
      for (final n in [0, 1, 2]) {
        feed.latest = n;
        await _tick(tester);
        expect(find.text(_time(n)), findsOneWidget);
      }
      feed.latest = 1;
      await _tick(tester);
      expect(find.text(_time(2)), findsOneWidget);
      await _tap(tester, '明细');
      feed.tradeError = true;
      await _tick(tester);
      expect(find.text('成交明细刷新失败'), findsOneWidget);
      expect(find.text(_time(2)), findsOneWidget);
      feed.tradeError = false;
      await _tick(tester);
      expect(find.text('成交明细刷新失败'), findsNothing);
      expect(find.text(_time(2)), findsOneWidget);
    });
  });

  testWidgets(
      'Reject old trade dates on expand and invalidate late history at rollover',
      (tester) async {
    final feed = _Quotes()..tradeDate = '20261217';
    await feed.run(tester, () async {
      await _tap(tester, '明细');
      expect(find.text(_time(0)), findsNothing);
      feed.tradeDate = null;
      await _tap(tester, '重试');
      expect(find.text(_time(0)), findsOneWidget);
      await _tap(tester, '明细');
      final delayed = Completer<http.Response>();
      feed.delayedHistory = delayed;
      await _tap(tester, '明细');
      feed.date = '20261221';
      feed.latest = 1;
      await _tick(tester);
      delayed.complete(feed.trades(500, 100, '20261218'));
      await tester.pumpAndSettle();
      expect(find.text(_time(500)), findsNothing);
      expect(find.text(_time(1)), findsOneWidget);
      expect(find.text('五档'), findsNothing);
    });
  });

  testWidgets('Preserve trade history while away from the top and across tabs',
      (tester) async {
    final feed = _Quotes()..latest = 180;
    await feed.run(tester, () async {
      await _tap(tester, '明细');
      final list = find.byKey(const ValueKey('tencent-expanded-trades'));
      await tester.drag(list, const Offset(0, -480));
      await tester.pumpAndSettle();
      double offset() => tester.widget<ListView>(list).controller!.offset;
      final before = offset();
      expect(before, greaterThan(300));
      feed.latest++;
      await _tick(tester);
      expect(offset(), before);
      expect(find.text('回到最新'), findsOneWidget);
      await _tap(tester, '五日');
      await _tap(tester, '分时');
      expect(offset(), before);
      await _tap(tester, '回到最新');
      expect(offset(), 0);
      expect(find.text(_time(181)), findsOneWidget);
      expect(find.text('回到最新'), findsNothing);
      expect(
          tester.widget<ListView>(list).semanticChildCount, greaterThan(100));
      await tester.drag(list, const Offset(0, -400));
      await tester.pumpAndSettle();
      feed.date = '20261221';
      feed.latest = -1;
      await _tick(tester);
      expect(find.text('暂无成交数据'), findsOneWidget);
      expect(find.text('加载更多'), findsNothing);
      feed.latest = 4;
      await _tick(tester);
      expect(find.text(_time(4)), findsOneWidget);
      expect(find.text(_time(5)), findsNothing);
      expect(offset(), 0);
    });
  });

  testWidgets(
      'K-line tabs retain the historical viewport after switching periods',
      (tester) async {
    await _Quotes().run(tester, () async {
      await _tap(tester, '日K');
      final chart = find.byWidgetPredicate((w) => w is StockCandlestickChart);
      double scroll() {
        final dynamic painter = tester
            .widget<CustomPaint>(find
                .descendant(of: chart, matching: find.byType(CustomPaint))
                .first)
            .painter;
        return painter.viewport.scrollX as double;
      }

      final initial = scroll();
      expect(initial, greaterThan(0));
      await tester.sendEventToBinding(PointerScrollEvent(
          position: tester.getCenter(chart),
          scrollDelta: const Offset(240, 0)));
      await tester.pumpAndSettle();
      expect(scroll(), initial - 240);
      for (final tab in ['周K', '月K', '分时']) {
        await _tap(tester, tab);
        await _tap(tester, '日K');
        expect(scroll(), initial - 240);
      }
    });
  });
}
