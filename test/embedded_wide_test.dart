import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';

const _symbol = 'sh600519';

Future<http.Response> _quotes(http.Request request) async {
  final data = <String, Object>{};
  final url = request.url;
  if (url.path.endsWith('/minute/query')) {
    final fields = List.filled(36, '')
      ..[1] = '贵州茅台'
      ..[2] = '600519'
      ..[3] = '1531.79'
      ..[4] = '1526.75'
      ..[5] = '1518.75'
      ..[30] = '20261225093100'
      ..[31] = '5.04'
      ..[32] = '0.33'
      ..[33] = '1537.70'
      ..[34] = '1518.00';
    for (var i = 0; i < 10; i++) {
      fields[9 + 2 * i] = (1530 + i).toStringAsFixed(2);
      fields[10 + 2 * i] = '20';
    }
    data[_symbol] = {
      'data': {
        'date': '20261225',
        'data': ['0930 1518.75 20 3037500', '0931 1531.79 30 4569290'],
      },
      'qt': {_symbol: fields},
    };
  } else if (url.path.endsWith('/mkline')) {
    data[_symbol] = {
      'm120': [
        ['202612251130', '1518.75', '1531.79', '1537.70', '1518.00', '30']
      ]
    };
  } else if (url.path.endsWith('/newfqkline/get')) {
    final period = url.queryParameters['param']!.split(',')[1];
    data[_symbol] = {
      'qfq$period': [
        for (var i = 0; i < 120; i++)
          [
            DateTime(2026, 12, i - 94).toIso8601String().substring(0, 10),
            '1518.75',
            '1531.79',
            '1537.70',
            '1518.00',
            '30'
          ],
      ],
    };
  }
  return http.Response.bytes(
      utf8.encode(jsonEncode({'code': 0, 'data': data})), 200,
      headers: {'content-type': 'application/json; charset=utf-8'});
}

Finder _plot(String painter) => find.byWidgetPredicate((widget) =>
    widget is CustomPaint && widget.painter.runtimeType.toString() == painter);

void main() {
  testWidgets('Changing language keeps the fullscreen period and minute data',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    var requests = 0;
    Future<void> show(Locale? locale) async {
      await tester.pumpWidget(MaterialApp(
        home: Center(
          child: TencentStockChartPage.embedded(
            symbol: _symbol,
            locale: locale,
            // Keep scheduled refreshes outside this sequence of UI actions.
            autoRefreshSeconds: 60,
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    await http.runWithClient(() async {
      try {
        await show(null);
        await tester.tap(find.byTooltip('横屏查看'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('120分'));
        await tester.pumpAndSettle();
        expect(find.text('120分钟'), findsOneWidget);
        final initial = requests;
        await show(const Locale('en'));
        expect(find.text('Watchlist'), findsOneWidget);
        expect(find.text('120 min'), findsOneWidget);
        expect(find.text('Unadjusted'), findsOneWidget);
        expect(find.text('贵州茅台'), findsNWidgets(2));
        await tester.tap(find.byTooltip('Exit fullscreen'));
        await tester.pumpAndSettle();
        expect(find.text('120m'), findsOneWidget);
        await show(
            const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'));
        expect(find.text('120分鐘'), findsOneWidget);
        expect(find.text('未復權'), findsOneWidget);
        expect(find.byTooltip('圖表設定'), findsOneWidget);
        expect(requests, initial);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
        () => MockClient((request) {
              requests++;
              return _quotes(request);
            }));
  });

  for (final portrait in [true, false]) {
    testWidgets('Landscape quotes, tabs and single study (rotated: $portrait)',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize =
          portrait ? const Size(390, 844) : const Size(844, 390);
      final insets = portrait
          ? const FakeViewPadding(top: 47, bottom: 34)
          : const FakeViewPadding(left: 47, right: 47, bottom: 21);
      tester.view.padding = insets;
      tester.view.viewPadding = insets;
      addTearDown(tester.view.reset);
      await http.runWithClient(() async {
        Future<void> tap(Finder target) async {
          await tester.tap(target);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        try {
          await tester.pumpWidget(const MaterialApp(
            home: Center(
                child: SizedBox(
                    width: 390,
                    child: TencentStockChartPage.embedded(
                        symbol: _symbol, autoRefreshSeconds: 0))),
          ));
          await tester.pumpAndSettle();
          await tap(find.byTooltip('横屏查看'));
          expect(find.text('当前列表'), findsOneWidget);
          expect(find.text('贵州茅台'), findsNWidgets(2));
          expect(find.text('600519'), findsNWidgets(2));
          expect(find.text('1531.79'), findsNWidgets(2));
          expect(find.text('1537.70'), findsOneWidget);
          expect(find.text('1518.00'), findsOneWidget);
          expect(find.text('买5'), findsOneWidget);
          final price = _plot('_IntradayPricePainter');
          final width = tester.getSize(price).width;
          expect(width, closeTo(472, 2));
          await tap(find.byTooltip('收起列表'));
          expect(tester.getSize(price).width, greaterThan(width + 140));
          await tap(find.byTooltip('展开列表'));
          expect(tester.getSize(price).width, width);
          await tap(find.text('成交'));
          expect(find.text('暂无成交数据'), findsOneWidget);
          await tap(find.text('明细'));
          await tap(find.text('五档'));
          expect(find.text('买5'), findsOneWidget);
          await tap(find.text('日K'));
          final candles = _plot('_CandlestickPainter');
          final volume = _plot('_VolumePainter');
          expect(tester.getSize(candles).width, closeTo(604, 2));
          expect(tester.getSize(candles).height, closeTo(178, 3));
          expect(volume, findsOneWidget);
          expect(_plot('_IndicatorPainter'), findsNothing);
          await tap(find.text('成交量'));
          expect(find.text('第一副图'), findsOneWidget);
          expect(find.text('第二副图'), findsNothing);
          await tap(find.text('KDJ'));
          await tap(find.byTooltip('关闭'));
          expect(_plot('_IndicatorPainter'), findsOneWidget);
          expect(volume, findsNothing);
          await tap(find.text('120分'));
          expect(find.text('120分钟'), findsOneWidget);
          await tap(find.text('月K'));
          expect(find.text('月线'), findsOneWidget);
          await tap(find.byTooltip('退出全屏'));
          expect(find.text('当前列表'), findsNothing);
          expect(find.text('月线'), findsOneWidget);
          expect(_plot('_IndicatorPainter'), findsOneWidget);
          expect(volume, findsOneWidget);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
        }
      }, () => MockClient(_quotes));
    });
  }
}
