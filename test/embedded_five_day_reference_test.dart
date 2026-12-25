import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_chart_flutter/stock_chart_flutter.dart';

const _symbol = 'sz000001';

Future<void> _checkReference(
  WidgetTester tester, {
  String? firstClose,
  bool adjusted = false,
  bool suspended = false,
  bool partial = false,
  String? priorDate,
  int priorVolume = 100,
  required bool showChange,
}) async {
  Future<http.Response> respond(http.Request request) async {
    final data = <String, Object>{};
    final path = request.url.path;
    if (path.endsWith('/day/query')) {
      const last = ['11.77', '11.92', '12.10', '12.06', '12.08'];
      final previous = [firstClose, ...last.take(4)];
      data[_symbol] = {
        // The provider sends days newest first. Its snapshot represents
        // the current day and must not supply the five-day baseline.
        'qt': {
          _symbol: List.filled(31, '')
            ..[4] = '12.06'
            ..[30] = '20261225113000',
        },
        'data': [
          for (var i = 4; i >= 0; i--)
            if (!partial || i != 2)
              {
                'date': '202612${21 + i}',
                if (previous[i] != null) 'prec': previous[i],
                'data': [
                  if (suspended && i == 2)
                    '1500 12.10 0 0'
                  else
                    '${i == 4 ? '1130' : '1500'} ${last[i]} 100 120000',
                ],
              },
        ],
      };
    } else if (priorDate != null &&
        request.url.queryParameters['param']?.contains(',day,') == true) {
      data[_symbol] = {
        adjusted ? 'qfqday' : 'day': [
          [priorDate, '11.75', '11.70', '11.80', '11.70', priorVolume],
          ['2026-12-21', '11.73', '11.77', '11.85', '11.70', 100],
        ],
      };
    }
    return http.Response(jsonEncode({'data': data}), 200);
  }

  Future<void> showChart([Locale? locale]) async {
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: SizedBox(
          width: 390,
          child:
              TencentStockChartPage.embedded(symbol: _symbol, locale: locale),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  await http.runWithClient(() async {
    try {
      await showChart();
      await tester.tap(find.text('五日'));
      await tester.pumpAndSettle();
      final price = find.textContaining('最新: 12.08');
      expect(price, findsOneWidget);
      final legend = tester.widget<Text>(price).textSpan!.toPlainText();
      if (showChange) {
        expect(legend, matches(RegExp(r'最新: 12\.08\s+0\.38\s+3\.25%')));
        // The legend reads right to left, but each number keeps its own sign and unit.
        for (final code in ['ar', 'he']) {
          await showChart(Locale(code));
          final amount = find.text('0.38');
          final rate = find.text('3.25%');
          expect(tester.widget<Text>(rate).textDirection, TextDirection.ltr);
          expect(tester.getCenter(rate).dy,
              closeTo(tester.getCenter(amount).dy, 0.5));
          expect(tester.getRect(rate).right,
              lessThan(tester.getRect(amount).left));
        }
      } else {
        expect(legend, isNot(contains('%')));
      }
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
    }
  }, () => MockClient(respond));
}

void main() {
  testWidgets(
      'Uses the first session previous close without waiting for K lines',
      (tester) async {
    await _checkReference(tester, firstClose: '11.70', showChange: true);
    await _checkReference(tester,
        firstClose: '11.70', partial: true, showChange: false);
    await _checkReference(tester,
        firstClose: '11.70', suspended: true, showChange: false);
  });

  testWidgets('Without prec only a verified, raw preceding close is usable',
      (tester) async {
    const friday = '2026-12-18';
    await _checkReference(tester, priorDate: friday, showChange: true);
    await _checkReference(tester,
        priorDate: friday, adjusted: true, showChange: false);
    await _checkReference(tester,
        priorDate: friday, priorVolume: 0, showChange: false);
    await _checkReference(tester, priorDate: '2026-12-17', showChange: false);
    await _checkReference(tester, firstClose: '0', showChange: false);
  });
}
