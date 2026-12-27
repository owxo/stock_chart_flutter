// Opt in with flutter test --platform chrome test/live/tencent_quote_states_web.dart.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:stock_chart_flutter/src/tencent_stock_chart_page.dart';

// Inspect the same responses the page consumes, including after a poll.
class _LiveClient extends http.BaseClient {
  final _browser = http.Client();
  int pending = 0;
  int snapshots = 0;
  List? fields;
  String? lastDay;
  String? lastFiveDay;
  final loaded = <String>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _browser.send(request);

  @override
  Future<http.Response> get(Uri url, {Map<String, String>? headers}) async {
    pending++;
    try {
      final response = await super.get(url, headers: headers);
      final params = url.queryParameters['param']?.split(',');
      if (url.path.endsWith('/minute/query')) {
        final symbol = url.queryParameters['code'];
        fields = jsonDecode(response.body)['data'][symbol]['qt'][symbol];
        snapshots++;
      } else if (url.path.endsWith('/day/query')) {
        final symbol = url.queryParameters['code'];
        final days = jsonDecode(response.body)['data'][symbol]['data'] as List;
        // Retired Beijing codes can carry a current 09:30 placeholder.
        // Check the history cutoff against the last session with trades.
        for (final session in days) {
          final rows = session['data'] as List;
          final traded = rows.whereType<String>().any((row) {
            final values = row.trim().split(RegExp(r'\s+'));
            return values.length >= 3 && (double.tryParse(values[2]) ?? 0) > 0;
          });
          if (!traded) continue;
          final day = DateTime.parse(session['date']);
          lastFiveDay = day.toIso8601String().substring(0, 10);
          break;
        }
      } else if (params != null && params[1] == 'day') {
        final data = jsonDecode(response.body)['data'][params.first];
        final rows = (data['qfqday'] ?? data['day']) as List;
        if (rows.isNotEmpty) lastDay = rows.last[0];
      }
      return response;
    } finally {
      pending--;
    }
  }

  Future<void> waitForQuotes(WidgetTester tester) async {
    for (var i = 0; i < 100 && pending > 0; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    await tester.pump();
    expect(pending, 0);
    expect(fields, isNotNull);
  }

  @override
  void close() => _browser.close();
}

Future<void> _check(WidgetTester tester, String symbol,
    Future<void> Function(_LiveClient) verify) async {
  final client = _LiveClient();
  await http.runWithClient(() async {
    try {
      await tester.pumpWidget(MaterialApp(
          home: TencentStockChartPage(
              symbol: symbol, onSymbolLoaded: client.loaded.add)));
      await client.waitForQuotes(tester);
      await verify(client);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 8));
    }
  }, () => client);
}

void main() {
  testWidgets('Rounded UK prices cannot imply a false percentage scale',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final code in ['ukPREM', 'ukTRP', 'ukSYN', 'ukLLOY']) {
      await _check(tester, code, (client) async {
        final qt = client.fields!;
        final rate = double.parse(qt[32]);
        final prior = double.parse(qt[4]);
        final last = double.parse(qt[3]);
        final chart = find.byWidgetPredicate((w) =>
            w is CustomPaint &&
            w.painter.runtimeType.toString() == '_IntradayPricePainter');
        final dynamic painter = tester.widget<CustomPaint>(chart).painter;
        expect(painter.points, isNotEmpty);
        expect(painter.referencePrice, prior);
        // Sub-penny quotes can conflict with the feed's return even if the
        // two rounded prices differ. Check the actual reported precision.
        final price = qt[3] as String;
        final digits = price.contains('.') ? price.split('.').last.length : 0;
        final tick = double.parse('1e-$digits');
        final computed = (last / prior - 1) * 100;
        final minReturn = ((last - tick / 2) / (prior + tick / 2) - 1) * 100;
        final maxReturn = ((last + tick / 2) / (prior - tick / 2) - 1) * 100;
        final rounded = last == prior
            ? rate != 0
            : painter.points.last.value == last &&
                (computed - rate).abs() > .005 &&
                rate >= minReturn - .005 &&
                rate <= maxReturn + .005;
        expect(painter.showPercentages, !rounded, reason: code);
        expect(find.textContaining('已隐藏涨跌幅刻度'), findsNothing);
        expect(find.textContaining('${qt[32]}%'), findsOneWidget);
      });
    }
  });

  testWidgets('Historical UK tickers point to the last available daily candle',
      (tester) async {
    for (final code in ['ukRDSA', 'ukRDSB']) {
      await _check(tester, code, (client) async {
        expect(client.fields, isEmpty);
        expect(client.lastDay, isNotNull);
        expect(client.loaded, [code]);
        expect(find.text('查看五日'), findsNothing);
        expect(find.text('暂无当日分时 · 日K截至 ${client.lastDay}'), findsOneWidget);
        expect(find.textContaining('核对市场和代码'), findsNothing);
        await tester.tap(find.text('日K'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.textContaining('截至 ${client.lastDay}'), findsOneWidget);
      });
    }
  });

  testWidgets(
      'Older tickers link to newer five-day history without losing the daily cutoff',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final code in ['bj831961', 'bj830799', 'bj835185']) {
      await _check(tester, code, (client) async {
        final daily = client.lastDay!;
        final five = client.lastFiveDay!;
        expect(five.compareTo(daily), isPositive, reason: code);
        expect(find.text('暂无当日分时'), findsOneWidget);
        expect(find.text('五日截至 $five'), findsOneWidget);
        expect(find.text('日K截至 $daily'), findsOneWidget);
        await tester.tap(find.text('查看五日'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.textContaining('截至 $five'), findsOneWidget);
        expect(find.text('查看五日'), findsNothing);
        await tester.tap(find.text('分时'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await client.waitForQuotes(tester);
        expect(find.text('查看五日'), findsOneWidget);
        expect(client.loaded, [code]);
      });
    }
  });

  testWidgets('Completed empty snapshots no longer say waiting for a quote',
      (tester) async {
    for (final code in ['jp9999', 'kr123456']) {
      await _check(tester, code, (client) async {
        for (var i = 1; i <= 2; i++) {
          if (i > 1) {
            await tester.pump(const Duration(seconds: 3));
            await client.waitForQuotes(tester);
          }
          expect(client.snapshots, i);
          expect(client.loaded, isEmpty);
          expect(client.fields, isEmpty);
          expect(find.text('未查询到行情，请核对股票代码'), findsOneWidget);
          expect(find.text('重试'), findsOneWidget);
          expect(find.text('等待本交易日报价'), findsNothing);
          expect(find.textContaining('未注明时区'), findsNothing);
        }
      });
    }
  });
}
