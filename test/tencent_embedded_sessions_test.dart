import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';

const _symbol = 'usAAPL.OQ';
http.Response _feed(Uri uri,
    {String? afterTime = '17:01:00', String date = '20261224'}) {
  final path = uri.path;
  if (uri.queryParameters['code'] != _symbol ||
      !(path.endsWith('/UsMinute/query') || path.endsWith('/dayus/query'))) {
    return http.Response('{"data":{}}', 200);
  }
  final regular = List.filled(41, '')
    ..[0] = 'delay'
    ..[2] = 'AAPL.OQ'
    ..[3] = '345.67'
    ..[4] = '342.43'
    ..[6] = '12929927'
    ..[30] = '${date}130001'
    ..[31] = '3.24'
    ..[32] = '0.95'
    ..[35] = 'USD';
  final session = {
    'date': date,
    'data': ['0930 343.25 115090', '1600 345.67 12929927']
  };
  return http.Response(
      jsonEncode({
        'data': {
          _symbol: {
            'qt': {_symbol: regular},
            'data': path.endsWith('/dayus/query') ? [session] : session,
            if (afterTime != null)
              'pandata': {
                'last': '345.53',
                'volume': '12929927',
                'pct': '-0.04',
                'netchange': '-0.14',
                'time': '2026-12-24 $afterTime',
                'season': 'EST',
                'tag': 'after',
              },
          },
        }
      }),
      200);
}

Widget _page(double width, {String symbol = _symbol}) => MaterialApp(
      home: Scaffold(
          body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                  width: width,
                  child: TencentStockChartPage.embedded(symbol: symbol)))),
    );

void main() {
  for (final width in [320.0, 390.0]) {
    testWidgets(
        'US session menu shows two timestamped prices at $width pt and returns to intraday',
        (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 630));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await http.runWithClient(() async {
        await tester.pumpWidget(_page(width));
        await tester.pumpAndSettle();
        expect(find.text('盘中'), findsOneWidget);
        await tester.tap(find.text('盘中'));
        await tester.pumpAndSettle();
        for (final label in [
          'AAPL.OQ · USD',
          '2026-12-24 · 延迟行情',
          '盘中分时',
          '13:00:01 EST',
          '345.67',
          '+3.24   +0.95%',
          '盘后快照',
          '17:01:00 EST',
          '345.53',
          '-0.14   -0.04%'
        ]) {
          expect(find.text(label), findsWidgets, reason: label);
        }
        expect(find.textContaining('盘后仅提供报价快照'), findsOneWidget);
        expect(find.text('盘后分时'), findsNothing);
        expect(tester.widget<Text>(find.text('345.53')).style!.color,
            const Color(0xFF009900));
        expect(tester.getRect(find.text('345.53')).right, lessThan(width));
        await tester.tap(find.text('盘中分时'));
        await tester.pumpAndSettle();
        expect(find.text('盘后快照'), findsNothing);
        expect(find.text('盘中'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      }, () => MockClient((r) async => _feed(r.url)));
    });
  }
  testWidgets('Open menu ignores an older print and closes on session rollover',
      (tester) async {
    String? time = '17:01:00';
    var date = '20261224';
    await http.runWithClient(() async {
      await tester.pumpWidget(_page(390));
      await tester.pumpAndSettle();
      await tester.tap(find.text('盘中'));
      await tester.pumpAndSettle();
      time = '16:30:00';
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('17:01:00 EST'), findsOneWidget);
      time = '17:05:00';
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('17:05:00 EST'), findsOneWidget);
      date = '20261228';
      time = null;
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('盘后快照'), findsNothing);
      expect(find.byTooltip('美股时段报价'), findsNothing);
      expect(find.text('分时'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
        () =>
            MockClient((r) async => _feed(r.url, afterTime: time, date: date)));
  });

  testWidgets('Switching symbols removes the old session menu', (tester) async {
    await http.runWithClient(() async {
      await tester.pumpWidget(_page(390));
      await tester.pumpAndSettle();
      await tester.tap(find.text('盘中'));
      await tester.pumpAndSettle();
      expect(find.text('盘后快照'), findsOneWidget);
      await tester.pumpWidget(_page(390, symbol: 'sz000001'));
      await tester.pumpAndSettle();
      expect(find.text('盘后快照'), findsNothing);
      expect(find.text('345.53'), findsNothing);
      expect(find.byTooltip('美股时段报价'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => MockClient((r) async => _feed(r.url)));
  });
}
